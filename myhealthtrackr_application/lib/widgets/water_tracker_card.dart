import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:myhealthtrackr/services/api_client.dart';
import 'package:myhealthtrackr/services/auth_scope.dart';
import 'package:myhealthtrackr/services/auth_service.dart';
import 'package:myhealthtrackr/services/water_service.dart';
import 'package:myhealthtrackr/themes/app_colours.dart';
import 'package:myhealthtrackr/themes/app_icons.dart';
import 'package:myhealthtrackr/themes/app_text_styles.dart';
import 'package:myhealthtrackr/widgets/app_surface.dart';
import 'package:myhealthtrackr/widgets/app_snack.dart';
import 'package:myhealthtrackr/widgets/pending_sync_indicator.dart';

const _accent = AppColours.accentHydration;

/// Water progress for one day, with one-tap logging.
///
/// The card talks to the API itself and hands the updated day back through
/// [onChanged], so the page can redraw without reloading everything.
class WaterTrackerCard extends StatefulWidget {
  const WaterTrackerCard({
    super.key,
    required this.data,
    required this.onChanged,
    this.showEntries = true,
    this.compact = false,
    this.waterService = const WaterService(),
  });

  final WaterDayData data;
  final ValueChanged<WaterDayData> onChanged;

  /// Lists each drink so it can be edited or removed.
  final bool showEntries;

  /// One slim row: amount, a segmented bar and a + that opens the
  /// quick-add amounts in a sheet. Used on the home dashboard.
  final bool compact;
  final WaterService waterService;

  @override
  State<WaterTrackerCard> createState() => _WaterTrackerCardState();
}

class _WaterTrackerCardState extends State<WaterTrackerCard> {
  bool _isSaving = false;

  WaterDayData get _data => widget.data;

  @override
  Widget build(BuildContext context) {
    if (widget.compact) return _buildCompact();

    final target = _data.targetMl;
    final total = _data.totalMl;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColours.secondary,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppColours.panelBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const AppIconTile(
                icon: AppIcons.waterDropRounded,
                colour: _accent,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Water',
                      style: AppTextStyles.title.copyWith(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      target == null
                          ? '${WaterService.formatAmount(total)} logged'
                          : '${WaterService.formatAmount(total)} of '
                                '${WaterService.formatAmount(target)}',
                      style: AppTextStyles.bodyMuted.copyWith(
                        color: AppColours.textSubtle,
                        fontSize: 14,
                      ),
                    ),
                  ],
                ),
              ),
              if (_isSaving)
                const SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(
                    strokeWidth: 2.4,
                    color: _accent,
                  ),
                )
              else if (_data.progress != null)
                _buildProgressPill(),
            ],
          ),
          if (_data.progress != null) ...[
            const SizedBox(height: 14),
            ClipRRect(
              borderRadius: BorderRadius.circular(999),
              child: LinearProgressIndicator(
                value: _data.progress,
                minHeight: 6,
                backgroundColor: AppColours.surfaceTrack,
                valueColor: const AlwaysStoppedAnimation<Color>(_accent),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              _data.targetReached
                  ? 'Hydration target reached.'
                  : '${WaterService.formatAmount(_data.remainingMl!)} to go',
              style: AppTextStyles.bodyMuted.copyWith(
                color: _data.targetReached
                    ? AppColours.success
                    : AppColours.textSubtle,
                fontSize: 14,
              ),
            ),
          ],
          const SizedBox(height: 12),
          Row(
            children: [
              for (final amount in WaterService.quickAddAmountsMl) ...[
                Expanded(
                  child: _buildQuickAddButton(
                    label: '+$amount',
                    semanticLabel: 'Add $amount millilitres of water',
                    onPressed: () => _add(amount),
                  ),
                ),
                const SizedBox(width: 8),
              ],
              Expanded(
                child: _buildQuickAddButton(
                  label: 'Other',
                  semanticLabel: 'Add a custom amount of water',
                  onPressed: _addCustom,
                ),
              ),
            ],
          ),
          if (widget.showEntries && _data.entries.isNotEmpty) ...[
            const SizedBox(height: 14),
            for (final entry in _data.entries.reversed) _buildEntryRow(entry),
          ],
        ],
      ),
    );
  }

  static const _segmentCount = 12;

  Widget _buildCompact() {
    final target = _data.targetMl;
    final total = _data.totalMl;
    final progress = (_data.progress ?? 0).clamp(0.0, 1.0);
    final filledSegments = (progress * _segmentCount).round();

    return Semantics(
      container: true,
      label: target == null
          ? 'Water, ${WaterService.formatAmount(total)} logged'
          : 'Water, ${WaterService.formatAmount(total)} of '
                '${WaterService.formatAmount(target)}',
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
        decoration: AppCard.decoration,
        child: Row(
          children: [
            const AppIconTile(icon: AppIcons.waterDropRounded, colour: _accent),
            const SizedBox(width: 12),
            ExcludeSemantics(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 96),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        WaterService.formatAmount(total),
                        style: AppTextStyles.title.copyWith(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        target == null
                            ? 'water today'
                            : 'of ${WaterService.formatAmount(target)} water',
                        style: AppTextStyles.bodyMuted.copyWith(
                          color: AppColours.textSubtle,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: ExcludeSemantics(
                child: Row(
                  children: [
                    for (var i = 0; i < _segmentCount; i++) ...[
                      Expanded(
                        child: Container(
                          height: 18,
                          decoration: BoxDecoration(
                            color: i < filledSegments
                                ? _accent
                                : AppColours.surfaceTrack,
                            borderRadius: BorderRadius.circular(4),
                          ),
                        ),
                      ),
                      if (i != _segmentCount - 1) const SizedBox(width: 3),
                    ],
                  ],
                ),
              ),
            ),
            const SizedBox(width: 12),
            if (_isSaving)
              const SizedBox(
                width: 34,
                height: 34,
                child: Padding(
                  padding: EdgeInsets.all(8),
                  child: CircularProgressIndicator(
                    strokeWidth: 2.2,
                    color: _accent,
                  ),
                ),
              )
            else
              AppRoundIconButton(
                icon: Icons.add_rounded,
                tooltip: 'Add water',
                onPressed: _showQuickAddSheet,
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _showQuickAddSheet() async {
    final amount = await showModalBottomSheet<int>(
      context: context,
      backgroundColor: AppColours.secondary,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Add water',
                style: AppTextStyles.title.copyWith(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  for (final amount in WaterService.quickAddAmountsMl) ...[
                    Expanded(
                      child: _buildQuickAddButton(
                        label: '+$amount',
                        semanticLabel: 'Add $amount millilitres of water',
                        onPressed: () => Navigator.of(sheetContext).pop(amount),
                      ),
                    ),
                    const SizedBox(width: 8),
                  ],
                  Expanded(
                    child: _buildQuickAddButton(
                      label: 'Other',
                      semanticLabel: 'Add a custom amount of water',
                      onPressed: () => Navigator.of(sheetContext).pop(-1),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    if (amount == null || !mounted) return;
    if (amount == -1) {
      await _addCustom();
    } else {
      await _add(amount);
    }
  }

  Widget _buildProgressPill() {
    final percent = (_data.totalMl / _data.targetMl! * 100).round();
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: _data.targetReached
            ? AppColours.success.withValues(alpha: 0.18)
            : AppColours.background.withValues(alpha: 0.45),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        '$percent%',
        style: AppTextStyles.label.copyWith(
          color: _data.targetReached ? AppColours.success : AppColours.onDark,
          fontSize: 12,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }

  Widget _buildQuickAddButton({
    required String label,
    required String semanticLabel,
    required VoidCallback onPressed,
    bool filled = false,
  }) {
    final style = filled
        ? ElevatedButton.styleFrom(
            backgroundColor: _accent,
            foregroundColor: AppColours.onDark,
            elevation: 0,
            padding: EdgeInsets.zero,
            minimumSize: const Size(0, 40),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppRadii.inner),
            ),
          )
        : OutlinedButton.styleFrom(
            foregroundColor: AppColours.onDark,
            backgroundColor: AppColours.surfaceRaised,
            padding: EdgeInsets.zero,
            minimumSize: const Size(0, 40),
            side: BorderSide.none,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppRadii.inner),
            ),
          );
    final text = FittedBox(
      fit: BoxFit.scaleDown,
      child: Text(
        label,
        maxLines: 1,
        style: AppTextStyles.button.copyWith(
          fontSize: 14,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
    return Semantics(
      label: semanticLabel,
      button: true,
      excludeSemantics: true,
      child: SizedBox(
        height: 40,
        child: filled
            ? ElevatedButton(
                onPressed: _isSaving ? null : onPressed,
                style: style,
                child: text,
              )
            : OutlinedButton(
                onPressed: _isSaving ? null : onPressed,
                style: style,
                child: text,
              ),
      ),
    );
  }

  Widget _buildEntryRow(WaterEntryData entry) {
    final time = MaterialLocalizations.of(context).formatTimeOfDay(
      TimeOfDay.fromDateTime(entry.loggedAt),
      alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context),
    );
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Material(
        color: AppColours.background.withValues(alpha: 0.40),
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: _isSaving ? null : () => _edit(entry),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Row(
              children: [
                Text(
                  WaterService.formatAmount(entry.amountMl),
                  style: AppTextStyles.body.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    time,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTextStyles.bodyMuted.copyWith(
                      color: AppColours.textSubtle,
                      fontSize: 14,
                    ),
                  ),
                ),
                Icon(
                  entry.isPending
                      ? Icons.cloud_upload_outlined
                      : AppIcons.editOutlined,
                  size: 18,
                  color: entry.isPending
                      ? AppColours.accentHydration
                      : AppColours.textSubtle,
                  semanticLabel: entry.isPending ? 'Waiting to sync' : null,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _add(int amountMl) async {
    final created = await _run(
      (session) => widget.waterService.addEntry(
        session: session,
        amountMl: amountMl,
        date: _data.date,
      ),
      failureMessage: 'Unable to log water right now. Please try again.',
    );
    if (created == null || !mounted) return;
    _publish([..._data.entries, created]);
    if (created.isPending) {
      AppSnack.warning(
        context,
        offlineSavedMessage(WaterService.formatAmount(amountMl)),
        title: 'Saved offline',
      );
      return;
    }
    AppSnack.success(
      context,
      'Logged ${WaterService.formatAmount(amountMl)} of water.',
    );
  }

  Future<void> _addCustom() async {
    final result = await showWaterAmountDialog(context, title: 'Log water');
    if (result is! WaterAmountChanged) return;
    await _add(result.amountMl);
  }

  Future<void> _edit(WaterEntryData entry) async {
    if (entry.isPending) {
      AppSnack.show(
        context,
        'This drink is waiting to sync. You can edit it once it has synced.',
      );
      return;
    }
    final result = await showWaterAmountDialog(
      context,
      title: 'Edit water',
      initialAmountMl: entry.amountMl,
      allowDelete: true,
    );
    if (result == null || !mounted) return;

    switch (result) {
      case WaterAmountChanged(:final amountMl):
        if (amountMl == entry.amountMl) return;
        final updated = await _run(
          (session) => widget.waterService.updateEntry(
            session: session,
            waterEntryId: entry.id,
            amountMl: amountMl,
          ),
          failureMessage: 'Unable to update water right now. Please try again.',
        );
        if (updated == null || !mounted) return;
        _publish([
          for (final existing in _data.entries)
            existing.id == entry.id ? updated : existing,
        ]);
        AppSnack.success(context, 'Water entry updated.');
      case WaterAmountDeleted():
        final deleted = await _run(
          (session) async {
            await widget.waterService.deleteEntry(
              session: session,
              waterEntryId: entry.id,
            );
            return true;
          },
          failureMessage: 'Unable to remove water right now. Please try again.',
        );
        if (deleted == null || !mounted) return;
        _publish([
          for (final existing in _data.entries)
            if (existing.id != entry.id) existing,
        ]);
        AppSnack.success(context, 'Water entry removed.');
    }
  }

  void _publish(List<WaterEntryData> entries) {
    widget.onChanged(
      WaterDayData(
        date: _data.date,
        entries: entries,
        targetMl: _data.targetMl,
      ),
    );
  }

  Future<T?> _run<T>(
    Future<T> Function(AuthSession session) action, {
    required String failureMessage,
  }) async {
    setState(() => _isSaving = true);
    try {
      return await AuthScope.of(context).withAuthenticatedSession(action);
    } on ApiFailure catch (error) {
      if (mounted) AppSnack.error(context, error.message);
    } catch (_) {
      if (mounted) AppSnack.error(context, failureMessage);
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
    return null;
  }
}

sealed class WaterAmountResult {
  const WaterAmountResult();
}

class WaterAmountChanged extends WaterAmountResult {
  const WaterAmountChanged(this.amountMl);
  final int amountMl;
}

class WaterAmountDeleted extends WaterAmountResult {
  const WaterAmountDeleted();
}

/// Asks for an amount in millilitres, optionally offering to delete.
Future<WaterAmountResult?> showWaterAmountDialog(
  BuildContext context, {
  required String title,
  int? initialAmountMl,
  bool allowDelete = false,
}) {
  return showDialog<WaterAmountResult>(
    context: context,
    builder: (dialogContext) => _WaterAmountDialog(
      title: title,
      initialAmountMl: initialAmountMl,
      allowDelete: allowDelete,
    ),
  );
}

class _WaterAmountDialog extends StatefulWidget {
  const _WaterAmountDialog({
    required this.title,
    required this.initialAmountMl,
    required this.allowDelete,
  });

  final String title;
  final int? initialAmountMl;
  final bool allowDelete;

  @override
  State<_WaterAmountDialog> createState() => _WaterAmountDialogState();
}

class _WaterAmountDialogState extends State<_WaterAmountDialog> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.initialAmountMl?.toString() ?? '',
  );
  String? _errorText;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final value = int.tryParse(_controller.text.trim());
    if (value == null || value <= 0) {
      setState(() => _errorText = 'Enter an amount greater than zero.');
      return;
    }
    if (value > WaterService.maxAmountMl) {
      setState(() => _errorText = 'Log at most 5000 ml at a time.');
      return;
    }
    Navigator.of(context).pop(WaterAmountChanged(value));
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: AppColours.secondary,
      title: Text(
        widget.title,
        style: AppTextStyles.title.copyWith(
          color: AppColours.onDark,
          fontSize: 22,
        ),
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextField(
            controller: _controller,
            autofocus: true,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _submit(),
            style: const TextStyle(
              fontFamily: AppTextStyles.fontFamily,
              color: AppColours.onDark,
              fontSize: 18,
              fontWeight: FontWeight.w600,
            ),
            decoration: InputDecoration(
              labelText: 'Millilitres',
              labelStyle: AppTextStyles.bodyMuted.copyWith(
                color: AppColours.textSubtle,
              ),
              hintText: 'e.g. 250',
              hintStyle: AppTextStyles.bodyMuted.copyWith(
                color: AppColours.textSubtle,
              ),
              errorText: _errorText,
              suffixText: 'ml',
              suffixStyle: AppTextStyles.body.copyWith(
                color: AppColours.textMuted,
                fontWeight: FontWeight.w700,
              ),
              filled: true,
              fillColor: AppColours.background.withValues(alpha: 0.65),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(16),
                borderSide: const BorderSide(color: AppColours.borderLight),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(16),
                borderSide: const BorderSide(color: AppColours.primary),
              ),
            ),
          ),
        ],
      ),
      contentPadding: const EdgeInsets.fromLTRB(24, 20, 24, 0),
      actions: [
        if (widget.allowDelete)
          TextButton(
            onPressed: () =>
                Navigator.of(context).pop(const WaterAmountDeleted()),
            style: TextButton.styleFrom(foregroundColor: AppColours.danger),
            child: const Text('Delete'),
          ),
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
            foregroundColor: AppColours.onDark,
          ),
          child: Text(widget.allowDelete ? 'Save' : 'Add'),
        ),
      ],
    );
  }
}
