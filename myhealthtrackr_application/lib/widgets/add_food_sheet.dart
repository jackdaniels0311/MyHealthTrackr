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
}) async {
  final result = await showAddFoodSheetForResult(
    context,
    product: product,
    initialMealType: initialMealType,
    logDate: logDate,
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
    ),
  );
}

/// What [AddFoodSheet] pops with once the food is logged.
class AddFoodResult {
  const AddFoodResult(this.mealType, this.outcome);

  final String mealType;
  final LogOutcome outcome;
}

/// Whether [product] has enough to work out a portion in grams, which the
/// sheet needs. Quick-add calorie entries in the history have no grams.
bool canPickPortion(FoodProduct product) {
  final size = product.servingSize;
  final grams = size == null ? null : product.parseServingSizeGrams(size);
  final hasPer100g =
      product.nutrients.caloriesPer100g != null ||
      product.nutrients.proteinPer100g != null;
  return (grams != null && grams > 0) || hasPer100g;
}

enum _Unit { servings, grams }

class AddFoodSheet extends StatefulWidget {
  const AddFoodSheet({
    super.key,
    required this.product,
    this.initialMealType,
    this.logDate,
  });

  final FoodProduct product;
  final String? initialMealType;
  final DateTime? logDate;

  @override
  State<AddFoodSheet> createState() => _AddFoodSheetState();
}

class _AddFoodSheetState extends State<AddFoodSheet> {
  final MealLoggingService _mealLoggingService = const MealLoggingService();
  late final TextEditingController _amountController;
  final FocusNode _amountFocus = FocusNode();

  /// Grams in one serving, when the food has a serving size.
  double? _servingGrams;
  late _Unit _unit;
  late String _mealType;
  bool _isSaving = false;

  FoodProduct get _product => widget.product;

  @override
  void initState() {
    super.initState();
    final size = _product.servingSize;
    final grams = size == null ? null : _product.parseServingSizeGrams(size);
    _servingGrams = grams != null && grams > 0 ? grams : null;

    double amount;
    if (_servingGrams != null) {
      _unit = _Unit.servings;
      // A food from the history starts at the portion logged last time.
      amount = _product.isQuickAdd ? (_product.servingQuantity ?? 1) : 1;
      if (amount <= 0) amount = 1;
    } else {
      _unit = _Unit.grams;
      amount = 100;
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

  /// Total grams being logged, or null when the amount is not valid.
  double? get _totalGrams {
    final amount = _amount;
    if (amount == null) return null;
    return _unit == _Unit.servings ? amount * _servingGrams! : amount;
  }

  ResolvedFoodNutrients get _nutrients {
    final amount = _amount;
    if (amount == null) return const ResolvedFoodNutrients();
    return _unit == _Unit.servings
        ? _product.resolveNutrientsForServingSize(
            _format(_servingGrams!),
            amount,
          )
        : _product.resolveNutrientsForServingSize(_format(amount), 1);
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
    final step = _unit == _Unit.servings ? 0.5 : 10.0;
    final minimum = _unit == _Unit.servings ? 0.5 : 1.0;
    var next = current + step * direction;
    if (direction > 0 && _unit == _Unit.grams) {
      // Snap 37g up to 40g rather than 47g.
      next = ((current / step).floor() + 1) * step;
    } else if (direction < 0 && _unit == _Unit.grams) {
      next = ((current / step).ceil() - 1) * step;
    }
    if (next < minimum) next = minimum;
    HapticFeedback.selectionClick();
    _setAmount(next);
  }

  void _switchUnit(_Unit unit) {
    if (unit == _unit) return;
    final grams = _totalGrams;
    setState(() => _unit = unit);
    if (grams == null) {
      _setAmount(unit == _Unit.servings ? 1 : 100);
      return;
    }
    if (unit == _Unit.grams) {
      _setAmount(grams.roundToDouble());
    } else {
      final servings = (grams / _servingGrams! * 10).round() / 10;
      _setAmount(servings <= 0 ? 0.5 : servings);
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    final nutrients = _nutrients;
    final visual = MealVisuals.forType(_mealType);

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
              const SizedBox(height: 16),
              _buildPreview(nutrients),
              const SizedBox(height: 22),
              _buildSectionLabel('Amount'),
              const SizedBox(height: 10),
              _buildAmountPicker(),
              const SizedBox(height: 22),
              _buildSectionLabel('Meal'),
              const SizedBox(height: 10),
              _buildMealPicker(),
              const SizedBox(height: 22),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: _isSaving || _amount == null ? null : _add,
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
                      : Icon(visual.icon, size: 20),
                  label: Text(
                    _isSaving ? 'Adding…' : 'Add to $_mealType',
                    style: AppTextStyles.button.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHeader() {
    final details = <String>[
      if (_product.subtitle.trim().isNotEmpty) _product.subtitle.trim(),
      if (_product.isFavourite) 'Favourite',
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
          onPressed: _isSaving ? null : () => Navigator.of(context).pop(),
        ),
      ],
    );
  }

  Widget _buildPreview(ResolvedFoodNutrients nutrients) {
    final grams = _totalGrams;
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
              if (grams != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 2),
                  child: Text(
                    '${_format(grams.roundToDouble())}g',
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
    final servingGrams = _servingGrams;
    final presets = _unit == _Unit.servings
        ? const <double>[0.5, 1, 1.5, 2]
        : const <double>[50, 100, 150, 200];
    final amount = _amount;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (servingGrams != null) ...[
          _Segmented<_Unit>(
            value: _unit,
            onChanged: _isSaving ? null : _switchUnit,
            options: [
              (
                _Unit.servings,
                'Servings of ${_format(servingGrams.roundToDouble())}g',
              ),
              (_Unit.grams, 'Grams'),
            ],
          ),
          const SizedBox(height: 12),
        ],
        Row(
          children: [
            _StepButton(
              icon: Icons.remove_rounded,
              tooltip: 'Less',
              onPressed: _isSaving ? null : () => _step(-1),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: TextField(
                controller: _amountController,
                focusNode: _amountFocus,
                enabled: !_isSaving,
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
                  // The unit control above names servings; grams-only
                  // foods have no control, so their unit shows here.
                  suffixText: _unit == _Unit.grams ? 'g' : null,
                  suffixStyle: AppTextStyles.bodyMuted.copyWith(
                    color: AppColours.textMuted,
                    fontSize: 17,
                  ),
                  // Balances the suffix so the number stays centred.
                  prefixText: _unit == _Unit.grams ? ' ' : null,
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
              onPressed: _isSaving ? null : () => _step(1),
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
                      : '${_format(presets[index])}g',
                  selected: amount == presets[index],
                  onTap: _isSaving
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
      ],
    );
  }

  Widget _buildMealPicker() {
    return Row(
      children: [
        for (
          var index = 0;
          index < MealLoggingService.mealTypes.length;
          index++
        ) ...[
          if (index > 0) const SizedBox(width: 8),
          Expanded(
            child: _MealOption(
              mealType: MealLoggingService.mealTypes[index],
              selected: MealLoggingService.mealTypes[index] == _mealType,
              onTap: _isSaving
                  ? null
                  : () => setState(
                      () => _mealType = MealLoggingService.mealTypes[index],
                    ),
            ),
          ),
        ],
      ],
    );
  }

  Future<void> _add() async {
    final amount = _amount;
    if (amount == null) return;
    final String servingSize;
    final double quantity;
    if (_unit == _Unit.servings) {
      servingSize = _format(_servingGrams!);
      quantity = amount;
    } else {
      final grams = amount.round();
      if (grams <= 0) {
        AppSnack.show(context, 'Enter at least 1g.');
        return;
      }
      servingSize = '$grams';
      quantity = 1;
    }

    _amountFocus.unfocus();
    setState(() => _isSaving = true);
    try {
      final outcome = await AuthScope.of(context).withAuthenticatedSession((
        session,
      ) {
        return _mealLoggingService.addFoodToMeal(
          session: session,
          product: _product,
          mealType: _mealType,
          servingSize: servingSize,
          servingQuantity: quantity,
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
        'Unable to add this item right now. Please try again.',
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

class _Segmented<T> extends StatelessWidget {
  const _Segmented({
    required this.value,
    required this.onChanged,
    required this.options,
  });

  final T value;
  final ValueChanged<T>? onChanged;
  final List<(T, String)> options;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: AppColours.surfaceRaised,
        borderRadius: BorderRadius.circular(AppRadii.inner),
      ),
      child: Row(
        children: [
          for (final (option, label) in options)
            Expanded(
              child: Semantics(
                button: true,
                selected: option == value,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: onChanged == null ? null : () => onChanged!(option),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 160),
                    height: 36,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: option == value
                          ? AppColours.secondary
                          : AppColours.transparent,
                      borderRadius: BorderRadius.circular(AppRadii.chip + 1),
                      border: option == value
                          ? Border.all(color: AppColours.panelBorder)
                          : null,
                    ),
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTextStyles.body.copyWith(
                        fontSize: 14,
                        fontWeight: option == value
                            ? FontWeight.w700
                            : FontWeight.w500,
                        color: option == value
                            ? AppColours.onDark
                            : AppColours.textMuted,
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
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
