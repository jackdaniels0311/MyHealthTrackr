import 'package:flutter/material.dart';
import 'package:myhealthtrackr/services/meal_estimate_service.dart';
import 'package:myhealthtrackr/themes/app_colours.dart';
import 'package:myhealthtrackr/themes/app_text_styles.dart';

/// Corrects one estimated food. Changing the amount rescales its nutrition;
/// the calories and macros can also be typed over.
class EditEstimatedItemDialog extends StatefulWidget {
  const EditEstimatedItemDialog({super.key, required this.item});

  final EstimatedMealItem item;

  @override
  State<EditEstimatedItemDialog> createState() =>
      _EditEstimatedItemDialogState();
}

class _EditEstimatedItemDialogState extends State<EditEstimatedItemDialog> {
  late final _name = TextEditingController(text: widget.item.name);
  late final _amount = TextEditingController(text: '${widget.item.amount}');
  late final _calories = TextEditingController(
    text: _format(widget.item.calories),
  );
  late final _protein = TextEditingController(
    text: _format(widget.item.protein),
  );
  late final _carbs = TextEditingController(text: _format(widget.item.carbs));
  late final _fat = TextEditingController(text: _format(widget.item.fat));
  String? _error;

  @override
  void dispose() {
    for (final controller in [
      _name,
      _amount,
      _calories,
      _protein,
      _carbs,
      _fat,
    ]) {
      controller.dispose();
    }
    super.dispose();
  }

  static String _format(double? value) {
    if (value == null) return '';
    final text = value.toStringAsFixed(1);
    return text.endsWith('.0') ? text.substring(0, text.length - 2) : text;
  }

  static double? _parse(TextEditingController controller) =>
      double.tryParse(controller.text.trim().replaceAll(',', '.'));

  /// The typed amount, or null if it can't be used.
  int? get _typedAmount {
    final amount = _parse(_amount)?.round();
    if (amount == null || amount < 1 || amount > EstimatedMealItem.maxAmount) {
      return null;
    }
    return amount;
  }

  void _rescale(String _) {
    final amount = _typedAmount;
    if (amount == null) return;
    final scaled = widget.item.withAmount(amount);
    _calories.text = _format(scaled.calories);
    _protein.text = _format(scaled.protein);
    _carbs.text = _format(scaled.carbs);
    _fat.text = _format(scaled.fat);
  }

  void _save() {
    final name = _name.text.trim();
    final amount = _typedAmount;
    final calories = _parse(_calories);
    final macros = [_protein, _carbs, _fat];
    final hasBadMacro = macros.any((controller) {
      if (controller.text.trim().isEmpty) return false;
      final value = _parse(controller);
      return value == null || value < 0 || value > 1000;
    });

    String? error;
    if (name.isEmpty) {
      error = 'Enter a name.';
    } else if (amount == null) {
      error = 'Enter an amount from 1 to ${EstimatedMealItem.maxAmount}.';
    } else if (calories == null || calories < 0 || calories > 20000) {
      error = 'Enter the calories, up to 20000.';
    } else if (hasBadMacro) {
      error = 'Enter macros from 0 to 1000g, or leave them blank.';
    }
    if (error != null) {
      setState(() => _error = error);
      return;
    }

    final scaled = widget.item.withAmount(amount!);
    Navigator.of(context).pop(
      EstimatedMealItem(
        name: name,
        amount: amount,
        unit: widget.item.unit,
        calories: calories!,
        protein: _parse(_protein),
        carbs: _parse(_carbs),
        fat: _parse(_fat),
        fibre: scaled.fibre,
        sugar: scaled.sugar,
      ),
    );
  }

  Widget _field(
    TextEditingController controller,
    String label, {
    String? suffix,
    ValueChanged<String>? onChanged,
  }) {
    final isNumber = suffix != null;
    return TextField(
      controller: controller,
      onChanged: onChanged,
      maxLength: isNumber ? null : 255,
      keyboardType: isNumber
          ? const TextInputType.numberWithOptions(decimal: true)
          : TextInputType.text,
      textCapitalization: TextCapitalization.sentences,
      style: AppTextStyles.body.copyWith(fontWeight: FontWeight.w600),
      decoration: InputDecoration(
        labelText: label,
        suffixText: suffix,
        counterText: '',
        labelStyle: AppTextStyles.bodyMuted.copyWith(fontSize: 14),
        suffixStyle: AppTextStyles.bodyMuted.copyWith(fontSize: 14),
        filled: true,
        fillColor: AppColours.background.withValues(alpha: 0.65),
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 12,
          vertical: 14,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: AppColours.borderLight),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: AppColours.primary),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: AppColours.secondary,
      title: Text(
        'Edit food',
        style: AppTextStyles.title.copyWith(fontSize: 22),
      ),
      contentPadding: const EdgeInsets.fromLTRB(24, 20, 24, 0),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _field(_name, 'Food'),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: _field(
                    _amount,
                    'Amount',
                    suffix: widget.item.unit.suffix,
                    onChanged: _rescale,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(child: _field(_calories, 'Calories', suffix: 'kcal')),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(child: _field(_protein, 'Protein', suffix: 'g')),
                const SizedBox(width: 8),
                Expanded(child: _field(_carbs, 'Carbs', suffix: 'g')),
                const SizedBox(width: 8),
                Expanded(child: _field(_fat, 'Fat', suffix: 'g')),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              _error ?? 'Changing the amount updates the rest.',
              style: AppTextStyles.bodyMuted.copyWith(
                color: _error == null
                    ? AppColours.textSubtle
                    : AppColours.danger,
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
        FilledButton(
          onPressed: _save,
          style: FilledButton.styleFrom(
            backgroundColor: AppColours.primary,
            foregroundColor: AppColours.onPrimary,
          ),
          child: const Text('Save'),
        ),
      ],
    );
  }
}
