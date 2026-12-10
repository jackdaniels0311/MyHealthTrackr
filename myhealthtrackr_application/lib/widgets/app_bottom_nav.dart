import 'package:flutter/material.dart';
import 'package:myhealthtrackr/pages/barcode_scanner_page.dart';
import 'package:myhealthtrackr/pages/diary_page.dart';
import 'package:myhealthtrackr/pages/home_page.dart';
import 'package:myhealthtrackr/pages/plans_page.dart';
import 'package:myhealthtrackr/pages/profile_page.dart';
import 'package:myhealthtrackr/themes/app_colours.dart';
import 'package:myhealthtrackr/themes/app_icons.dart';
import 'package:myhealthtrackr/themes/app_text_styles.dart';
import 'package:myhealthtrackr/widgets/barcode_scanner_symbol_icon.dart';

enum AppTab { home, diary, plans, profile }

/// The tab bar shared by the four root screens.
///
/// It sits flush with the bottom of the screen. The current tab is orange.
/// Scan looks like the other tabs but opens the scanner on top of the
/// current screen.
class AppBottomNav extends StatelessWidget {
  const AppBottomNav({super.key, required this.current, this.onScan});

  final AppTab current;

  /// Runs when Scan is tapped. Defaults to opening the scanner.
  final VoidCallback? onScan;

  static String _routeFor(AppTab tab) => switch (tab) {
    AppTab.home => HomePage.routeName,
    AppTab.diary => DiaryPage.routeName,
    AppTab.plans => PlansPage.routeName,
    AppTab.profile => ProfilePage.routeName,
  };

  void _open(BuildContext context, AppTab tab) {
    if (tab == current) return;
    Navigator.of(
      context,
    ).pushNamedAndRemoveUntil(_routeFor(tab), (route) => false);
  }

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: const BoxDecoration(
        color: AppColours.background,
        border: Border(top: BorderSide(color: AppColours.panelBorder)),
      ),
      child: SafeArea(
        top: false,
        minimum: const EdgeInsets.only(bottom: 8),
        child: SizedBox(
          height: 64,
          child: Row(
            children: [
              _destination(
                context,
                AppTab.home,
                AppIcons.homeOutlined,
                AppIcons.homeRounded,
                'Home',
              ),
              _destination(
                context,
                AppTab.diary,
                AppIcons.menuBookOutlined,
                AppIcons.menuBookRounded,
                'Diary',
              ),
              _scanButton(context),
              _destination(
                context,
                AppTab.plans,
                AppIcons.calendarMonthOutlined,
                AppIcons.calendarMonthRounded,
                'Plans',
              ),
              _destination(
                context,
                AppTab.profile,
                AppIcons.personOutlineRounded,
                AppIcons.personRounded,
                'Profile',
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _destination(
    BuildContext context,
    AppTab tab,
    IconData icon,
    IconData activeIcon,
    String label,
  ) {
    final selected = tab == current;
    final colour = selected ? AppColours.primary : AppColours.textSubtle;

    return Expanded(
      child: Semantics(
        button: true,
        selected: selected,
        label: label,
        excludeSemantics: true,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => _open(context, tab),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(selected ? activeIcon : icon, size: 24, color: colour),
              const SizedBox(height: 3),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTextStyles.label.copyWith(
                  color: colour,
                  fontSize: 11,
                  letterSpacing: 0,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _scanButton(BuildContext context) {
    return Expanded(
      child: Semantics(
        button: true,
        label: 'Scan a barcode',
        excludeSemantics: true,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap:
              onScan ??
              () => Navigator.pushNamed(context, BarcodeScannerPage.routeName),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const BarcodeScannerSymbolIcon(
                size: 24,
                color: AppColours.textSubtle,
              ),
              const SizedBox(height: 3),
              Text(
                'Scan',
                maxLines: 1,
                style: AppTextStyles.label.copyWith(
                  color: AppColours.textSubtle,
                  fontSize: 11,
                  letterSpacing: 0,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
