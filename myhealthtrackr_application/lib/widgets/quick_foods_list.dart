import 'package:flutter/material.dart';
import 'package:myhealthtrackr/services/api_client.dart';
import 'package:myhealthtrackr/services/auth_scope.dart';
import 'package:myhealthtrackr/services/food_service.dart';
import 'package:myhealthtrackr/services/meal_logging_service.dart';
import 'package:myhealthtrackr/services/offline/pending_sync_queue.dart';
import 'package:myhealthtrackr/themes/app_colours.dart';
import 'package:myhealthtrackr/themes/app_text_styles.dart';

/// A short list of the user's favourite and recent foods for one meal, each
/// with a + button that logs it straight away with its last portion.
///
/// Shows nothing until the list has loaded, and nothing at all when the user
/// has no food history yet, so it can sit at the top of any sheet.
class QuickFoodsList extends StatefulWidget {
  const QuickFoodsList({
    super.key,
    required this.mealType,
    required this.onLogged,
    this.logDate,
    this.maxItems = 4,
  });

  final String mealType;
  final DateTime? logDate;
  final int maxItems;

  /// Called after each food is logged (or saved offline to sync later).
  final void Function(FoodProduct product, LogOutcome outcome) onLogged;

  @override
  State<QuickFoodsList> createState() => _QuickFoodsListState();
}

class _QuickFoodsListState extends State<QuickFoodsList> {
  final FoodService _foodService = const FoodService();
  final MealLoggingService _mealLoggingService = const MealLoggingService();

  List<FoodProduct> _foods = const <FoodProduct>[];
  final Set<String> _logging = <String>{};
  final Map<String, int> _added = <String, int>{};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    if (!mounted) return;
    try {
      final foods = await AuthScope.of(context).withAuthenticatedSession((
        session,
      ) {
        return _foodService.searchFoods(
          '',
          session: session,
          mealType: widget.mealType,
        );
      });
      if (!mounted) return;
      setState(() {
        _foods = foods
            .where((food) => food.isQuickAdd)
            .take(widget.maxItems)
            .toList(growable: false);
      });
    } catch (_) {
      // Offline with nothing saved, or the server is busy: the sheet's other
      // options still work, so just leave the list out.
    }
  }

  Future<void> _log(FoodProduct food) async {
    final key = food.sourceId;
    setState(() => _logging.add(key));
    try {
      final outcome = await AuthScope.of(context).withAuthenticatedSession((
        session,
      ) {
        return _mealLoggingService.logRecentFood(
          session: session,
          product: food,
          mealType: widget.mealType,
          logDate: widget.logDate,
        );
      });
      if (!mounted) return;
      setState(() {
        _logging.remove(key);
        _added[key] = (_added[key] ?? 0) + 1;
      });
      widget.onLogged(food, outcome);
    } on ApiFailure catch (error) {
      if (!mounted) return;
      setState(() => _logging.remove(key));
      _showError(error.message);
    } catch (_) {
      if (!mounted) return;
      setState(() => _logging.remove(key));
      _showError('Unable to log that food right now.');
    }
  }

  void _showError(String message) {
    ScaffoldMessenger.maybeOf(
      context,
    )?.showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    if (_foods.isEmpty) return const SizedBox.shrink();
    final hasFavourites = _foods.any((food) => food.isFavourite);

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 4),
          child: Text(
            hasFavourites ? 'Favourites and recent' : 'Recent',
            style: AppTextStyles.label.copyWith(
              color: AppColours.textSubtle,
              fontSize: 13,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        for (final food in _foods) _buildRow(food),
        const Padding(
          padding: EdgeInsets.fromLTRB(20, 6, 20, 2),
          child: Divider(height: 1, color: AppColours.dividerLight),
        ),
      ],
    );
  }

  Widget _buildRow(FoodProduct food) {
    final key = food.sourceId;
    final isLogging = _logging.contains(key);
    final timesAdded = _added[key] ?? 0;

    return Padding(
        padding: const EdgeInsets.fromLTRB(20, 6, 14, 6),
        child: Row(
          children: [
            SizedBox(
              width: 24,
              child: food.isFavourite
                  ? const Icon(
                      Icons.star_rounded,
                      size: 20,
                      color: AppColours.warning,
                    )
                  : const Icon(
                      Icons.history_rounded,
                      size: 20,
                      color: AppColours.textSubtle,
                    ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    food.displayName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTextStyles.body.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  Text(
                    timesAdded == 0
                        ? food.lastPortionLabel
                        : timesAdded == 1
                        ? 'Added'
                        : 'Added ×$timesAdded',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTextStyles.bodyMuted.copyWith(
                      color: timesAdded == 0
                          ? AppColours.textSubtle
                          : AppColours.success,
                      fontSize: 13,
                      fontWeight: timesAdded == 0
                          ? FontWeight.w400
                          : FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            SizedBox(
              width: 40,
              height: 40,
              child: IconButton.filled(
                tooltip: 'Add ${food.displayName}',
                padding: EdgeInsets.zero,
                onPressed: isLogging ? null : () => _log(food),
                style: IconButton.styleFrom(
                  backgroundColor: AppColours.primary,
                  foregroundColor: AppColours.onDark,
                  disabledBackgroundColor: AppColours.primary.withValues(
                    alpha: 0.45,
                  ),
                ),
                icon: isLogging
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2.2,
                          color: AppColours.onDark,
                        ),
                      )
                    : Icon(
                        timesAdded > 0
                            ? Icons.check_rounded
                            : Icons.add_rounded,
                        size: 24,
                      ),
              ),
            ),
          ],
        ),
    );
  }
}
