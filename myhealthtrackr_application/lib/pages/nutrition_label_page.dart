import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:myhealthtrackr/services/api_client.dart';
import 'package:myhealthtrackr/services/auth_scope.dart';
import 'package:myhealthtrackr/services/auth_service.dart';
import 'package:myhealthtrackr/services/food_photo_picker.dart';
import 'package:myhealthtrackr/services/food_service.dart';
import 'package:myhealthtrackr/services/label_food_service.dart';
import 'package:myhealthtrackr/themes/app_colours.dart';
import 'package:myhealthtrackr/themes/app_icons.dart';
import 'package:myhealthtrackr/themes/app_text_styles.dart';
import 'package:myhealthtrackr/widgets/app_snack.dart';
import 'package:myhealthtrackr/widgets/app_surface.dart';
import 'package:myhealthtrackr/widgets/keyboard_dismiss_on_tap.dart';

/// Adds a food whose barcode wasn't found: photograph its nutrition label,
/// check the numbers, and save it for the next scan. The numbers can also be
/// typed in. Pops with the saved [FoodProduct].
class NutritionLabelPage extends StatefulWidget {
  const NutritionLabelPage({
    super.key,
    required this.barcode,
    this.saved,
    this.service = const LabelFoodService(),
    this.photoPicker = const FoodPhotoPicker(),
  });

  final String barcode;

  /// A food added earlier, to correct it. Opens straight on its numbers.
  final FoodProduct? saved;
  final LabelFoodService service;
  final FoodPhotoPicker photoPicker;

  @override
  State<NutritionLabelPage> createState() => _NutritionLabelPageState();
}

enum _Step { photo, reading, details }

class _NutritionLabelPageState extends State<NutritionLabelPage> {
  final _formKey = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _brand = TextEditingController();
  final _serving = TextEditingController();
  final _calories = TextEditingController();
  final _protein = TextEditingController();
  final _carbs = TextEditingController();
  final _fat = TextEditingController();
  final _fibre = TextEditingController();
  final _sugar = TextEditingController();

  _Step _step = _Step.photo;
  FoodUnit _unit = FoodUnit.grams;
  bool _fromPhoto = false;
  bool _needsChecking = false;
  bool _isSaving = false;

  @override
  void initState() {
    super.initState();
    final saved = widget.saved;
    if (saved != null) _fill(LabelFood.fromProduct(saved));
  }

  @override
  void dispose() {
    for (final controller in [
      _name,
      _brand,
      _serving,
      _calories,
      _protein,
      _carbs,
      _fat,
      _fibre,
      _sugar,
    ]) {
      controller.dispose();
    }
    super.dispose();
  }

  void _fill(LabelFood food) {
    String text(double? value) => value == null
        ? ''
        : value == value.roundToDouble()
        ? value.toStringAsFixed(0)
        : value.toString();

    _name.text = food.name ?? '';
    _brand.text = food.brand ?? '';
    _serving.text = text(food.servingSize);
    _calories.text = text(food.calories);
    _protein.text = text(food.protein);
    _carbs.text = text(food.carbs);
    _fat.text = text(food.fat);
    _fibre.text = text(food.fibre);
    _sugar.text = text(food.sugar);
    _unit = food.unit;
    _needsChecking = food.needsChecking;
    _step = _Step.details;
  }

  Future<void> _readPhoto({required bool fromCamera}) async {
    try {
      final photo = await widget.photoPicker.pick(fromCamera: fromCamera);
      if (photo == null || !mounted) return;
      setState(() => _step = _Step.reading);
      final food = await AuthScope.of(context).withAuthenticatedSession(
        (session) => widget.service.readLabel(session: session, photo: photo),
      );
      if (!mounted) return;
      setState(() {
        _fromPhoto = true;
        _fill(food);
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => _step = _Step.photo);
      AppSnack.error(
        context,
        _messageFor(error, 'Something went wrong while reading that label.'),
      );
    }
  }

  Future<void> _save() async {
    if (_isSaving || !_formKey.currentState!.validate()) return;
    setState(() => _isSaving = true);
    final brand = _brand.text.trim();
    final food = LabelFood(
      name: _name.text.trim(),
      brand: brand.isEmpty ? null : brand,
      unit: _unit,
      servingSize: _parse(_serving.text),
      calories: _parse(_calories.text),
      protein: _parse(_protein.text),
      carbs: _parse(_carbs.text),
      fat: _parse(_fat.text),
      fibre: _parse(_fibre.text),
      sugar: _parse(_sugar.text),
    );
    try {
      final product = await AuthScope.of(context).withAuthenticatedSession(
        (session) => widget.service.save(
          session: session,
          barcode: widget.barcode,
          food: food,
        ),
      );
      if (!mounted) return;
      Navigator.of(context).pop(product);
    } catch (error) {
      if (!mounted) return;
      setState(() => _isSaving = false);
      AppSnack.error(
        context,
        _messageFor(error, "Couldn't save this food. Please try again."),
      );
    }
  }

  static String _messageFor(Object error, String fallback) => switch (error) {
    ApiFailure() => error.message,
    AuthFailure() => error.message,
    _ => fallback,
  };

  static double? _parse(String text) =>
      double.tryParse(text.trim().replaceAll(',', '.'));

  /// Null when [text] is a number from 0 (or just above it) to [max].
  static String? _checkNumber(
    String? text, {
    required double max,
    bool required = false,
    bool allowZero = true,
  }) {
    final trimmed = text?.trim() ?? '';
    if (trimmed.isEmpty) return required ? 'Needed' : null;
    final value = _parse(trimmed);
    if (value == null) return 'Not a number';
    if (value < 0 || (value == 0 && !allowZero)) return 'Too low';
    if (value > max) return 'Too high';
    return null;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColours.background,
      body: KeyboardDismissOnTap(
        child: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AppRoundIconButton(
                  icon: AppIcons.arrowBackRounded,
                  tooltip: 'Back',
                  size: 40,
                  onPressed: _isSaving
                      ? null
                      : () => Navigator.of(context).maybePop(),
                ),
                const SizedBox(height: 18),
                Text(
                  _step == _Step.details
                      ? widget.saved != null
                            ? 'Edit nutrition'
                            : 'Check the details'
                      : 'Add from the label',
                  style: AppTextStyles.headline.copyWith(
                    fontSize: 28,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Barcode ${widget.barcode}',
                  style: AppTextStyles.bodyMuted.copyWith(
                    color: AppColours.textSubtle,
                    fontSize: 14,
                  ),
                ),
                const SizedBox(height: 18),
                switch (_step) {
                  _Step.photo => _buildPhotoStep(),
                  _Step.reading => _buildReading(),
                  _Step.details => _buildDetails(),
                },
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildPhotoStep() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Photograph the nutrition table',
                style: AppTextStyles.title.copyWith(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'Fit the whole table in the picture, hold the pack flat and avoid glare. You can check every number before it’s saved.',
                style: AppTextStyles.bodyMuted.copyWith(
                  color: AppColours.textMuted,
                  fontSize: 15,
                ),
              ),
              const SizedBox(height: 12),
              Text(
                'The photo is sent to Google Gemini to be read. We don’t keep it.',
                style: AppTextStyles.bodyMuted.copyWith(
                  color: AppColours.textSubtle,
                  fontSize: 13,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),
        FilledButton.icon(
          onPressed: () => _readPhoto(fromCamera: true),
          style: _primaryStyle,
          icon: const Icon(Icons.photo_camera_outlined, size: 20),
          label: const Text('Take photo'),
        ),
        const SizedBox(height: 10),
        OutlinedButton.icon(
          onPressed: () => _readPhoto(fromCamera: false),
          style: OutlinedButton.styleFrom(
            backgroundColor: AppColours.surfaceRaised,
            foregroundColor: AppColours.onDark,
            side: BorderSide.none,
            padding: const EdgeInsets.symmetric(vertical: 14),
          ),
          icon: const Icon(Icons.photo_library_outlined, size: 20),
          label: const Text('Choose photo'),
        ),
        const SizedBox(height: 6),
        TextButton(
          onPressed: () => setState(() => _step = _Step.details),
          style: TextButton.styleFrom(
            foregroundColor: AppColours.textMuted,
            padding: const EdgeInsets.symmetric(vertical: 13),
          ),
          child: const Text('Type it in instead'),
        ),
      ],
    );
  }

  Widget _buildReading() {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 72),
      child: Center(
        child: Column(
          children: [
            CircularProgressIndicator(color: AppColours.primary),
            const SizedBox(height: 18),
            Text(
              'Reading the label…',
              style: AppTextStyles.body.copyWith(fontWeight: FontWeight.w700),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDetails() {
    final per = 'per 100 ${_unit.suffix}';
    return Form(
      key: _formKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_fromPhoto) ...[_buildCheckNote(), const SizedBox(height: 14)],
          AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _buildField(
                  'Name',
                  _name,
                  key: 'label-name',
                  hint: 'e.g. Oat biscuits',
                  maxLength: 200,
                  validator: (text) =>
                      (text ?? '').trim().isEmpty ? 'Give it a name' : null,
                ),
                const SizedBox(height: 14),
                _buildField(
                  'Brand',
                  _brand,
                  key: 'label-brand',
                  hint: 'Optional',
                  maxLength: 50,
                ),
                const SizedBox(height: 14),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: _buildNumber(
                        'Serving size',
                        _serving,
                        key: 'label-serving',
                        suffix: _unit.suffix,
                        hint: 'Optional',
                        max: 2000,
                        allowZero: false,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(child: _buildUnitPicker()),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Nutrition $per',
                  style: AppTextStyles.title.copyWith(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 14),
                _buildNumber(
                  'Calories',
                  _calories,
                  key: 'label-calories',
                  suffix: 'kcal',
                  // Matches the API. Pure fat has 900 kcal per 100 g, so
                  // anything higher is usually the kJ figure.
                  max: 950,
                  required: true,
                ),
                const SizedBox(height: 14),
                _buildPair(
                  _buildNumber('Protein', _protein, key: 'label-protein'),
                  _buildNumber('Carbs', _carbs, key: 'label-carbs'),
                ),
                const SizedBox(height: 14),
                _buildPair(
                  _buildNumber('Fat', _fat, key: 'label-fat'),
                  _buildNumber('Sugar', _sugar, key: 'label-sugar'),
                ),
                const SizedBox(height: 14),
                _buildPair(
                  _buildNumber('Fibre', _fibre, key: 'label-fibre'),
                  const SizedBox.shrink(),
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),
          FilledButton(
            onPressed: _isSaving ? null : _save,
            style: _primaryStyle,
            child: Text(_isSaving ? 'Saving…' : 'Save food'),
          ),
          if (widget.saved == null) ...[
            const SizedBox(height: 6),
            TextButton(
              onPressed: _isSaving
                  ? null
                  : () => setState(() => _step = _Step.photo),
              style: TextButton.styleFrom(
                foregroundColor: AppColours.textMuted,
                padding: const EdgeInsets.symmetric(vertical: 13),
              ),
              child: Text(_fromPhoto ? 'Try another photo' : 'Use a photo'),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildCheckNote() {
    final colour = _needsChecking ? AppColours.warning : AppColours.success;
    return AppCard(
      padding: const EdgeInsets.all(14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            _needsChecking
                ? Icons.error_outline_rounded
                : AppIcons.checkRounded,
            color: colour,
            size: 20,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              _needsChecking
                  ? 'Some numbers are missing or don’t add up. Compare them with the label before you save.'
                  : 'Read from your photo. Compare the numbers with the label before you save.',
              style: AppTextStyles.body.copyWith(fontSize: 14),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPair(Widget left, Widget right) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Expanded(child: left),
      const SizedBox(width: 12),
      Expanded(child: right),
    ],
  );

  Widget _buildUnitPicker() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildLabel('Measured in'),
        const SizedBox(height: 8),
        SizedBox(
          width: double.infinity,
          height: 48,
          child: SegmentedButton<FoodUnit>(
            showSelectedIcon: false,
            style: SegmentedButton.styleFrom(
              backgroundColor: AppColours.inputFill,
              foregroundColor: AppColours.textMuted,
              selectedBackgroundColor: AppColours.primary,
              selectedForegroundColor: AppColours.onPrimary,
              side: BorderSide.none,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(AppRadii.inner),
              ),
            ),
            segments: [
              for (final unit in FoodUnit.values)
                ButtonSegment(value: unit, label: Text(unit.suffix)),
            ],
            selected: {_unit},
            onSelectionChanged: (selection) =>
                setState(() => _unit = selection.first),
          ),
        ),
      ],
    );
  }

  Widget _buildLabel(String text) => Text(
    text,
    style: AppTextStyles.label.copyWith(color: AppColours.onDark, fontSize: 14),
  );

  Widget _buildNumber(
    String label,
    TextEditingController controller, {
    required String key,
    String suffix = 'g',
    String? hint,
    double max = 100,
    bool required = false,
    bool allowZero = true,
  }) {
    return _buildField(
      label,
      controller,
      key: key,
      suffix: suffix,
      hint: hint,
      numeric: true,
      validator: (text) => _checkNumber(
        text,
        max: max,
        required: required,
        allowZero: allowZero,
      ),
    );
  }

  Widget _buildField(
    String label,
    TextEditingController controller, {
    required String key,
    String? hint,
    String? suffix,
    int? maxLength,
    bool numeric = false,
    FormFieldValidator<String>? validator,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildLabel(label),
        const SizedBox(height: 8),
        TextFormField(
          key: ValueKey(key),
          controller: controller,
          validator: validator,
          autovalidateMode: AutovalidateMode.onUserInteraction,
          keyboardType: numeric
              ? const TextInputType.numberWithOptions(decimal: true)
              : TextInputType.text,
          textCapitalization: numeric
              ? TextCapitalization.none
              : TextCapitalization.sentences,
          textInputAction: TextInputAction.next,
          inputFormatters: [
            if (numeric) FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
            if (maxLength != null) LengthLimitingTextInputFormatter(maxLength),
          ],
          style: AppTextStyles.body.copyWith(fontWeight: FontWeight.w600),
          decoration: InputDecoration(
            isDense: true,
            filled: true,
            fillColor: AppColours.inputFill,
            hintText: hint,
            hintStyle: AppTextStyles.body.copyWith(color: AppColours.textFaint),
            suffixText: suffix,
            suffixStyle: AppTextStyles.body.copyWith(
              color: AppColours.textMuted,
            ),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(AppRadii.inner),
              borderSide: BorderSide.none,
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(AppRadii.inner),
              borderSide: BorderSide(color: AppColours.primary, width: 1.5),
            ),
          ),
        ),
      ],
    );
  }

  ButtonStyle get _primaryStyle => FilledButton.styleFrom(
    backgroundColor: AppColours.primary,
    foregroundColor: AppColours.onPrimary,
    disabledBackgroundColor: AppColours.primary.withValues(alpha: 0.45),
    padding: const EdgeInsets.symmetric(vertical: 14),
  );
}
