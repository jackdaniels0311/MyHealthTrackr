import 'dart:async';

import 'package:flutter/material.dart';
import 'package:myhealthtrackr/pages/create_account_page.dart';
import 'package:myhealthtrackr/pages/sign_in_page.dart';
import 'package:myhealthtrackr/themes/app_colours.dart';
import 'package:myhealthtrackr/themes/app_icons.dart';
import 'package:myhealthtrackr/themes/app_text_styles.dart';
import 'package:myhealthtrackr/widgets/app_snack.dart';
import 'package:myhealthtrackr/widgets/onboarding_kit.dart';

/// The first screen when signed out: what the app does, in three short
/// slides over the food photo, then Get started or Sign in.
class StartPage extends StatefulWidget {
  const StartPage({super.key});

  static const routeName = '/start';

  /// How long each slide shows before moving on by itself.
  static const slideInterval = Duration(seconds: 5);

  @override
  State<StartPage> createState() => _StartPageState();
}

class _StartPageState extends State<StartPage> {
  final PageController _pages = PageController();
  Timer? _autoAdvance;
  int _page = 0;
  bool _hasShownRouteMessage = false;

  @override
  void initState() {
    super.initState();
    _autoAdvance = Timer.periodic(StartPage.slideInterval, (_) => _next());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();

    if (_hasShownRouteMessage) return;
    _hasShownRouteMessage = true;

    final arguments = ModalRoute.of(context)?.settings.arguments;
    if (arguments is! StartPageMessage) return;

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      AppSnack.show(context, arguments.message);
    });
  }

  @override
  void dispose() {
    _autoAdvance?.cancel();
    _pages.dispose();
    super.dispose();
  }

  void _next() {
    if (!mounted || !_pages.hasClients) return;
    final slides = _slides(context);
    final next = (_page + 1) % slides.length;
    _pages.animateToPage(
      next,
      duration: const Duration(milliseconds: 450),
      curve: Curves.easeInOutCubic,
    );
  }

  /// Stops the slides moving by themselves once the person swipes.
  void _stopAutoAdvance() {
    _autoAdvance?.cancel();
    _autoAdvance = null;
  }

  List<_Slide> _slides(BuildContext context) {
    final healthApp = Theme.of(context).platform == TargetPlatform.android
        ? 'Health Connect'
        : 'Apple Health';
    return [
      _Slide(
        icon: AppIcons.restaurantMenuRounded,
        colour: AppColours.accentMeal,
        title: 'Log food in seconds',
        body:
            'Search, scan a barcode or tap a favourite. Calories, macros and '
            'water, all in one place.',
      ),
      _Slide(
        icon: AppIcons.trackChangesRounded,
        colour: AppColours.accentProtein,
        title: 'Goals that keep up with you',
        body:
            'Smart goals adjust your targets as your weight changes. Streaks '
            'and achievements keep you going.',
      ),
      _Slide(
        icon: AppIcons.favoriteRounded,
        colour: AppColours.activityBurned,
        title: 'Works with $healthApp',
        body:
            'Weigh-ins, steps and workouts sync by themselves, and a Home '
            "Screen widget shows what's left today.",
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final slides = _slides(context);
    return Scaffold(
      backgroundColor: AppColours.background,
      body: Stack(
        fit: StackFit.expand,
        children: [
          const AuthBackdrop(darken: 0.92),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(24, 20, 24, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Align(
                    alignment: Alignment.centerLeft,
                    child: BrandWordmark(size: 26),
                  ),
                  Expanded(
                    child: NotificationListener<ScrollStartNotification>(
                      onNotification: (notification) {
                        if (notification.dragDetails != null) {
                          _stopAutoAdvance();
                        }
                        return false;
                      },
                      child: PageView.builder(
                        controller: _pages,
                        itemCount: slides.length,
                        onPageChanged: (page) => setState(() => _page = page),
                        itemBuilder: (context, index) =>
                            _SlideView(slide: slides[index]),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  _PageDots(count: slides.length, index: _page),
                  const SizedBox(height: 28),
                  PrimaryButton(
                    label: 'Get started',
                    onPressed: () => Navigator.pushNamed(
                      context,
                      CreateAccountPage.routeName,
                    ),
                  ),
                  const SizedBox(height: 10),
                  SizedBox(
                    height: 52,
                    child: OutlinedButton(
                      onPressed: () =>
                          Navigator.pushNamed(context, SignInPage.routeName),
                      child: const Text('I already have an account'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Slide {
  const _Slide({
    required this.icon,
    required this.colour,
    required this.title,
    required this.body,
  });

  final IconData icon;
  final Color colour;
  final String title;
  final String body;
}

class _SlideView extends StatelessWidget {
  const _SlideView({required this.slide});

  final _Slide slide;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisAlignment: MainAxisAlignment.end,
      children: [
        Container(
          width: 48,
          height: 48,
          decoration: BoxDecoration(
            color: AppColours.surfaceRaised,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Icon(slide.icon, color: slide.colour, size: 26),
        ),
        const SizedBox(height: 16),
        Text(
          slide.title,
          style: AppTextStyles.headline.copyWith(
            fontSize: 32,
            letterSpacing: -0.5,
            height: 1.1,
          ),
        ),
        const SizedBox(height: 10),
        Text(
          slide.body,
          style: AppTextStyles.bodyMuted.copyWith(fontSize: 16.5),
        ),
      ],
    );
  }
}

class _PageDots extends StatelessWidget {
  const _PageDots({required this.count, required this.index});

  final int count;
  final int index;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        for (var i = 0; i < count; i++)
          AnimatedContainer(
            duration: const Duration(milliseconds: 220),
            margin: const EdgeInsets.only(right: 6),
            width: i == index ? 22 : 7,
            height: 7,
            decoration: BoxDecoration(
              color: i == index ? AppColours.onDark : AppColours.textFaint,
              borderRadius: BorderRadius.circular(4),
            ),
          ),
      ],
    );
  }
}

class StartPageMessage {
  const StartPageMessage(this.message);

  final String message;
}
