import 'package:flutter/material.dart';
import 'package:myhealthtrackr/themes/app_colours.dart';
import 'package:myhealthtrackr/themes/app_text_styles.dart';

class QuickAddValues {
  const QuickAddValues({
    required this.calories,
    this.protein,
    this.carbs,
    this.fat,
    this.label,
  });

  final double calories;
  final double? protein;
  final double? carbs;
  final double? fat;
  final String? label;
}

/// Asks for calories, optional macros and a label. Used for the diary's
/// Quick add, and for saving a restaurant item from search.
class QuickAddDialog extends StatefulWidget {
  const QuickAddDialog({
    super.key,
    required this.mealType,
    this.title,
    this.labelText = 'Label (optional)',
    this.labelHint = 'e.g. Office cake',
    this.labelRequired = false,
    this.footnote =
        'Macros are optional. Labelled entries show up in your recent foods.',
  });

  final String mealType;

  /// Defaults to "Quick add to <meal>".
  final String? title;
  final String labelText;
  final String labelHint;
  final bool labelRequired;
  final String footnote;

  @override
  State<QuickAddDialog> createState() => _QuickAddDialogState();
}

class _QuickAddDialogState extends State<QuickAddDialog> {
  final _calories = TextEditingController();
  final _protein = TextEditingController();
  final _carbs = TextEditingController();
  final _fat = TextEditingController();
  final _label = TextEditingController();
  String? _error;

  @override
  void dispose() {
    for (final controller in [_calories, _protein, _carbs, _fat, _label]) {
      controller.dispose();
    }
    super.dispose();
  }

  double? _parse(TextEditingController controller) =>
      double.tryParse(controller.text.trim().replaceAll(',', '.'));

  void _submit() {
    final calories = _parse(_calories);
    if (calories == null || calories <= 0) {
      setState(() => _error = 'Enter the calories to add.');
      return;
    }
    if (widget.labelRequired && _label.text.trim().isEmpty) {
      setState(() => _error = 'Enter the name of the item.');
      return;
    }
    Navigator.of(context).pop(
      QuickAddValues(
        calories: calories,
        protein: _parse(_protein),
        carbs: _parse(_carbs),
        fat: _parse(_fat),
        label: _label.text,
      ),
    );
  }

  InputDecoration _decoration(String label, {String? suffix, String? hint}) {
    return InputDecoration(
      labelText: label,
      hintText: hint,
      suffixText: suffix,
      labelStyle: AppTextStyles.bodyMuted.copyWith(
        color: AppColours.textSubtle,
        fontSize: 14,
      ),
      hintStyle: AppTextStyles.bodyMuted.copyWith(color: AppColours.textSubtle),
      suffixStyle: AppTextStyles.body.copyWith(
        color: AppColours.textMuted,
        fontWeight: FontWeight.w700,
      ),
      filled: true,
      fillColor: AppColours.background.withValues(alpha: 0.65),
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: AppColours.borderLight),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: AppColours.primary),
      ),
    );
  }

  Widget _numberField(
    TextEditingController controller,
    String label, {
    String suffix = 'g',
    bool autofocus = false,
  }) {
    return TextField(
      controller: controller,
      autofocus: autofocus,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      textInputAction: TextInputAction.next,
      style: TextStyle(
        fontFamily: AppTextStyles.fontFamily,
        color: AppColours.onDark,
        fontSize: 17,
        fontWeight: FontWeight.w600,
      ),
      decoration: _decoration(label, suffix: suffix),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: AppColours.secondary,
      title: Text(
        widget.title ?? 'Quick add to ${widget.mealType}',
        style: AppTextStyles.title.copyWith(
          color: AppColours.onDark,
          fontSize: 22,
        ),
      ),
      contentPadding: const EdgeInsets.fromLTRB(24, 20, 24, 0),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _numberField(
              _calories,
              'Calories',
              suffix: 'kcal',
              autofocus: true,
            ),
            if (_error != null) ...[
              const SizedBox(height: 6),
              Text(
                _error!,
                style: AppTextStyles.bodyMuted.copyWith(
                  color: AppColours.danger,
                  fontSize: 13,
                ),
              ),
            ],
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(child: _numberField(_protein, 'Protein')),
                const SizedBox(width: 8),
                Expanded(child: _numberField(_carbs, 'Carbs')),
                const SizedBox(width: 8),
                Expanded(child: _numberField(_fat, 'Fat')),
              ],
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _label,
              textCapitalization: TextCapitalization.sentences,
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => _submit(),
              style: TextStyle(
                fontFamily: AppTextStyles.fontFamily,
                color: AppColours.onDark,
                fontSize: 17,
                fontWeight: FontWeight.w600,
              ),
              decoration: _decoration(
                widget.labelText,
                hint: widget.labelHint,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              widget.footnote,
              style: AppTextStyles.bodyMuted.copyWith(
                color: AppColours.textSubtle,
                fontSize: 13,
              ),
            ),
            const SizedBox(height: 12),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(
            'Cancel',
            style: AppTextStyles.button.copyWith(color: AppColours.textMuted),
          ),
        ),
        ElevatedButton(
          onPressed: _submit,
          style: ElevatedButton.styleFrom(
            backgroundColor: AppColours.primary,
            foregroundColor: AppColours.onPrimary,
          ),
          child: const Text('Add'),
        ),
      ],
    );
  }
}
