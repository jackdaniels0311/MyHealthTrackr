import 'package:flutter/material.dart';
import 'package:myhealthtrackr/services/auth_scope.dart';
import 'package:myhealthtrackr/services/food_allergy_check.dart';
import 'package:myhealthtrackr/services/food_service.dart';
import 'package:myhealthtrackr/themes/app_colours.dart';
import 'package:myhealthtrackr/themes/app_icons.dart';
import 'package:myhealthtrackr/themes/app_text_styles.dart';
import 'package:myhealthtrackr/widgets/app_surface.dart';

Color _warningColour(FoodAllergyCheck check) =>
    check.isStrongWarning ? AppColours.danger : AppColours.warning;

/// One line for a food in a list, such as "Contains milk". Shows nothing
/// unless the food has a warning for one of the user's allergies.
class AllergyBadge extends StatelessWidget {
  const AllergyBadge({super.key, required this.check});

  final FoodAllergyCheck? check;

  @override
  Widget build(BuildContext context) {
    final check = this.check;
    if (check == null || !check.isWarning) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 1),
            child: Icon(
              AppIcons.warningAmberRounded,
              size: 16,
              color: _warningColour(check),
            ),
          ),
          const SizedBox(width: 5),
          Expanded(
            child: Text(
              check.warnings.join('. '),
              style: AppTextStyles.label.copyWith(
                color: AppColours.onDark,
                fontSize: 13,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// What is known about the user's allergies for the food they are about to
/// add. Search results lack the declared allergens and traces, so for those it
/// looks the barcode up for a fuller answer.
///
/// Shows nothing when the user has no allergies in their profile.
class AllergyNotice extends StatefulWidget {
  const AllergyNotice({
    super.key,
    required this.product,
    this.padding = EdgeInsets.zero,
    this.lookUp,
  });

  final FoodProduct product;
  final EdgeInsets padding;

  /// Gets the fuller check. Null looks up the product's barcode.
  final Future<FoodAllergyCheck?> Function()? lookUp;

  @override
  State<AllergyNotice> createState() => _AllergyNoticeState();
}

class _AllergyNoticeState extends State<AllergyNotice> {
  FoodAllergyCheck? _check;
  bool _isLookingUp = false;

  @override
  void initState() {
    super.initState();
    _check = widget.product.allergyCheck;
    final check = _check;
    if (check != null &&
        !check.isComplete &&
        widget.product.source == 'open_food_facts') {
      _isLookingUp = true;
      WidgetsBinding.instance.addPostFrameCallback((_) => _lookUp());
    }
  }

  Future<void> _lookUp() async {
    if (!mounted) return;
    FoodAllergyCheck? fuller;
    try {
      fuller = await (widget.lookUp ?? _lookUpBarcode)();
    } catch (_) {
      // Offline or the food database is busy: keep what the search said.
    }
    if (!mounted) return;
    setState(() {
      _isLookingUp = false;
      _check = fuller ?? _check;
    });
  }

  Future<FoodAllergyCheck?> _lookUpBarcode() async {
    final product = await AuthScope.of(context).withAuthenticatedSession(
      (session) => const FoodService().lookupFoodByBarcode(
        widget.product.barcode,
        session: session,
      ),
    );
    return product.allergyCheck;
  }

  @override
  Widget build(BuildContext context) {
    final check = _check;
    if (check == null) return const SizedBox.shrink();
    return Padding(
      padding: widget.padding,
      child: Semantics(
        container: true,
        liveRegion: true,
        child: check.isWarning ? _buildWarning(check) : _buildNote(check),
      ),
    );
  }

  Widget _buildWarning(FoodAllergyCheck check) {
    final colour = _warningColour(check);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(
        color: colour.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(AppRadii.inner),
        border: Border.all(color: colour.withValues(alpha: 0.7)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(AppIcons.warningAmberRounded, size: 22, color: colour),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final warning in check.warnings)
                  Text(
                    warning,
                    style: AppTextStyles.body.copyWith(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                const SizedBox(height: 2),
                _buildSmallText(_details(check)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildNote(FoodAllergyCheck check) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 1),
          child: Icon(
            Icons.info_outline_rounded,
            size: 17,
            color: AppColours.textSubtle,
          ),
        ),
        const SizedBox(width: 7),
        Expanded(child: _buildSmallText(_details(check))),
      ],
    );
  }

  String _details(FoodAllergyCheck check) {
    if (_isLookingUp) return 'Checking the ingredients…';
    return [
      if (check.likely.isNotEmpty) 'Based on its name.',
      // What a search result leaves out can't be called "not listed".
      if (check.isComplete)
        ?check.note
      else
        "Couldn't get the full allergen details.",
      'Always check the label.',
    ].join(' ');
  }

  Widget _buildSmallText(String text) => Text(
    text,
    style: AppTextStyles.bodyMuted.copyWith(
      color: AppColours.textMuted,
      fontSize: 13,
    ),
  );
}
