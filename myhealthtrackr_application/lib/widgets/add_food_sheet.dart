import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:myhealthtrackr/services/api_client.dart';
import 'package:myhealthtrackr/services/auth_scope.dart';
import 'package:myhealthtrackr/services/food_service.dart';
import 'package:myhealthtrackr/services/meal_logging_service.dart';
import 'package:myhealthtrackr/services/offline/pending_sync_queue.dart';
import 'package:myhealthtrackr/themes/app_colours.dart';
import 'package:myhealthtrackr/themes/app_text_styles.dart';
import 'package:myhealthtrackr/themes/meal_visuals.dart';
import 'package:myhealthtrackr/widgets/allergy_notice.dart';
import 'package:myhealthtrackr/widgets/app_snack.dart';
import 'package:myhealthtrackr/widgets/app_surface.dart';
import 'package:myhealthtrackr/widgets/pending_sync_indicator.dart';

/// Opens the sheet that picks how much of [product] to log and in which
/// meal, with a live calorie and macro preview.
///
/// Returns the meal the food was added to, or null when the sheet was closed
/// without adding it.
Future<String?> showAddFoodSheet(
  BuildContext context, {
  required FoodProduct product,
  String? initialMealType,
  DateTime? logDate,
  VoidCallback? onEditLabel,
}) async {
  final result = await showAddFoodSheetForResult(
    context,
    product: product,
    initialMealType: initialMealType,
    logDate: logDate,
    onEditLabel: onEditLabel,
  );
  if (result == null) return null;
  if (result.outcome == LogOutcome.queued && context.mounted) {
    AppSnack.warning(
      context,
      offlineSavedMessage(product.displayName),
      title: 'Saved offline',
    );
  }
  return result.mealType;
}

/// Like [showAddFoodSheet], but leaves telling the user about an offline
/// save to the caller.
Future<AddFoodResult?> showAddFoodSheetForResult(
  BuildContext context, {
  required FoodProduct product,
  String? initialMealType,
  DateTime? logDate,
  VoidCallback? onEditLabel,
}) {
  return showModalBottomSheet<AddFoodResult>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: AppColours.secondary,
    showDragHandle: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(AppRadii.card)),
    ),
    builder: (_) => AddFoodSheet(
      product: product,
      initialMealType: initialMealType,
      logDate: logDate,
      onEditLabel: onEditLabel,
    ),
  );
}

/// What [AddFoodSheet] pops with once the food is logged.
class AddFoodResult {
  const AddFoodResult(this.mealType, this.outcome);

  final String mealType;
  final LogOutcome outcome;
}

/// What happened to a diary item edited with [showEditMealItemSheet].
enum EditMealItemResult { updated, deleted }

/// Opens the same sheet for a food already in the diary, to change its
/// amount or meal, or remove it.
Future<EditMealItemResult?> showEditMealItemSheet(
  BuildContext context, {
  required DiaryMealItem item,
  required DateTime logDate,
}) {
  final split = FoodProduct.splitLoggedName(item.name);
  final size = item.servingSize;
  return showModalBottomSheet<EditMealItemResult>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: AppColours.secondary,
    showDragHandle: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(AppRadii.card)),
    ),
    builder: (_) => AddFoodSheet(
      product: FoodProduct(
        barcode: 'diary-${item.id}',
        name: split.name,
        brand: split.brand,
        sourceId: '${item.id}',
        source: 'diary',
        servingSize: size != null && size > 0 ? '$size' : null,
        apiUnit: item.unit.suffix,
      ),
      initialMealType: item.mealType,
      logDate: logDate,
      editing: item,
    ),
  );
}

/// Whether [product] has enough to work out a portion, which the sheet
/// needs. Quick-add calorie entries in the history have no grams.
bool canPickPortion(FoodProduct product) {
  final hasPer100g =
      product.nutrients.caloriesPer100g != null ||
      product.nutrients.proteinPer100g != null;
  return (product.servingAmount ?? 0) > 0 || hasPer100g;
}

/// Servings of the food's serving size, or a plain amount in g or ml.
enum _Unit { servings, amount }

class AddFoodSheet extends StatefulWidget {
  const AddFoodSheet({
    super.key,
    required this.product,
    this.initialMealType,
    this.logDate,
    this.editing,
    this.onEditLabel,
  });

  final FoodProduct product;
  final String? initialMealType;
  final DateTime? logDate;

  /// The diary item being changed. Null when adding [product].
  final DiaryMealItem? editing;

  /// Shows an "Edit nutrition" button for a food the user added from its
  /// label. Called after the sheet has closed itself.
  final VoidCallback? onEditLabel;

  @override
  State<AddFoodSheet> createState() => _AddFoodSheetState();
}

class _AddFoodSheetState extends State<AddFoodSheet> {
  final MealLoggingService _mealLoggingService = const MealLoggingService();
  late final TextEditingController _amountController;
  final FocusNode _amountFocus = FocusNode();

  /// One serving in [_measure], when the food has a serving size.
  double? _servingAmount;
  late _Unit _unit;
  late String _mealType;
  bool _isSaving = false;
  bool _isDeleting = false;

  FoodProduct get _product => widget.product;
  DiaryMealItem? get _editing => widget.editing;
  bool get _isBusy => _isSaving || _isDeleting;

  /// g for food, ml for drinks. The user can switch it with the unit menu
  /// when the food was guessed wrong; 1 ml counts as 1 g either way.
  late FoodUnit _measure;

  /// A diary item logged as calories only, with no size: it can only be
  /// scaled by servings.
  bool get _isUnsized => _editing != null && _servingAmount == null;

  @override
  void initState() {
    super.initState();
    final editing = _editing;
    _measure = editing?.unit ?? _product.unit;
    final double amount;
    if (editing != null) {
      final size = editing.servingSize;
      _servingAmount = size != null && size > 0 ? size.toDouble() : null;
      _unit = _Unit.servings;
      final logged = editing.quantity;
      amount = logged != null && logged > 0 ? logged : 1;
    } else {
      final serving = _product.servingAmount;
      _servingAmount = serving != null && serving > 0 ? serving : null;
      if (_servingAmount != null) {
        _unit = _Unit.servings;
        // A food from the history starts at the portion logged last time.
        final count = _product.isQuickAdd ? (_product.servingQuantity ?? 1) : 1;
        amount = count > 0 ? count.toDouble() : 1;
      } else {
        _unit = _Unit.amount;
        amount = _product.fallbackAmount;
      }
    }
    _amountController = TextEditingController(text: _format(amount));

    final initial = widget.initialMealType?.trim();
    _mealType =
        initial != null && MealLoggingService.mealTypes.contains(initial)
        ? initial
        : _defaultMealType();
  }

  @override
  void dispose() {
    _amountController.dispose();
    _amountFocus.dispose();
    super.dispose();
  }

  double? get _amount {
    final text = _amountController.text.trim().replaceAll(',', '.');
    final value = double.tryParse(text);
    if (value == null || value <= 0) return null;
    return value;
  }

  /// Total g or ml being logged, or null when it isn't known.
  double? get _totalAmount {
    final amount = _amount;
    if (amount == null) return null;
    if (_unit == _Unit.amount) return amount;
    final serving = _servingAmount;
    return serving == null ? null : amount * serving;
  }

  ResolvedFoodNutrients get _nutrients {
    final amount = _amount;
    if (amount == null) return const ResolvedFoodNutrients();
    final editing = _editing;
    if (editing != null) {
      if (_isUnsized) return editing.scaledTo(amount);
      return _unit == _Unit.servings
          ? editing.resolveNutrientsForServingSize(
              _format(_servingAmount!),
              amount,
            )
          : editing.resolveNutrientsForServingSize(_format(amount), 1);
    }
    return _unit == _Unit.servings
        ? _product.resolveNutrientsForServingSize(
            _format(_servingAmount!),
            amount,
          )
        : _product.resolveNutrientsForServingSize(_format(amount), 1);
  }

  double get _amountStep => _measure.isLiquid ? 25 : 10;

  double get _fallbackAmount => _measure.isLiquid ? 250 : 100;

  _UnitChoice get _unitChoice => _unit == _Unit.servings
      ? _UnitChoice.servings
      : _measure.isLiquid
      ? _UnitChoice.millilitres
      : _UnitChoice.grams;

  void _selectUnit(_UnitChoice choice) {
    if (choice == _unitChoice) return;
    HapticFeedback.selectionClick();
    if (choice == _UnitChoice.servings) {
      _switchUnit(_Unit.servings);
      return;
    }
    // The amount keeps its number: 330 g of cola is 330 ml.
    final measure = choice == _UnitChoice.millilitres
        ? FoodUnit.millilitres
        : FoodUnit.grams;
    setState(() => _measure = measure);
    _switchUnit(_Unit.amount);
  }

  void _setAmount(double value) {
    _amountController.text = _format(value);
    _amountController.selection = TextSelection.collapsed(
      offset: _amountController.text.length,
    );
    setState(() {});
  }

  void _step(int direction) {
    final current = _amount ?? 0;
    final step = _unit == _Unit.servings ? 0.5 : _amountStep;
    final minimum = _unit == _Unit.servings ? 0.5 : 1.0;
    var next = current + step * direction;
    if (direction > 0 && _unit == _Unit.amount) {
      // Snap 37g up to 40g rather than 47g.
      next = ((current / step).floor() + 1) * step;
    } else if (direction < 0 && _unit == _Unit.amount) {
      next = ((current / step).ceil() - 1) * step;
    }
    if (next < minimum) next = minimum;
    HapticFeedback.selectionClick();
    _setAmount(next);
  }

  void _switchUnit(_Unit unit) {
    if (unit == _unit) return;
    final total = _totalAmount;
    setState(() => _unit = unit);
    if (total == null) {
      _setAmount(unit == _Unit.servings ? 1 : _fallbackAmount);
      return;
    }
    if (unit == _Unit.amount) {
      _setAmount(total.roundToDouble());
    } else {
      final servings = (total / _servingAmount! * 10).round() / 10;
      _setAmount(servings <= 0 ? 0.5 : servings);
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    final nutrients = _nutrients;
    final visual = MealVisuals.forType(_mealType);
    final editing = _editing;
    final String buttonLabel;
    if (editing == null) {
      buttonLabel = _isSaving ? 'Adding…' : 'Add to $_mealType';
    } else {
      buttonLabel = _isSaving ? 'Saving…' : 'Save changes';
    }

    return Padding(
      padding: EdgeInsets.only(bottom: bottomInset),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _buildHeader(),
              AllergyNotice(
                product: _product,
                padding: const EdgeInsets.only(top: 14),
              ),
              const SizedBox(height: 16),
              _buildPreview(nutrients),
              const SizedBox(height: 22),
              _buildSectionLabel('Amount'),
              const SizedBox(height: 10),
              _buildAmountPicker(),
              const SizedBox(height: 22),
              _buildSectionLabel(editing == null ? 'Meal' : 'Move to meal'),
              const SizedBox(height: 10),
              _buildMealPicker(),
              const SizedBox(height: 22),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: _isBusy || _amount == null ? null : _save,
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColours.primary,
                    foregroundColor: AppColours.onPrimary,
                    disabledBackgroundColor: AppColours.surfaceRaised,
                    disabledForegroundColor: AppColours.textSubtle,
                    padding: const EdgeInsets.symmetric(vertical: 15),
                  ),
                  icon: _isSaving
                      ? SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2.2,
                            color: AppColours.textMuted,
                          ),
                        )
                      : Icon(
                          editing == null ? visual.icon : Icons.check_rounded,
                          size: 20,
                        ),
                  label: Text(
                    buttonLabel,
                    style: AppTextStyles.button.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
              if (widget.onEditLabel != null) ...[
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  child: TextButton.icon(
                    onPressed: _isBusy ? null : _editLabel,
                    style: TextButton.styleFrom(
                      foregroundColor: AppColours.textMuted,
                      padding: const EdgeInsets.symmetric(vertical: 13),
                    ),
                    icon: const Icon(Icons.edit_outlined, size: 20),
                    label: const Text('Edit nutrition'),
                  ),
                ),
              ],
              if (editing != null) ...[
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  child: TextButton.icon(
                    onPressed: _isBusy ? null : _delete,
                    style: TextButton.styleFrom(
                      foregroundColor: AppColours.danger,
                      padding: const EdgeInsets.symmetric(vertical: 13),
                    ),
                    icon: _isDeleting
                        ? SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2.2,
                              color: AppColours.danger,
                            ),
                          )
                        : const Icon(Icons.delete_outline_rounded, size: 20),
                    label: Text(
                      _isDeleting ? 'Removing…' : 'Remove from diary',
                      style: AppTextStyles.button.copyWith(
                        color: AppColours.danger,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  void _editLabel() {
    Navigator.of(context).pop();
    widget.onEditLabel!();
  }

  Widget _buildHeader() {
    final editing = _editing;
    final details = <String>[
      if (editing != null) ...[
        if (_product.brand != null) _product.brand!,
        'In ${editing.mealType}',
      ] else ...[
        if (_product.subtitle.trim().isNotEmpty) _product.subtitle.trim(),
        if (_product.isFavourite) 'Favourite',
      ],
    ];
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                _product.isQuickAdd ? _product.displayName : _product.name,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: AppTextStyles.title.copyWith(
                  fontSize: 21,
                  fontWeight: FontWeight.w700,
                ),
              ),
              if (details.isNotEmpty) ...[
                const SizedBox(height: 2),
                Text(
                  details.join(' • '),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyles.bodyMuted.copyWith(
                    color: AppColours.textSubtle,
                    fontSize: 14,
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(width: 12),
        AppRoundIconButton(
          icon: Icons.close_rounded,
          tooltip: 'Close',
          onPressed: _isBusy ? null : () => Navigator.of(context).pop(),
        ),
      ],
    );
  }

  Widget _buildPreview(ResolvedFoodNutrients nutrients) {
    final total = _totalAmount;
    final calories = nutrients.calories;
    final macros = <_Macro>[
      _Macro('Protein', nutrients.protein, AppColours.accentProtein),
      _Macro('Carbs', nutrients.carbs, AppColours.accentCarbs),
      _Macro('Fat', nutrients.fat, AppColours.accentFat),
    ];
    final totalMacroGrams = macros.fold<double>(
      0,
      (sum, macro) => sum + (macro.grams ?? 0),
    );
    final extras = <String>[
      if (nutrients.fibre != null)
        'Fibre ${FoodService.formatMetric(nutrients.fibre)}',
      if (nutrients.sugar != null)
        'Sugar ${FoodService.formatMetric(nutrients.sugar)}',
    ];

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      decoration: BoxDecoration(
        color: AppColours.surfaceRaised,
        borderRadius: BorderRadius.circular(AppRadii.inner),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Icon(
                Icons.local_fire_department_rounded,
                size: 24,
                color: AppColours.primary,
              ),
              const SizedBox(width: 6),
              Text(
                calories == null ? '--' : calories.round().toString(),
                style: AppTextStyles.headline.copyWith(
                  fontSize: 32,
                  height: 1,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(width: 5),
              Padding(
                padding: const EdgeInsets.only(bottom: 2),
                child: Text(
                  'kcal',
                  style: AppTextStyles.bodyMuted.copyWith(
                    color: AppColours.textMuted,
                    fontSize: 15,
                  ),
                ),
              ),
              const Spacer(),
              if (total != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 2),
                  child: Text(
                    '${_format(total.roundToDouble())}${_measure.suffix}',
                    style: AppTextStyles.body.copyWith(
                      color: AppColours.textMuted,
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 12),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: SizedBox(
              height: 6,
              child: totalMacroGrams <= 0
                  ? Container(color: AppColours.surfaceTrack)
                  : Row(
                      children: [
                        for (final macro in macros)
                          if ((macro.grams ?? 0) > 0)
                            Expanded(
                              flex: ((macro.grams! / totalMacroGrams) * 1000)
                                  .round()
                                  .clamp(1, 1000),
                              child: Container(color: macro.colour),
                            ),
                      ],
                    ),
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              for (final macro in macros)
                Expanded(child: _buildMacroStat(macro)),
            ],
          ),
          if (extras.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text(
              extras.join('  •  '),
              style: AppTextStyles.bodyMuted.copyWith(
                color: AppColours.textSubtle,
                fontSize: 13,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildMacroStat(_Macro macro) {
    return Row(
      children: [
        Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(
            color: macro.colour,
            shape: BoxShape.circle,
          ),
        ),
        const SizedBox(width: 6),
        Flexible(
          child: Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: FoodService.formatMetric(macro.grams),
                  style: AppTextStyles.body.copyWith(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                TextSpan(
                  text: ' ${macro.label}',
                  style: AppTextStyles.bodyMuted.copyWith(
                    color: AppColours.textMuted,
                    fontSize: 13,
                  ),
                ),
              ],
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    );
  }

  Widget _buildSectionLabel(String text) {
    return Text(
      text,
      style: AppTextStyles.label.copyWith(
        color: AppColours.textSubtle,
        fontSize: 13,
        fontWeight: FontWeight.w700,
      ),
    );
  }

  Widget _buildAmountPicker() {
    final servingAmount = _servingAmount;
    final suffix = _measure.suffix;
    final presets = _unit == _Unit.servings
        ? const <double>[0.5, 1, 1.5, 2]
        : _measure.isLiquid
        ? const <double>[100, 250, 330, 500]
        : const <double>[50, 100, 150, 200];
    final amount = _amount;
    final servingLabel = _editing == null ? _product.servingLabel : null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            _StepButton(
              icon: Icons.remove_rounded,
              tooltip: 'Less',
              onPressed: _isBusy ? null : () => _step(-1),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: TextField(
                controller: _amountController,
                focusNode: _amountFocus,
                enabled: !_isBusy,
                textAlign: TextAlign.center,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                textInputAction: TextInputAction.done,
                inputFormatters: [
                  FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
                  LengthLimitingTextInputFormatter(6),
                ],
                onChanged: (_) => setState(() {}),
                onSubmitted: (_) => _amountFocus.unfocus(),
                style: AppTextStyles.title.copyWith(
                  fontSize: 22,
                  fontWeight: FontWeight.w700,
                ),
                decoration: InputDecoration(
                  isDense: true,
                  filled: true,
                  fillColor: AppColours.inputFill,
                  contentPadding: const EdgeInsets.symmetric(vertical: 12),
                  // The unit menu sits inside the field, where the unit
                  // reads after the number. Calories-only items have no
                  // unit, so they show × instead.
                  suffixText: _isUnsized ? '×' : null,
                  suffixStyle: AppTextStyles.bodyMuted.copyWith(
                    color: AppColours.textMuted,
                    fontSize: 17,
                  ),
                  suffixIcon: _isUnsized
                      ? null
                      : Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: _UnitDropdown(
                            value: _unitChoice,
                            shortLabel: _unit == _Unit.servings
                                ? (amount == 1 ? 'serving' : 'servings')
                                : suffix,
                            servingsLabel: servingAmount == null
                                ? null
                                : 'Servings of ${_format(servingAmount.roundToDouble())}$suffix',
                            onChanged: _isBusy ? null : _selectUnit,
                          ),
                        ),
                  suffixIconConstraints: const BoxConstraints(minHeight: 36),
                  // Balances the × so the number stays centred.
                  prefixText: _isUnsized ? ' ' : null,
                  prefixStyle: AppTextStyles.bodyMuted.copyWith(fontSize: 17),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(AppRadii.inner),
                    borderSide: BorderSide.none,
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(AppRadii.inner),
                    borderSide: BorderSide(
                      color: AppColours.primary,
                      width: 1.5,
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 10),
            _StepButton(
              icon: Icons.add_rounded,
              tooltip: 'More',
              onPressed: _isBusy ? null : () => _step(1),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            for (var index = 0; index < presets.length; index++) ...[
              if (index > 0) const SizedBox(width: 8),
              Expanded(
                child: _PresetChip(
                  label: _unit == _Unit.servings
                      ? _servingsLabel(presets[index])
                      : '${_format(presets[index])}$suffix',
                  selected: amount == presets[index],
                  onTap: _isBusy
                      ? null
                      : () {
                          _amountFocus.unfocus();
                          HapticFeedback.selectionClick();
                          _setAmount(presets[index]);
                        },
                ),
              ),
            ],
          ],
        ),
        if (servingAmount != null &&
            (servingLabel != null || _unit == _Unit.servings)) ...[
          const SizedBox(height: 10),
          Text(
            '1 serving: ${servingLabel ?? '${_format(servingAmount.roundToDouble())}$suffix'}',
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: AppTextStyles.bodyMuted.copyWith(
              color: AppColours.textSubtle,
              fontSize: 13,
            ),
          ),
        ],
        if (_isUnsized) ...[
          const SizedBox(height: 10),
          Text(
            'Logged as calories only, so it changes by servings.',
            style: AppTextStyles.bodyMuted.copyWith(
              color: AppColours.textSubtle,
              fontSize: 13,
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildMealPicker() {
    return MealTilePicker(
      value: _mealType,
      onChanged: _isBusy ? null : (meal) => setState(() => _mealType = meal),
    );
  }

  /// The serving size and count to save, or null after telling the user
  /// the amount is too small. A null size keeps an unsized item unsized.
  ({String? size, double quantity})? _portionToSave() {
    final amount = _amount;
    if (amount == null) return null;
    if (_isUnsized) return (size: null, quantity: amount);
    if (_unit == _Unit.servings) {
      return (size: _format(_servingAmount!), quantity: amount);
    }
    final whole = amount.round();
    if (whole <= 0) {
      AppSnack.show(context, 'Enter at least 1${_measure.suffix}.');
      return null;
    }
    return (size: '$whole', quantity: 1);
  }

  Future<void> _save() async {
    final portion = _portionToSave();
    if (portion == null) return;

    _amountFocus.unfocus();
    setState(() => _isSaving = true);
    final editing = _editing;
    try {
      final auth = AuthScope.of(context);
      if (editing != null) {
        await auth.withAuthenticatedSession((session) {
          return _mealLoggingService.updateMealItem(
            session: session,
            item: editing,
            mealType: _mealType,
            servingSize: portion.size,
            servingQuantity: portion.quantity,
            servingUnit: _measure,
            logDate: widget.logDate,
          );
        });
        if (!mounted) return;
        Navigator.of(context).pop(EditMealItemResult.updated);
        return;
      }
      final outcome = await auth.withAuthenticatedSession((session) {
        return _mealLoggingService.addFoodToMeal(
          session: session,
          product: _product,
          mealType: _mealType,
          servingSize: portion.size!,
          servingQuantity: portion.quantity,
          servingUnit: _measure,
          logDate: widget.logDate,
        );
      });
      if (!mounted) return;
      Navigator.of(context).pop(AddFoodResult(_mealType, outcome));
    } on ApiFailure catch (error) {
      if (!mounted) return;
      setState(() => _isSaving = false);
      AppSnack.error(context, error.message);
    } catch (_) {
      if (!mounted) return;
      setState(() => _isSaving = false);
      AppSnack.error(
        context,
        editing == null
            ? 'Unable to add this item right now. Please try again.'
            : 'Unable to update this item right now. Please try again.',
      );
    }
  }

  Future<void> _delete() async {
    final editing = _editing;
    if (editing == null) return;
    _amountFocus.unfocus();
    setState(() => _isDeleting = true);
    try {
      await AuthScope.of(context).withAuthenticatedSession((session) {
        return _mealLoggingService.deleteMealItem(
          session: session,
          mealItemId: editing.id,
        );
      });
      if (!mounted) return;
      Navigator.of(context).pop(EditMealItemResult.deleted);
    } on ApiFailure catch (error) {
      if (!mounted) return;
      setState(() => _isDeleting = false);
      AppSnack.error(context, error.message);
    } catch (_) {
      if (!mounted) return;
      setState(() => _isDeleting = false);
      AppSnack.error(
        context,
        'Unable to remove this item right now. Please try again.',
      );
    }
  }

  static String _servingsLabel(double value) {
    if (value == 0.5) return '½';
    if (value == 1.5) return '1½';
    return _format(value);
  }

  static String _format(double value) {
    if (value == value.roundToDouble()) return value.toStringAsFixed(0);
    final text = value.toStringAsFixed(1);
    return text.endsWith('.0') ? text.substring(0, text.length - 2) : text;
  }

  static String _defaultMealType() {
    final hour = DateTime.now().hour;
    if (hour < 11) return 'Breakfast';
    if (hour < 15) return 'Lunch';
    if (hour < 22) return 'Dinner';
    return 'Snacks';
  }
}

class _Macro {
  const _Macro(this.label, this.grams, this.colour);

  final String label;
  final double? grams;
  final Color colour;
}

class _StepButton extends StatelessWidget {
  const _StepButton({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return AppRoundIconButton(
      icon: icon,
      tooltip: tooltip,
      size: 48,
      onPressed: onPressed,
    );
  }
}

class _PresetChip extends StatelessWidget {
  const _PresetChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        color: selected ? AppColours.primary : AppColours.surfaceRaised,
        borderRadius: BorderRadius.circular(AppRadii.chip),
        child: InkWell(
          borderRadius: BorderRadius.circular(AppRadii.chip),
          onTap: onTap,
          child: SizedBox(
            height: 38,
            child: Center(
              child: Text(
                label,
                style: AppTextStyles.body.copyWith(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  color: selected ? AppColours.onPrimary : AppColours.onDark,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

enum _UnitChoice { servings, grams, millilitres }

/// The menu that picks servings, grams or millilitres. It sits inside the
/// amount field as a small pill naming the unit, such as "ml".
class _UnitDropdown extends StatelessWidget {
  const _UnitDropdown({
    required this.value,
    required this.shortLabel,
    required this.servingsLabel,
    required this.onChanged,
  });

  final _UnitChoice value;

  /// What the pill shows: "g", "ml" or "servings".
  final String shortLabel;

  /// "Servings of 330ml", or null when the food has no serving size.
  final String? servingsLabel;
  final ValueChanged<_UnitChoice>? onChanged;

  @override
  Widget build(BuildContext context) {
    final options = <(_UnitChoice, String)>[
      if (servingsLabel != null) (_UnitChoice.servings, servingsLabel!),
      (_UnitChoice.grams, 'Grams (g)'),
      (_UnitChoice.millilitres, 'Millilitres (ml)'),
    ];
    final enabled = onChanged != null;
    final colour = enabled ? AppColours.onDark : AppColours.textSubtle;
    return Semantics(
      label: 'Unit',
      button: true,
      child: PopupMenuButton<_UnitChoice>(
        key: const ValueKey('unit-dropdown'),
        enabled: enabled,
        initialValue: value,
        tooltip: 'Change unit',
        position: PopupMenuPosition.under,
        color: AppColours.secondary,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadii.inner),
        ),
        onSelected: (choice) => onChanged?.call(choice),
        itemBuilder: (context) => [
          for (final (choice, label) in options)
            PopupMenuItem<_UnitChoice>(
              value: choice,
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTextStyles.body.copyWith(
                        fontSize: 15,
                        fontWeight: choice == value
                            ? FontWeight.w700
                            : FontWeight.w500,
                        color: AppColours.onDark,
                      ),
                    ),
                  ),
                  if (choice == value)
                    Icon(
                      Icons.check_rounded,
                      size: 18,
                      color: AppColours.primary,
                    ),
                ],
              ),
            ),
        ],
        child: Container(
          height: 34,
          padding: const EdgeInsets.only(left: 10, right: 4),
          decoration: BoxDecoration(
            color: AppColours.surfaceRaised,
            borderRadius: BorderRadius.circular(AppRadii.chip),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                shortLabel,
                style: AppTextStyles.body.copyWith(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  color: colour,
                ),
              ),
              Icon(Icons.expand_more_rounded, size: 20, color: colour),
            ],
          ),
        ),
      ),
    );
  }
}

/// The four meals as tiles with their icons, the selected one filled with
/// the accent.
class MealTilePicker extends StatelessWidget {
  const MealTilePicker({super.key, required this.value, this.onChanged});

  final String? value;
  final ValueChanged<String>? onChanged;

  @override
  Widget build(BuildContext context) {
    const meals = MealLoggingService.mealTypes;
    return Row(
      children: [
        for (var index = 0; index < meals.length; index++) ...[
          if (index > 0) const SizedBox(width: 8),
          Expanded(
            child: _MealOption(
              mealType: meals[index],
              selected: meals[index] == value,
              onTap: onChanged == null
                  ? null
                  : () {
                      HapticFeedback.selectionClick();
                      onChanged!(meals[index]);
                    },
            ),
          ),
        ],
      ],
    );
  }
}

class _MealOption extends StatelessWidget {
  const _MealOption({
    required this.mealType,
    required this.selected,
    required this.onTap,
  });

  final String mealType;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final visual = MealVisuals.forType(mealType);
    return Semantics(
      button: true,
      selected: selected,
      label: mealType,
      child: Material(
        color: selected ? AppColours.primary : AppColours.surfaceRaised,
        borderRadius: BorderRadius.circular(AppRadii.inner),
        child: InkWell(
          borderRadius: BorderRadius.circular(AppRadii.inner),
          onTap: onTap,
          child: SizedBox(
            height: 62,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  visual.icon,
                  size: 22,
                  color: selected ? AppColours.onPrimary : visual.accent,
                ),
                const SizedBox(height: 4),
                ExcludeSemantics(
                  child: Text(
                    mealType,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTextStyles.body.copyWith(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: selected
                          ? AppColours.onPrimary
                          : AppColours.onDark,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
