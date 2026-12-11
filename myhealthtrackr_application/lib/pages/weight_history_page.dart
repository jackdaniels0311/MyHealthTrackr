import 'package:flutter/material.dart';
import 'package:myhealthtrackr/pages/log_weight_page.dart';
import 'package:myhealthtrackr/services/api_client.dart';
import 'package:myhealthtrackr/services/auth_scope.dart';
import 'package:myhealthtrackr/services/home_widget_sync.dart';
import 'package:myhealthtrackr/services/weight_history_service.dart';
import 'package:myhealthtrackr/themes/app_colours.dart';
import 'package:myhealthtrackr/widgets/app_snack.dart';
import 'package:myhealthtrackr/widgets/notification_bell.dart';
import 'package:myhealthtrackr/widgets/pending_sync_indicator.dart';
import 'package:myhealthtrackr/widgets/weight_progress_card.dart';

/// The full weight chart and history, opened from the Progress card on
/// Profile. Weights can be logged and edited here.
class WeightHistoryPage extends StatefulWidget {
  const WeightHistoryPage({super.key, this.initialEntries = const []});

  /// Shown straight away while the latest entries load.
  final List<WeightEntryData> initialEntries;

  @override
  State<WeightHistoryPage> createState() => _WeightHistoryPageState();
}

class _WeightHistoryPageState extends State<WeightHistoryPage>
    with ReloadAfterOfflineSync<WeightHistoryPage> {
  final WeightHistoryService _service = const WeightHistoryService();

  late List<WeightEntryData> _entries = widget.initialEntries;
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    _load();
  }

  @override
  void onOfflineLogsSynced() => _load();

  Future<void> _load() async {
    try {
      final entries = await AuthScope.of(context).withAuthenticatedSession(
        (session) => _service.fetchWeightEntries(session: session),
      );
      if (!mounted) return;
      setState(() => _entries = entries);
      // With no weigh-ins Home falls back to the profile weight, so leave
      // the widget to Home rather than blanking it here.
      if (entries.isNotEmpty) HomeWidgetSync.instance.updateWeight(entries);
    } on ApiFailure catch (error) {
      if (!mounted) return;
      AppSnack.error(context, error.message);
    } catch (_) {
      // Keep what's on screen; pull to refresh tries again.
    }
  }

  Future<void> _logWeight() async {
    final initialWeightKg = _entries.isNotEmpty ? _entries.last.weightKg : null;
    final result = await Navigator.push<LogWeightResult>(
      context,
      MaterialPageRoute<LogWeightResult>(
        builder: (_) => LogWeightPage(initialWeightKg: initialWeightKg),
      ),
    );
    await _afterChange(result);
  }

  Future<void> _editEntry(WeightEntryData entry) async {
    if (entry.isPending) {
      AppSnack.show(
        context,
        'This weight is waiting to sync. You can edit it once it has synced.',
      );
      return;
    }
    final result = await Navigator.push<LogWeightResult>(
      context,
      MaterialPageRoute<LogWeightResult>(
        builder: (_) => LogWeightPage(entry: entry),
      ),
    );
    await _afterChange(result);
  }

  Future<void> _afterChange(LogWeightResult? result) async {
    if (!mounted || result == null) return;
    await _load();
    if (!mounted) return;
    AppSnack.success(context, weightResultMessage(result));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColours.background,
      body: SafeArea(
        child: RefreshIndicator(
          color: AppColours.primary,
          onRefresh: _load,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(
              parent: BouncingScrollPhysics(),
            ),
            padding: EdgeInsets.fromLTRB(
              20,
              16,
              20,
              32 + MediaQuery.paddingOf(context).bottom,
            ),
            children: [
              SubPageHeader(
                title: 'Weight',
                onBack: () => Navigator.of(context).pop(),
              ),
              const SizedBox(height: 20),
              WeightProgressCard(
                entries: _entries,
                onLogCurrentWeight: _logWeight,
                onSelectEntry: _editEntry,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The snack shown after logging, editing or deleting a weight.
String weightResultMessage(LogWeightResult result) {
  return switch (result) {
    LogWeightResult.created => 'Weight entry logged.',
    LogWeightResult.updated => 'Weight entry updated.',
    LogWeightResult.deleted => 'Weight entry deleted.',
    LogWeightResult.queued => offlineSavedMessage('your weight'),
  };
}
