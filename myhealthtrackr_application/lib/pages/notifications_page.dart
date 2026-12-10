import 'package:flutter/material.dart';
import 'package:myhealthtrackr/pages/barcode_scanner_page.dart';
import 'package:myhealthtrackr/pages/food_search_page.dart';
import 'package:myhealthtrackr/pages/home_page.dart';
import 'package:myhealthtrackr/pages/log_weight_page.dart';
import 'package:myhealthtrackr/pages/reminders_page.dart';
import 'package:myhealthtrackr/services/reminders/reminder_models.dart';
import 'package:myhealthtrackr/pages/weekly_summary_page.dart';
import 'package:myhealthtrackr/services/reminders/reminder_service.dart';
import 'package:myhealthtrackr/services/weekly_summary_service.dart';
import 'package:myhealthtrackr/themes/app_colours.dart';
import 'package:myhealthtrackr/themes/app_icons.dart';
import 'package:myhealthtrackr/themes/app_text_styles.dart';
import 'package:myhealthtrackr/widgets/app_snack.dart';
import 'package:myhealthtrackr/widgets/app_surface.dart';
import 'package:myhealthtrackr/widgets/notification_bell.dart';

/// Lists the user's recent reminders, newest first, with what is coming up
/// next. Opened from the bell on Home or by tapping a notification.
class NotificationsPage extends StatefulWidget {
  const NotificationsPage({super.key, this.service});

  static const routeName = '/notifications';

  /// Defaults to [ReminderService.instance].
  final ReminderService? service;

  @override
  State<NotificationsPage> createState() => _NotificationsPageState();
}

class _NotificationsPageState extends State<NotificationsPage>
    with WidgetsBindingObserver {
  ReminderService get _service => widget.service ?? ReminderService.instance;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _service.refresh();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Picks up reminders that fired while the app was in the background.
    if (state == AppLifecycleState.resumed) _service.refresh();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColours.background,
      body: SafeArea(
        child: ListenableBuilder(
          listenable: _service,
          builder: (context, _) => RefreshIndicator(
            color: AppColours.primary,
            backgroundColor: AppColours.secondary,
            onRefresh: _service.refresh,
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
                  title: 'Notifications',
                  onBack: Navigator.of(context).canPop()
                      ? () => Navigator.of(context).pop()
                      : _goHome,
                  actions: [
                    if (_service.unreadCount > 0)
                      SubPageIconButton(
                        key: const ValueKey('notifications-mark-all-read'),
                        icon: AppIcons.doneAllRounded,
                        label: 'Mark all as read',
                        onPressed: _service.markAllRead,
                      ),
                    SubPageIconButton(
                      key: const ValueKey('notifications-open-reminders'),
                      icon: AppIcons.settingsOutlined,
                      label: 'Reminder settings',
                      onPressed: _openReminders,
                    ),
                  ],
                ),
                const SizedBox(height: 20),
                ..._buildContent(),
              ],
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _buildContent() {
    final notifications = _service.notifications;
    final unread = notifications.where((item) => !item.read).toList();
    final earlier = notifications.where((item) => item.read).toList();
    final upcoming = _service.upcoming.take(3).toList();
    final blocked = _service.anyEnabled && _service.permissionGranted == false;

    return [
      if (blocked) ...[
        _PermissionBanner(onFix: _openReminders),
        const SizedBox(height: 16),
      ],
      if (notifications.isEmpty)
        _EmptyState(remindersOn: _service.anyEnabled, onSetUp: _openReminders),
      if (unread.isNotEmpty) ...[
        const AppSectionHeader(title: 'New'),
        _NotificationList(
          items: unread,
          onTap: _open,
          onDismissed: _service.remove,
        ),
        const SizedBox(height: 24),
      ],
      if (upcoming.isNotEmpty) ...[
        const AppSectionHeader(title: 'Coming up'),
        _UpcomingList(items: upcoming),
        const SizedBox(height: 24),
      ],
      if (earlier.isNotEmpty) ...[
        AppSectionHeader(
          title: 'Earlier',
          action: TextButton(
            onPressed: _confirmClear,
            style: TextButton.styleFrom(
              foregroundColor: AppColours.textSubtle,
              visualDensity: VisualDensity.compact,
            ),
            child: Text(
              'Clear',
              style: AppTextStyles.button.copyWith(
                fontSize: 14,
                color: AppColours.textSubtle,
              ),
            ),
          ),
        ),
        _NotificationList(
          items: earlier,
          onTap: _open,
          onDismissed: _service.remove,
        ),
      ],
    ];
  }

  void _goHome() {
    Navigator.of(
      context,
    ).pushNamedAndRemoveUntil(HomePage.routeName, (route) => false);
  }

  Future<void> _openReminders() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(builder: (_) => RemindersPage(service: widget.service)),
    );
  }

  Future<void> _confirmClear() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Clear notifications?'),
        content: const Text(
          'This removes earlier notifications from this list. Your reminders stay on.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Clear'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    final earlier = _service.notifications.where((item) => item.read);
    for (final item in earlier.toList()) {
      await _service.remove(item.id);
    }
  }

  /// Marks the notification read and takes the user to what it asked for.
  Future<void> _open(AppNotification item) async {
    await _service.markRead(item.id);
    if (!mounted) return;

    final mealType = item.kind.mealType;
    if (mealType != null) {
      await _logMeal(mealType);
      return;
    }
    switch (item.kind) {
      case ReminderKind.weighIn:
        final result = await Navigator.of(context).push<LogWeightResult>(
          MaterialPageRoute(builder: (_) => const LogWeightPage()),
        );
        if (!mounted || result == null) return;
        AppSnack.success(context, 'Weight entry logged.');
        await _service.updateTodayProgress({ReminderKind.weighIn});
      case ReminderKind.water || ReminderKind.water2 || ReminderKind.water3:
        _goHome();
      case ReminderKind.weeklySummary:
        await Navigator.of(context).push<void>(
          MaterialPageRoute(
            builder: (_) =>
                WeeklySummaryPage(weekStart: defaultSummaryWeek(item.at)),
          ),
        );
      default:
        break;
    }
  }

  Future<void> _logMeal(String mealType) async {
    final selection = await Navigator.of(context).push<FoodSearchSelection>(
      MaterialPageRoute<FoodSearchSelection>(
        builder: (context) => FoodSearchPage(
          initialMealType: mealType,
          showSavedMealsTab: true,
          openProductDetailsOnSelect: true,
          openSavedMealLogOnSelect: true,
          logDate: DateTime.now(),
        ),
      ),
    );
    if (!mounted) return;
    if (selection?.openBarcodeScanner == true) {
      await Navigator.of(context).push<String>(
        MaterialPageRoute<String>(
          builder: (context) => BarcodeScannerPage(
            initialMealType: mealType,
            logDate: DateTime.now(),
          ),
        ),
      );
      return;
    }
    final logged = selection?.loggedMealType;
    if (logged != null && logged.trim().isNotEmpty) {
      AppSnack.success(context, 'Item added to $logged.');
    }
  }
}

class _NotificationList extends StatelessWidget {
  const _NotificationList({
    required this.items,
    required this.onTap,
    required this.onDismissed,
  });

  final List<AppNotification> items;
  final ValueChanged<AppNotification> onTap;
  final ValueChanged<String> onDismissed;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(AppRadii.card),
      child: DecoratedBox(
        decoration: AppCard.decoration,
        child: Column(
          children: [
            for (final (index, item) in items.indexed) ...[
              if (index > 0)
                const Divider(
                  height: 1,
                  indent: 64,
                  color: AppColours.panelBorder,
                ),
              Dismissible(
                key: ValueKey('notification-${item.id}'),
                direction: DismissDirection.endToStart,
                onDismissed: (_) => onDismissed(item.id),
                background: Container(
                  alignment: Alignment.centerRight,
                  padding: const EdgeInsets.only(right: 20),
                  color: AppColours.danger.withValues(alpha: 0.18),
                  child: const Icon(
                    AppIcons.closeRounded,
                    color: AppColours.danger,
                  ),
                ),
                child: _NotificationRow(item: item, onTap: () => onTap(item)),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _NotificationRow extends StatelessWidget {
  const _NotificationRow({required this.item, required this.onTap});

  final AppNotification item;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 14, 16, 14),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AppIconTile(icon: item.kind.icon, colour: item.kind.colour),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            item.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTextStyles.body.copyWith(
                              fontWeight: item.read
                                  ? FontWeight.w600
                                  : FontWeight.w700,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          formatNotificationTime(item.at, DateTime.now()),
                          style: AppTextStyles.label.copyWith(
                            color: AppColours.textSubtle,
                            fontWeight: FontWeight.w500,
                            letterSpacing: 0,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      item.body,
                      style: AppTextStyles.bodyMuted.copyWith(
                        color: AppColours.textSubtle,
                        fontSize: 14,
                      ),
                    ),
                  ],
                ),
              ),
              if (!item.read) ...[
                const SizedBox(width: 10),
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Container(
                    key: ValueKey('unread-dot-${item.id}'),
                    width: 8,
                    height: 8,
                    decoration: const BoxDecoration(
                      color: AppColours.primary,
                      shape: BoxShape.circle,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _UpcomingList extends StatelessWidget {
  const _UpcomingList({required this.items});

  final List<ScheduledReminder> items;

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    return DecoratedBox(
      decoration: AppCard.decoration,
      child: Column(
        children: [
          for (final (index, item) in items.indexed) ...[
            if (index > 0)
              const Divider(
                height: 1,
                indent: 64,
                color: AppColours.panelBorder,
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 16, 12),
              child: Row(
                children: [
                  AppIconTile(icon: item.kind.icon, colour: item.kind.colour),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Text(
                      item.kind.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTextStyles.body.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    formatUpcomingTime(item.at, now),
                    style: AppTextStyles.body.copyWith(
                      color: AppColours.textSubtle,
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({required this.remindersOn, required this.onSetUp});

  final bool remindersOn;
  final VoidCallback onSetUp;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 24, bottom: 24),
      child: AppCard(
        padding: const EdgeInsets.fromLTRB(20, 28, 20, 22),
        child: Column(
          children: [
            const AppIconTile(
              icon: AppIcons.notificationsNoneRounded,
              colour: AppColours.textSubtle,
              size: 52,
            ),
            const SizedBox(height: 14),
            Text(
              remindersOn ? "You're all caught up" : 'No notifications yet',
              style: AppTextStyles.title.copyWith(
                fontSize: 18,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              remindersOn
                  ? 'Reminders will show up here after they go off.'
                  : 'Turn on reminders to get a nudge when it\'s time to log a meal, drink some water or weigh in.',
              textAlign: TextAlign.center,
              style: AppTextStyles.bodyMuted.copyWith(
                color: AppColours.textSubtle,
                fontSize: 14,
              ),
            ),
            if (!remindersOn) ...[
              const SizedBox(height: 18),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  key: const ValueKey('notifications-set-up-reminders'),
                  onPressed: onSetUp,
                  child: const Text('Set up reminders'),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _PermissionBanner extends StatelessWidget {
  const _PermissionBanner({required this.onFix});

  final VoidCallback onFix;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      onTap: onFix,
      padding: const EdgeInsets.fromLTRB(14, 14, 16, 14),
      child: Row(
        children: [
          const AppIconTile(
            icon: AppIcons.notificationsOffRounded,
            colour: AppColours.warning,
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Notifications are off',
                  style: AppTextStyles.body.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text(
                  'Reminders won\'t pop up until you allow notifications for MyHealthTrackr in Settings.',
                  style: AppTextStyles.bodyMuted.copyWith(
                    color: AppColours.textSubtle,
                    fontSize: 14,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// "Just now", "5 min ago", "3 h ago", "Yesterday", or a short date.
String formatNotificationTime(DateTime at, DateTime now) {
  final difference = now.difference(at);
  if (difference.inMinutes < 1) return 'Just now';
  if (difference.inMinutes < 60) return '${difference.inMinutes} min ago';
  final today = DateTime(now.year, now.month, now.day);
  final day = DateTime(at.year, at.month, at.day);
  if (day == today) return '${difference.inHours} h ago';
  if (today.difference(day).inDays == 1) return 'Yesterday';
  return '${_weekdays[at.weekday - 1]} ${at.day} ${_months[at.month - 1]}';
}

/// "Today, 13:00", "Tomorrow, 09:00" or "Mon, 08:00".
String formatUpcomingTime(DateTime at, DateTime now) {
  final time =
      '${at.hour.toString().padLeft(2, '0')}:${at.minute.toString().padLeft(2, '0')}';
  final today = DateTime(now.year, now.month, now.day);
  final day = DateTime(at.year, at.month, at.day);
  final days = day.difference(today).inDays;
  if (days == 0) return 'Today, $time';
  if (days == 1) return 'Tomorrow, $time';
  return '${_weekdays[at.weekday - 1]}, $time';
}

const _weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
const _months = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];
