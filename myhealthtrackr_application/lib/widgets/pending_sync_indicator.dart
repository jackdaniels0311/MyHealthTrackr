import 'package:flutter/material.dart';
import 'package:myhealthtrackr/services/offline/offline_sync.dart';
import 'package:myhealthtrackr/themes/app_colours.dart';
import 'package:myhealthtrackr/themes/app_text_styles.dart';

/// A small status line for offline use: "Offline", "2 logs waiting to sync"
/// or "Syncing...". Takes no space when online with nothing waiting.
/// Tapping it while logs are waiting tries to sync them now.
class PendingSyncIndicator extends StatelessWidget {
  const PendingSyncIndicator({
    super.key,
    this.sync,
    this.padding = EdgeInsets.zero,
  });

  /// Defaults to the app's [OfflineSync.shared].
  final OfflineSync? sync;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final offlineSync = sync ?? OfflineSync.shared;
    if (offlineSync == null) return const SizedBox.shrink();

    return ListenableBuilder(
      listenable: offlineSync,
      builder: (context, _) {
        final status = _statusFor(offlineSync);
        if (status == null) return const SizedBox.shrink();
        return Padding(
          padding: padding,
          child: _buildPill(context, offlineSync, status),
        );
      },
    );
  }

  _IndicatorStatus? _statusFor(OfflineSync offlineSync) {
    final error = offlineSync.lastError;
    if (error != null) {
      return _IndicatorStatus(
        icon: Icons.error_outline_rounded,
        colour: AppColours.warning,
        label: error,
        onTap: offlineSync.clearError,
      );
    }

    final pending = offlineSync.pendingCount;
    final offline = offlineSync.connectivity.isOffline;
    if (pending > 0) {
      final logs = pending == 1 ? '1 log' : '$pending logs';
      if (offlineSync.isSyncing) {
        return _IndicatorStatus(
          icon: Icons.cloud_sync_rounded,
          colour: AppColours.accentHydration,
          label: 'Syncing $logs...',
          busy: true,
        );
      }
      return _IndicatorStatus(
        icon: Icons.cloud_upload_outlined,
        colour: AppColours.accentHydration,
        label: offline
            ? '$logs saved on this phone, waiting to sync'
            : '$logs waiting to sync',
        action: 'Sync now',
        onTap: offlineSync.syncNow,
      );
    }

    if (offline) {
      return const _IndicatorStatus(
        icon: Icons.cloud_off_rounded,
        colour: AppColours.textSubtle,
        label: "Offline. Showing what's saved on this phone",
      );
    }
    return null;
  }

  Widget _buildPill(
    BuildContext context,
    OfflineSync offlineSync,
    _IndicatorStatus status,
  ) {
    final content = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      child: Row(
        children: [
          SizedBox(
            width: 18,
            height: 18,
            child: status.busy
                ? CircularProgressIndicator(
                    strokeWidth: 2,
                    color: status.colour,
                  )
                : Icon(status.icon, size: 18, color: status.colour),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              status.label,
              style: AppTextStyles.bodyMuted.copyWith(
                color: AppColours.textHigh,
                fontSize: 14,
              ),
            ),
          ),
          if (status.action != null) ...[
            const SizedBox(width: 10),
            Text(
              status.action!,
              style: AppTextStyles.label.copyWith(
                color: status.colour,
                fontSize: 14,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ],
      ),
    );

    return Semantics(
      liveRegion: true,
      button: status.onTap != null,
      child: Material(
        color: AppColours.secondary,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: status.colour.withValues(alpha: 0.35)),
        ),
        clipBehavior: Clip.antiAlias,
        child: status.onTap == null
            ? content
            : InkWell(onTap: () => status.onTap!(), child: content),
      ),
    );
  }
}

class _IndicatorStatus {
  const _IndicatorStatus({
    required this.icon,
    required this.colour,
    required this.label,
    this.action,
    this.onTap,
    this.busy = false,
  });

  final IconData icon;
  final Color colour;
  final String label;
  final String? action;
  final Function()? onTap;
  final bool busy;
}

/// Reloads a screen after logs made offline have synced, so pending items
/// are replaced by the server's copies.
mixin ReloadAfterOfflineSync<T extends StatefulWidget> on State<T> {
  OfflineSync? _watchedSync;
  int _seenRevision = 0;

  /// Called after a sync sent at least one log.
  void onOfflineLogsSynced();

  @override
  void initState() {
    super.initState();
    final offlineSync = OfflineSync.shared;
    if (offlineSync == null) return;
    _watchedSync = offlineSync;
    _seenRevision = offlineSync.syncedRevision;
    offlineSync.addListener(_onSyncChanged);
  }

  @override
  void dispose() {
    _watchedSync?.removeListener(_onSyncChanged);
    super.dispose();
  }

  void _onSyncChanged() {
    final revision = _watchedSync?.syncedRevision ?? 0;
    if (revision == _seenRevision || !mounted) return;
    _seenRevision = revision;
    onOfflineLogsSynced();
  }
}

/// The message to show after a log was kept on the phone to sync later.
String offlineSavedMessage(String what) =>
    "You're offline, so $what was saved on this phone. It will sync when you're back online.";
