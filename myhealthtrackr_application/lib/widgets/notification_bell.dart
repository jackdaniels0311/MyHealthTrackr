import 'package:flutter/material.dart';
import 'package:myhealthtrackr/services/reminders/reminder_service.dart';
import 'package:myhealthtrackr/themes/app_colours.dart';
import 'package:myhealthtrackr/themes/app_icons.dart';
import 'package:myhealthtrackr/themes/app_text_styles.dart';

/// The round bell shown next to the profile picture on Home. A small orange
/// badge counts unread notifications.
class NotificationBellButton extends StatelessWidget {
  const NotificationBellButton({
    super.key,
    required this.onPressed,
    this.size = 44,
    this.service,
  });

  final VoidCallback onPressed;
  final double size;

  /// Defaults to [ReminderService.instance].
  final ReminderService? service;

  @override
  Widget build(BuildContext context) {
    final reminders = service ?? ReminderService.instance;
    return ListenableBuilder(
      listenable: reminders,
      builder: (context, _) {
        final unread = reminders.unreadCount;
        final label = unread == 0
            ? 'Notifications'
            : 'Notifications, $unread unread';
        return Semantics(
          button: true,
          label: label,
          excludeSemantics: true,
          child: GestureDetector(
            key: const ValueKey('home-notifications-bell'),
            behavior: HitTestBehavior.opaque,
            onTap: onPressed,
            child: SizedBox(
              width: size,
              height: size,
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  Container(
                    width: size,
                    height: size,
                    decoration: BoxDecoration(
                      color: AppColours.secondary,
                      shape: BoxShape.circle,
                      border: Border.all(color: AppColours.panelBorder),
                    ),
                    child: Icon(
                      unread > 0
                          ? AppIcons.notificationsRounded
                          : AppIcons.notificationsNoneRounded,
                      color: AppColours.textPrimary,
                      size: size * 0.5,
                    ),
                  ),
                  if (unread > 0)
                    Positioned(
                      top: -2,
                      right: -2,
                      child: Container(
                        constraints: const BoxConstraints(minWidth: 18),
                        height: 18,
                        padding: const EdgeInsets.symmetric(horizontal: 5),
                        alignment: Alignment.center,
                        // Orange only as the accent: an orange count on a
                        // dark badge with a thin orange edge.
                        decoration: BoxDecoration(
                          color: AppColours.background,
                          borderRadius: BorderRadius.circular(9),
                          border: Border.all(
                            color: AppColours.primary,
                            width: 1.5,
                          ),
                        ),
                        child: Text(
                          unread > 9 ? '9+' : '$unread',
                          style: AppTextStyles.label.copyWith(
                            fontSize: 10,
                            height: 1,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0,
                            color: AppColours.primary,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

/// The back button, title and optional actions at the top of a pushed page.
class SubPageHeader extends StatelessWidget {
  const SubPageHeader({
    super.key,
    required this.title,
    this.subtitle,
    this.onBack,
    this.actions = const [],
  });

  final String title;
  final String? subtitle;
  final VoidCallback? onBack;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        if (onBack != null) ...[
          SubPageIconButton(
            icon: AppIcons.arrowBackRounded,
            label: 'Back',
            onPressed: onBack!,
          ),
          const SizedBox(width: 14),
        ],
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: AppTextStyles.title.copyWith(
                  fontSize: 22,
                  fontWeight: FontWeight.w700,
                ),
              ),
              if (subtitle != null) ...[
                const SizedBox(height: 4),
                Text(
                  subtitle!,
                  style: AppTextStyles.bodyMuted.copyWith(
                    color: AppColours.textSubtle,
                    fontSize: 14,
                  ),
                ),
              ],
            ],
          ),
        ),
        for (final action in actions) ...[const SizedBox(width: 10), action],
      ],
    );
  }
}

/// A 40px round neutral icon button used in [SubPageHeader].
class SubPageIconButton extends StatelessWidget {
  const SubPageIconButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onPressed,
  });

  final IconData icon;
  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      child: Tooltip(
        message: label,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onPressed,
          child: Container(
            width: 40,
            height: 40,
            decoration: const BoxDecoration(
              color: AppColours.surfaceRaised,
              shape: BoxShape.circle,
            ),
            child: Icon(icon, color: AppColours.onDark, size: 22),
          ),
        ),
      ),
    );
  }
}
