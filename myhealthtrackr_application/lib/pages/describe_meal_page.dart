import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:myhealthtrackr/services/api_client.dart';
import 'package:myhealthtrackr/services/auth_scope.dart';
import 'package:myhealthtrackr/services/auth_service.dart';
import 'package:myhealthtrackr/services/food_photo_picker.dart';
import 'package:myhealthtrackr/services/food_service.dart';
import 'package:myhealthtrackr/services/meal_estimate_service.dart';
import 'package:myhealthtrackr/themes/app_colours.dart';
import 'package:myhealthtrackr/themes/app_icons.dart';
import 'package:myhealthtrackr/themes/app_text_styles.dart';
import 'package:myhealthtrackr/widgets/add_food_sheet.dart';
import 'package:myhealthtrackr/widgets/app_snack.dart';
import 'package:myhealthtrackr/widgets/app_surface.dart';
import 'package:myhealthtrackr/widgets/edit_estimated_item_dialog.dart';

/// Logs a meal from a sentence, a photo or both. Gemini estimates the foods,
/// then the user checks and corrects them before anything is saved.
///
/// Pops with the meal type the foods were added to.
class DescribeMealPage extends StatefulWidget {
  const DescribeMealPage({
    super.key,
    required this.initialMealType,
    this.logDate,
    this.service = const MealEstimateService(),
    this.photoPicker = const FoodPhotoPicker(),
  });

  final String initialMealType;
  final DateTime? logDate;
  final MealEstimateService service;
  final FoodPhotoPicker photoPicker;

  @override
  State<DescribeMealPage> createState() => _DescribeMealPageState();
}

class _DescribeMealPageState extends State<DescribeMealPage> {
  /// Matches the server's limit.
  static const int _maxDescriptionLength = 500;

  final TextEditingController _description = TextEditingController();
  late String _mealType = widget.initialMealType;
  Uint8List? _photo;

  /// The foods to check, or null while the meal is still being described.
  List<EstimatedMealItem>? _items;
  bool _isBusy = false;

  @override
  void dispose() {
    _description.dispose();
    super.dispose();
  }

  bool get _isReviewing => _items != null;

  void _goBack() {
    if (_isBusy) return;
    if (_isReviewing) {
      setState(() => _items = null);
    } else {
      Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_isReviewing && !_isBusy,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _goBack();
      },
      child: Scaffold(
        backgroundColor: AppColours.background,
        body: SafeArea(
          child: Column(
            children: [
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  children: [
                    _buildTopBar(),
                    const SizedBox(height: 20),
                    if (_isReviewing) ..._buildReview() else ..._buildInput(),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
                child: _isReviewing
                    ? _buildAddButton()
                    : _buildEstimateButton(),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildTopBar() {
    return Row(
      children: [
        AppRoundIconButton(
          icon: AppIcons.arrowBackRounded,
          tooltip: 'Back',
          size: 40,
          onPressed: _isBusy ? null : _goBack,
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Text(
            _isReviewing ? 'Check your meal' : 'Describe a meal',
            style: AppTextStyles.title.copyWith(
              fontSize: 22,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ],
    );
  }

  TextStyle get _hintStyle => AppTextStyles.bodyMuted.copyWith(
    color: AppColours.textSubtle,
    fontSize: 14,
  );

  // Describing ----------------------------------------------------------

  List<Widget> _buildInput() {
    final photo = _photo;
    return [
      TextField(
        controller: _description,
        enabled: !_isBusy,
        minLines: 3,
        maxLines: 6,
        maxLength: _maxDescriptionLength,
        textCapitalization: TextCapitalization.sentences,
        style: AppTextStyles.body,
        decoration: InputDecoration(
          hintText: photo == null
              ? 'e.g. Two eggs on toast and a latte'
              : 'Anything the photo misses? e.g. Oat milk in the latte',
          hintStyle: AppTextStyles.bodyMuted.copyWith(
            color: AppColours.textSubtle,
          ),
          hintMaxLines: 2,
          filled: true,
          fillColor: AppColours.inputFill,
          counterStyle: _hintStyle,
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(AppRadii.inner),
            borderSide: BorderSide.none,
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(AppRadii.inner),
            borderSide: BorderSide(color: AppColours.primary),
          ),
        ),
      ),
      const SizedBox(height: 12),
      if (photo != null)
        _buildPhoto(photo)
      else
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: _isBusy ? null : () => _pickPhoto(fromCamera: true),
                icon: const Icon(Icons.photo_camera_rounded, size: 18),
                label: const Text('Take photo'),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: OutlinedButton.icon(
                onPressed: _isBusy ? null : () => _pickPhoto(fromCamera: false),
                icon: const Icon(Icons.photo_library_rounded, size: 18),
                label: const Text('Choose photo'),
              ),
            ),
          ],
        ),
      const SizedBox(height: 16),
      Text(
        'What you write and any photo are sent to Google Gemini to estimate '
        "the foods. MyHealthTrackr doesn't keep the photo. You check "
        'everything before it goes in your diary.',
        style: _hintStyle,
      ),
    ];
  }

  Widget _buildPhoto(Uint8List photo) {
    return Stack(
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(AppRadii.card),
          child: Image.memory(
            photo,
            height: 240,
            width: double.infinity,
            fit: BoxFit.cover,
            semanticLabel: 'Your meal photo',
          ),
        ),
        Positioned(
          top: 10,
          right: 10,
          child: AppRoundIconButton(
            icon: AppIcons.closeRounded,
            tooltip: 'Remove photo',
            size: 44,
            onPressed: _isBusy ? null : () => setState(() => _photo = null),
          ),
        ),
      ],
    );
  }

  Widget _buildEstimateButton() {
    return ValueListenableBuilder<TextEditingValue>(
      valueListenable: _description,
      builder: (context, value, _) => _PrimaryButton(
        label: _isBusy ? 'Estimating...' : 'Estimate meal',
        isBusy: _isBusy,
        onPressed: value.text.trim().isEmpty && _photo == null
            ? null
            : _estimate,
      ),
    );
  }

  Future<void> _pickPhoto({required bool fromCamera}) async {
    try {
      final photo = await widget.photoPicker.pick(fromCamera: fromCamera);
      if (!mounted || photo == null) return;
      setState(() => _photo = photo);
    } on ApiFailure catch (error) {
      if (mounted) AppSnack.error(context, error.message);
    } catch (_) {
      if (mounted) {
        AppSnack.error(context, "Couldn't open that photo. Try another one.");
      }
    }
  }

  Future<void> _estimate() async {
    FocusScope.of(context).unfocus();
    await _run(
      (session) => widget.service.estimate(
        session: session,
        text: _description.text,
        photo: _photo,
      ),
      onDone: (items) => setState(() => _items = items),
      fallbackError: "That meal couldn't be estimated right now.",
    );
  }

  // Checking ------------------------------------------------------------

  List<Widget> _buildReview() {
    final items = _items!;
    double total(double? Function(EstimatedMealItem item) value) =>
        items.fold(0, (sum, item) => sum + (value(item) ?? 0));

    return [
      Text(
        'These are AI estimates. Tap a food to change it.',
        style: _hintStyle,
      ),
      const SizedBox(height: 14),
      if (items.isEmpty)
        AppCard(
          child: Text(
            'No foods left. Go back to describe the meal again.',
            style: AppTextStyles.bodyMuted,
          ),
        ),
      for (var index = 0; index < items.length; index++) ...[
        if (index > 0) const SizedBox(height: 10),
        _buildItem(items[index], index),
      ],
      const SizedBox(height: 14),
      AppCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Total: ${_kcal(total((item) => item.calories))}',
              style: AppTextStyles.title.copyWith(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 4),
            Text(
              _macros(
                total((item) => item.protein),
                total((item) => item.carbs),
                total((item) => item.fat),
              ),
              style: _hintStyle,
            ),
          ],
        ),
      ),
      const SizedBox(height: 18),
      MealTilePicker(
        value: _mealType,
        onChanged: _isBusy
            ? null
            : (value) => setState(() => _mealType = value),
      ),
    ];
  }

  Widget _buildItem(EstimatedMealItem item, int index) {
    return AppCard(
      padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
      onTap: _isBusy ? null : () => _editItem(index),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item.name,
                  style: AppTextStyles.title.copyWith(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  '${item.amount}${item.unit.suffix} • ${_kcal(item.calories)}',
                  style: AppTextStyles.bodyMuted.copyWith(fontSize: 15),
                ),
                const SizedBox(height: 2),
                Text(
                  _macros(item.protein, item.carbs, item.fat),
                  style: _hintStyle,
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: 'Remove ${item.name}',
            onPressed: _isBusy ? null : () => _removeItem(index),
            icon: Icon(AppIcons.closeRounded, color: AppColours.danger),
          ),
        ],
      ),
    );
  }

  Widget _buildAddButton() {
    final count = _items!.length;
    return _PrimaryButton(
      label: _isBusy
          ? 'Adding...'
          : count == 0
          ? 'Nothing to add'
          : 'Add $count item${count == 1 ? '' : 's'} to $_mealType',
      isBusy: _isBusy,
      onPressed: count == 0 ? null : _addToDiary,
    );
  }

  Future<void> _editItem(int index) async {
    final updated = await showDialog<EstimatedMealItem>(
      context: context,
      builder: (_) => EditEstimatedItemDialog(item: _items![index]),
    );
    if (!mounted || updated == null) return;
    setState(() => _items = [..._items!]..[index] = updated);
  }

  void _removeItem(int index) {
    setState(() => _items = [..._items!]..removeAt(index));
  }

  Future<void> _addToDiary() async {
    await _run(
      (session) => widget.service.log(
        session: session,
        items: _items!,
        mealType: _mealType,
        logDate: widget.logDate,
      ),
      onDone: (_) => Navigator.of(context).pop(_mealType),
      fallbackError: "Those foods couldn't be added right now.",
    );
  }

  /// Runs a request with the buttons locked, and shows what went wrong if
  /// it fails. What the user entered stays on screen so they can try again.
  Future<void> _run<T>(
    Future<T> Function(AuthSession session) request, {
    required void Function(T result) onDone,
    required String fallbackError,
  }) async {
    setState(() => _isBusy = true);
    String? error;
    try {
      final result = await AuthScope.of(
        context,
      ).withAuthenticatedSession(request);
      if (!mounted) return;
      onDone(result);
    } on ApiFailure catch (failure) {
      error = failure.message;
    } on AuthFailure catch (failure) {
      error = failure.message;
    } catch (_) {
      error = fallbackError;
    }
    if (!mounted) return;
    setState(() => _isBusy = false);
    if (error != null) AppSnack.error(context, error);
  }

  static String _kcal(double value) =>
      FoodService.formatCalories(value.roundToDouble());

  static String _macros(double? protein, double? carbs, double? fat) {
    String grams(double? value) =>
        FoodService.formatMetric(value?.roundToDouble());
    return 'Protein ${grams(protein)} • Carbs ${grams(carbs)} • Fat ${grams(fat)}';
  }
}

class _PrimaryButton extends StatelessWidget {
  const _PrimaryButton({
    required this.label,
    required this.isBusy,
    required this.onPressed,
  });

  final String label;
  final bool isBusy;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      child: FilledButton(
        onPressed: isBusy ? null : onPressed,
        style: FilledButton.styleFrom(
          backgroundColor: AppColours.primary,
          foregroundColor: AppColours.onPrimary,
          disabledBackgroundColor: AppColours.primary.withValues(alpha: 0.45),
          padding: const EdgeInsets.symmetric(vertical: 14),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (isBusy) ...[
              SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(
                  strokeWidth: 2.4,
                  color: AppColours.onPrimary,
                ),
              ),
              const SizedBox(width: 10),
            ],
            Flexible(child: Text(label)),
          ],
        ),
      ),
    );
  }
}
