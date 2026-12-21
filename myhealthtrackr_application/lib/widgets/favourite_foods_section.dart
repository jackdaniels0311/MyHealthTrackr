import 'package:flutter/material.dart';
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

/// The Plans page's list of every food the user has starred. Each one can be
/// added to a meal today in two taps, or unstarred.
class FavouriteFoodsSection extends StatefulWidget {
  const FavouriteFoodsSection({super.key, this.showHeader = true});

  /// Shows the "Favourite foods" title. Off when a tab already names it.
  final bool showHeader;

  @override
  State<FavouriteFoodsSection> createState() => FavouriteFoodsSectionState();
}

class FavouriteFoodsSectionState extends State<FavouriteFoodsSection> {
  final FoodService _foodService = const FoodService();
  final MealLoggingService _mealLoggingService = const MealLoggingService();

  List<FoodProduct> _favourites = const <FoodProduct>[];
  bool _isLoading = true;
  String? _errorMessage;
  final Set<String> _busy = <String>{};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => reload());
  }

  /// Loads the list again, such as on pull to refresh.
  Future<void> reload() async {
    if (!mounted) return;
    setState(() {
      _isLoading = _favourites.isEmpty;
      _errorMessage = null;
    });
    try {
      final favourites = await AuthScope.of(context).withAuthenticatedSession(
        (session) => _foodService.fetchFavourites(session: session),
      );
      if (!mounted) return;
      setState(() {
        _favourites = favourites;
        _isLoading = false;
      });
    } on ApiFailure catch (error) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _errorMessage = error.isNetworkError
            ? "You're offline. Your favourites will show once you're back online."
            : error.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _errorMessage = 'Unable to load your favourite foods right now.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (widget.showHeader) const AppSectionHeader(title: 'Favourite foods'),
        if (_isLoading)
          Padding(
            padding: EdgeInsets.symmetric(vertical: 24),
            child: Center(
              child: CircularProgressIndicator(color: AppColours.primary),
            ),
          )
        else if (_errorMessage != null)
          _buildInfoCard('Favourites unavailable', _errorMessage!)
        else if (_favourites.isEmpty)
          _buildInfoCard(
            'No favourite foods yet',
            'Tap the star on a food when you search, and it will be kept here and at the top of your food list, ready to log in one tap.',
          )
        else
          for (var index = 0; index < _favourites.length; index++) ...[
            if (index > 0) const SizedBox(height: 12),
            _buildFoodCard(_favourites[index]),
          ],
      ],
    );
  }

  Widget _buildInfoCard(String title, String message) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(20, 22, 20, 22),
      decoration: AppCard.decoration,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: AppTextStyles.title.copyWith(
              fontSize: 17,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            message,
            style: AppTextStyles.bodyMuted.copyWith(
              color: AppColours.textMuted,
              fontSize: 15,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFoodCard(FoodProduct food) {
    final isBusy = _busy.contains(food.sourceId);
    final subtitle = food.subtitle;

    return Container(
      padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
      decoration: AppCard.decoration,
      child: Row(
        children: [
          AppIconTile(icon: Icons.star_rounded, colour: AppColours.warning),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  food.displayName,
                  style: AppTextStyles.title.copyWith(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                if (subtitle.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: AppTextStyles.bodyMuted.copyWith(
                      color: AppColours.textSubtle,
                      fontSize: 13,
                    ),
                  ),
                ],
                const SizedBox(height: 4),
                Text(
                  food.lastPortionLabel,
                  style: AppTextStyles.bodyMuted.copyWith(
                    color: AppColours.textMuted,
                    fontSize: 14,
                  ),
                ),
                AllergyBadge(check: food.allergyCheck),
              ],
            ),
          ),
          const SizedBox(width: 6),
          IconButton(
            tooltip: 'Remove from favourites',
            onPressed: isBusy ? null : () => _unstar(food),
            icon: Icon(Icons.star_rounded, color: AppColours.warning, size: 26),
          ),
          SizedBox(
            width: 44,
            height: 44,
            child: IconButton.filled(
              tooltip: 'Add ${food.displayName} to a meal',
              padding: EdgeInsets.zero,
              onPressed: isBusy ? null : () => _chooseMealAndLog(food),
              style: IconButton.styleFrom(
                backgroundColor: AppColours.primary,
                foregroundColor: AppColours.onPrimary,
                disabledBackgroundColor: AppColours.primary.withValues(
                  alpha: 0.45,
                ),
              ),
              icon: isBusy
                  ? SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2.2,
                        color: AppColours.onPrimary,
                      ),
                    )
                  : const Icon(Icons.add_rounded, size: 24),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _chooseMealAndLog(FoodProduct food) async {
    final mealType = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: AppColours.secondary,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetContext) {
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 4),
                child: Text(
                  'Add ${food.displayName} to today',
                  style: AppTextStyles.title.copyWith(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                child: Text(
                  food.lastPortionLabel,
                  style: AppTextStyles.bodyMuted.copyWith(
                    color: AppColours.textSubtle,
                    fontSize: 14,
                  ),
                ),
              ),
              for (final type in MealLoggingService.calorieMealTypes)
                ListTile(
                  leading: Icon(
                    MealVisuals.forType(type).icon,
                    color: MealVisuals.forType(type).accent,
                  ),
                  title: Text(type, style: AppTextStyles.body),
                  onTap: () => Navigator.pop(sheetContext, type),
                ),
              const SizedBox(height: 8),
            ],
          ),
        );
      },
    );
    if (!mounted || mealType == null) return;

    final key = food.sourceId;
    setState(() => _busy.add(key));
    try {
      final outcome = await AuthScope.of(context).withAuthenticatedSession((
        session,
      ) {
        return _mealLoggingService.logRecentFood(
          session: session,
          product: food,
          mealType: mealType,
          logDate: DateTime.now(),
        );
      });
      if (!mounted) return;
      setState(() => _busy.remove(key));
      if (outcome == LogOutcome.queued) {
        AppSnack.warning(
          context,
          offlineSavedMessage(food.displayName),
          title: 'Saved offline',
        );
      } else {
        AppSnack.success(context, '${food.displayName} added to $mealType.');
      }
    } on ApiFailure catch (error) {
      if (!mounted) return;
      setState(() => _busy.remove(key));
      AppSnack.error(context, error.message);
    } catch (_) {
      if (!mounted) return;
      setState(() => _busy.remove(key));
      AppSnack.error(context, 'Unable to log that food right now.');
    }
  }

  Future<void> _unstar(FoodProduct food) async {
    final key = food.sourceId;
    final previous = _favourites;
    setState(() {
      _busy.add(key);
      _favourites = [
        for (final item in _favourites)
          if (item.sourceId != key) item,
      ];
    });
    try {
      await AuthScope.of(context).withAuthenticatedSession((session) {
        return _foodService.setFavourite(
          session: session,
          product: food,
          isFavourite: false,
        );
      });
      if (!mounted) return;
      setState(() => _busy.remove(key));
      AppSnack.success(context, '${food.displayName} removed from favourites.');
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _busy.remove(key);
        _favourites = previous;
      });
      AppSnack.error(
        context,
        error is ApiFailure && !error.isNetworkError
            ? error.message
            : "Couldn't update favourites. Check your connection and try again.",
      );
    }
  }
}
