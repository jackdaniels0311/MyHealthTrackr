import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:myhealthtrackr/pages/profile_creation_loading_page.dart';
import 'package:myhealthtrackr/pages/start_page.dart';
import 'package:myhealthtrackr/services/api_client.dart';
import 'package:myhealthtrackr/services/auth_scope.dart';
import 'package:myhealthtrackr/services/auth_service.dart';
import 'package:myhealthtrackr/services/onboarding_progress.dart';
import 'package:myhealthtrackr/services/profile_service.dart';
import 'package:myhealthtrackr/themes/app_colours.dart';
import 'package:myhealthtrackr/themes/app_icons.dart';
import 'package:myhealthtrackr/themes/app_text_styles.dart';
import 'package:myhealthtrackr/widgets/app_snack.dart';
import 'package:myhealthtrackr/widgets/onboarding_kit.dart';

/// Profile setup, one question per screen: name, age and gender, height and
/// weight, activity, then food needs (optional).
///
/// New accounts land here straight after sign-up. Profile details also
/// opens it with [isEditingProfile] to change the saved answers.
class AccountCreatedPage extends StatefulWidget {
  const AccountCreatedPage({
    super.key,
    required this.email,
    required this.name,
    this.successMessage,
    this.isEditingProfile = false,
    this.profileService,
    this.resume,
    this.progressStore,
  });

  static const routeName = '/account-created';

  /// Defaults to the real API; tests pass one with a fake client.
  final ProfileService? profileService;

  final String email;
  final String name;
  final String? successMessage;
  final bool isEditingProfile;

  /// Answers and step saved when the app was closed part way through
  /// setup. They win over the saved profile.
  final OnboardingProgress? resume;

  /// Defaults to [OnboardingProgressStore.instance].
  final OnboardingProgressStore? progressStore;

  @override
  State<AccountCreatedPage> createState() => _AccountCreatedPageState();
}

enum _Step { name, about, body, activity, food }

class _AccountCreatedPageState extends State<AccountCreatedPage> {
  static const List<String> _genderOptions = <String>[
    'Female',
    'Male',
    'Non-binary',
    'Prefer not to say',
  ];

  static const List<String> _allergyOptions = <String>[
    'Peanuts',
    'Tree nuts',
    'Dairy',
    'Eggs',
    'Gluten',
    'Wheat',
    'Soy',
    'Fish',
    'Shellfish',
  ];

  static const List<String> _dietOptions = <String>[
    'Vegetarian',
    'Vegan',
    'Pescatarian',
    'Halal',
    'Kosher',
    'Gluten-free',
    'Dairy-free',
  ];

  static const Map<String, (String, IconData)> _activityDetails = {
    'Not Active': (
      'Mostly sitting, with little exercise.',
      AppIcons.selfImprovementRounded,
    ),
    'Lightly Active': (
      'Some walking or light workouts most days.',
      AppIcons.directionsWalkRounded,
    ),
    'Active': (
      'Regular exercise or an active job.',
      AppIcons.directionsRunRounded,
    ),
    'Very Active': (
      'Hard training or physical work most days.',
      AppIcons.fitnessCenterRounded,
    ),
  };

  ProfileService get _profileService =>
      widget.profileService ?? const ProfileService();
  final TextEditingController _nameController = TextEditingController();
  final TextEditingController _heightController = TextEditingController();
  final TextEditingController _weightController = TextEditingController();
  final TextEditingController _otherAllergiesController =
      TextEditingController();
  final TextEditingController _otherDietController = TextEditingController();
  final FocusNode _weightFocus = FocusNode();

  bool _hasLoadedProfile = false;
  bool _hasShownSuccessMessage = false;
  bool _isLoadingProfile = true;
  bool _isSubmitting = false;
  int _stepIndex = 0;

  String? _loadError;
  UserProfile? _baseProfile;
  DateTime? _dateOfBirth;
  String? _gender;
  String? _activityLevel;
  final Set<String> _allergies = <String>{};
  final Set<String> _diets = <String>{};
  bool _noAllergies = false;
  bool _noDiet = false;

  _Step get _step => _Step.values[_stepIndex];
  bool get _isLastStep => _stepIndex == _Step.values.length - 1;

  /// First-run setup, rather than changing a saved profile.
  bool get _isOnboarding => !widget.isEditingProfile;

  /// Keeps the answers so far, so closing the app doesn't lose them.
  @override
  void setState(VoidCallback fn) {
    super.setState(fn);
    _rememberProgress();
  }

  void _rememberProgress() {
    if (!_isOnboarding || _isLoadingProfile || _loadError != null) return;
    // Gone on to the goal, which keeps its own progress.
    if (_isSubmitting || ModalRoute.of(context)?.isCurrent == false) return;
    (widget.progressStore ?? OnboardingProgressStore.instance).save(
      AuthScope.of(context).session?.userId,
      OnboardingProgress(
        stage: OnboardingStage.profile,
        step: _step.name,
        answers: {
          'name': _nameController.text,
          'dateOfBirth': _dateOfBirth?.toIso8601String(),
          'gender': _gender,
          'height': _heightController.text,
          'weight': _weightController.text,
          'activity': _activityLevel,
          'allergies': _allergies.toList(),
          'diets': _diets.toList(),
          'noAllergies': _noAllergies,
          'noDiet': _noDiet,
          'otherAllergies': _otherAllergiesController.text,
          'otherDiet': _otherDietController.text,
        },
      ),
    );
  }

  /// Puts back what was answered before the app was closed.
  void _applyResume() {
    final resume = widget.resume;
    if (resume == null || resume.stage != OnboardingStage.profile) return;
    final a = resume.answers;
    String? text(String key) => a[key] is String ? a[key] as String : null;
    List<String> list(String key) =>
        a[key] is List ? [for (final v in a[key] as List) '$v'] : const [];

    final name = text('name');
    if (name != null) _nameController.text = name;
    final dob = DateTime.tryParse(text('dateOfBirth') ?? '');
    if (dob != null) _dateOfBirth = dob;
    if (_genderOptions.contains(text('gender'))) _gender = text('gender');
    final height = text('height');
    if (height != null) _heightController.text = height;
    final weight = text('weight');
    if (weight != null) _weightController.text = weight;
    if (UserProfile.activityLevels.contains(text('activity'))) {
      _activityLevel = text('activity');
    }
    if (a.containsKey('allergies')) {
      _allergies
        ..clear()
        ..addAll(list('allergies').where(_allergyOptions.contains));
      _diets
        ..clear()
        ..addAll(list('diets').where(_dietOptions.contains));
      _noAllergies = a['noAllergies'] == true;
      _noDiet = a['noDiet'] == true;
      _otherAllergiesController.text = text('otherAllergies') ?? '';
      _otherDietController.text = text('otherDiet') ?? '';
    }
    final step = _Step.values.where((s) => s.name == resume.step).firstOrNull;
    if (step != null) {
      // Never past a step whose answer is missing.
      _stepIndex = 0;
      while (_stepIndex < step.index && _canContinue) {
        _stepIndex += 1;
      }
    }
  }

  @override
  void initState() {
    super.initState();
    _nameController.text = widget.name;
    _otherAllergiesController.addListener(_rememberTyping);
    _otherDietController.addListener(_rememberTyping);
  }

  void _rememberTyping() {
    if (mounted) _rememberProgress();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();

    if (!_hasShownSuccessMessage && widget.successMessage != null) {
      _hasShownSuccessMessage = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        AppSnack.success(context, widget.successMessage!);
      });
    }

    if (_hasLoadedProfile) return;
    _hasLoadedProfile = true;
    _loadExistingProfile();
  }

  @override
  void dispose() {
    _nameController.dispose();
    _heightController.dispose();
    _weightController.dispose();
    _otherAllergiesController.dispose();
    _otherDietController.dispose();
    _weightFocus.dispose();
    super.dispose();
  }

  Future<void> _loadExistingProfile() async {
    final authController = AuthScope.of(context);

    setState(() {
      _isLoadingProfile = true;
      _loadError = null;
    });

    try {
      final profile = await authController.withAuthenticatedSession(
        (session) => _profileService.fetchProfile(session: session),
      );
      if (!mounted) return;

      setState(() {
        _baseProfile = profile;
        _nameController.text = profile.fullName ?? widget.name;
        _dateOfBirth = profile.dateOfBirth;
        _gender = _clean(profile.gender);
        _activityLevel =
            UserProfile.activityLevels.contains(profile.activityLevel)
            ? profile.activityLevel
            : null;
        _heightController.text = _formatDecimal(profile.heightCm);
        _weightController.text = _formatDecimal(profile.weightKg);
        _noAllergies = _splitList(
          profile.allergies,
          known: _allergyOptions,
          into: _allergies,
          others: _otherAllergiesController,
        );
        _noDiet = _splitList(
          profile.dietaryPreferences,
          known: _dietOptions,
          into: _diets,
          others: _otherDietController,
        );
        _applyResume();
        _isLoadingProfile = false;
      });
    } on AuthFailure catch (error) {
      await _handleUnauthorizedSession(message: error.message);
    } on ApiFailure catch (error) {
      if (!mounted) return;
      setState(() {
        _loadError = error.message;
        _isLoadingProfile = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loadError = 'Unable to open profile setup: $error';
        _isLoadingProfile = false;
      });
    }
  }

  /// Sorts a saved comma-separated list into the known chips and the free
  /// text. Returns true when it says "None".
  static bool _splitList(
    String? saved, {
    required List<String> known,
    required Set<String> into,
    required TextEditingController others,
  }) {
    into.clear();
    final rest = <String>[];
    var none = false;
    for (final value in _splitCommaSeparated(saved ?? '')) {
      final match = known.where(
        (option) => option.toLowerCase() == value.toLowerCase(),
      );
      if (value.toLowerCase() == 'none') {
        none = true;
      } else if (match.isNotEmpty) {
        into.add(match.first);
      } else {
        rest.add(value);
      }
    }
    others.text = rest.join(', ');
    return none && into.isEmpty && rest.isEmpty;
  }

  /// The chips and free text as one list to save, "None", or null when
  /// nothing was said.
  static String? _joinList({
    required bool none,
    required Set<String> chosen,
    required List<String> knownOrder,
    required String others,
  }) {
    final values = <String>[
      for (final option in knownOrder)
        if (chosen.contains(option)) option,
      ..._splitCommaSeparated(others),
    ];
    if (values.isNotEmpty) return values.join(', ');
    return none ? 'None' : null;
  }

  Future<void> _pickDateOfBirth() async {
    final today = DateTime.now();
    final latest = DateTime(today.year - 18, today.month, today.day);
    final picked = await showAppDatePicker(
      context: context,
      initialDate: _dateOfBirth ?? DateTime(today.year - 30, 1, 1),
      firstDate: DateTime(1900, 1, 1),
      lastDate: latest,
      initialDatePickerMode: _dateOfBirth == null
          ? DatePickerMode.year
          : DatePickerMode.day,
    );
    if (picked == null || !mounted) return;
    setState(() => _dateOfBirth = picked);
  }

  void _goBack() {
    if (_stepIndex == 0) {
      if (widget.isEditingProfile) Navigator.of(context).pop();
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() => _stepIndex -= 1);
  }

  Future<void> _goNext() async {
    if (_isSubmitting || !_canContinue) return;
    FocusScope.of(context).unfocus();
    if (_isLastStep) {
      await _submitProfile();
      return;
    }
    setState(() => _stepIndex += 1);
  }

  Future<void> _skipFood() async {
    setState(() {
      _allergies.clear();
      _diets.clear();
      _otherAllergiesController.clear();
      _otherDietController.clear();
      _noAllergies = false;
      _noDiet = false;
    });
    await _submitProfile();
  }

  bool get _canContinue => switch (_step) {
    _Step.name => _clean(_nameController.text) != null,
    _Step.about => _dateOfBirth != null && _gender != null,
    _Step.body =>
      _numberError(_heightController.text, 'Height', 50, 272) == null &&
          _numberError(_weightController.text, 'Weight', 20, 500) == null &&
          _heightController.text.trim().isNotEmpty &&
          _weightController.text.trim().isNotEmpty,
    _Step.activity => _activityLevel != null,
    _Step.food => true,
  };

  Future<void> _submitProfile() async {
    final baseProfile =
        _baseProfile ??
        UserProfile(
          userId: 0,
          email: widget.email,
          isActive: true,
          fullName: widget.name,
        );

    final name = _clean(_nameController.text);
    final allergies = _joinList(
      none: _noAllergies,
      chosen: _allergies,
      knownOrder: _allergyOptions,
      others: _otherAllergiesController.text,
    );
    final diets = _joinList(
      none: _noDiet,
      chosen: _diets,
      knownOrder: _dietOptions,
      others: _otherDietController.text,
    );
    final updatedProfile = baseProfile.copyWith(
      fullName: name,
      dateOfBirth: _dateOfBirth,
      gender: _gender,
      heightCm: double.tryParse(_heightController.text.trim()),
      weightKg: double.tryParse(_weightController.text.trim()),
      activityLevel: _activityLevel,
      allergies: allergies,
      dietaryPreferences: diets,
      clearFullName: name == null,
      clearAllergies: allergies == null,
      clearDietaryPreferences: diets == null,
    );

    setState(() => _isSubmitting = true);

    final result = await Navigator.of(context).push<Object?>(
      MaterialPageRoute(
        builder: (_) => ProfileCreationLoadingPage(
          profile: updatedProfile,
          isEditingProfile: widget.isEditingProfile,
          profileService: _profileService,
        ),
      ),
    );

    if (!mounted) return;
    setState(() => _isSubmitting = false);

    if (result is UserProfile) {
      Navigator.pop(context, result);
      return;
    }
    if (result is String) AppSnack.error(context, result);
  }

  Future<void> _handleUnauthorizedSession({required String message}) async {
    await AuthScope.of(context).logout();
    if (!mounted) return;
    Navigator.pushNamedAndRemoveUntil(
      context,
      StartPage.routeName,
      (_) => false,
      arguments: StartPageMessage(message),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoadingProfile) {
      return Scaffold(
        backgroundColor: AppColours.background,
        body: Center(
          child: CircularProgressIndicator(color: AppColours.primary),
        ),
      );
    }
    if (_loadError != null) return _buildLoadError();

    final (title, subtitle) = _heading();
    final editing = widget.isEditingProfile;
    return PopScope(
      // A new account can't go back to sign-up: it already exists.
      canPop: editing && _stepIndex == 0,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _stepIndex > 0) _goBack();
      },
      child: OnboardingStepScaffold(
        stepIndex: _stepIndex,
        stepCount: _Step.values.length,
        onBack: _stepIndex > 0 || editing ? _goBack : null,
        backIcon: _stepIndex == 0
            ? AppIcons.closeRounded
            : AppIcons.chevronLeftRounded,
        backLabel: _stepIndex == 0 ? 'Close' : 'Back',
        onSkip: _step == _Step.food && !editing ? _skipFood : null,
        title: title,
        subtitle: subtitle,
        busy: _isSubmitting,
        primaryLabel: _isLastStep
            ? (editing ? 'Save changes' : 'Save profile')
            : 'Continue',
        onPrimary: _canContinue ? _goNext : null,
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 180),
          child: KeyedSubtree(key: ValueKey(_step), child: _buildStepContent()),
        ),
      ),
    );
  }

  (String, String) _heading() {
    final editing = widget.isEditingProfile;
    return switch (_step) {
      _Step.name =>
        editing
            ? ('Your name', 'This is how you appear in the app.')
            : (
                'Welcome! What should we call you?',
                "Your account is ready. A few quick questions and we'll work "
                    'out your daily targets.',
              ),
      _Step.about => (
        'About you',
        'Age and gender help us estimate how much energy you burn. You must '
            'be 18 or over to use MyHealthTrackr.',
      ),
      _Step.body => (
        'Height and weight',
        'Used for your calorie target and to start your weight chart.',
      ),
      _Step.activity => (
        'How active are you?',
        'Pick the one closest to a normal week. You can change it later.',
      ),
      _Step.food => (
        'Any food needs?',
        'We use these for meal ideas. Pick any that apply, or skip.',
      ),
    };
  }

  Widget _buildStepContent() {
    return switch (_step) {
      _Step.name => _buildNameStep(),
      _Step.about => _buildAboutStep(),
      _Step.body => _buildBodyStep(),
      _Step.activity => _buildActivityStep(),
      _Step.food => _buildFoodStep(),
    };
  }

  Widget _buildNameStep() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const FieldLabel('Name'),
        TextField(
          controller: _nameController,
          textCapitalization: TextCapitalization.words,
          textInputAction: TextInputAction.done,
          style: AppTextStyles.body.copyWith(
            fontSize: 18,
            fontWeight: FontWeight.w600,
          ),
          onChanged: (_) => setState(() {}),
          onSubmitted: (_) => _goNext(),
          decoration: InputDecoration(
            hintText: 'Your name',
            prefixIcon: Icon(
              AppIcons.personOutlineRounded,
              color: AppColours.textSubtle,
            ),
          ),
        ),
        if (widget.email.isNotEmpty) ...[
          const SizedBox(height: 14),
          Row(
            children: [
              Icon(
                AppIcons.emailOutlined,
                size: 18,
                color: AppColours.textSubtle,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Signed in as ${widget.email}',
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyles.bodyMuted.copyWith(
                    color: AppColours.textSubtle,
                    fontSize: 14,
                  ),
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }

  Widget _buildAboutStep() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const FieldLabel('Date of birth'),
        PickerField(
          icon: AppIcons.cakeOutlined,
          value: _dateOfBirth == null ? null : _formatDate(_dateOfBirth!),
          placeholder: 'Choose your date of birth',
          onTap: _pickDateOfBirth,
        ),
        const SizedBox(height: 24),
        const FieldLabel('Gender'),
        for (final option in _genderOptions) ...[
          ChoiceTile(
            title: option,
            dense: true,
            selected: _gender == option,
            onTap: () => setState(() => _gender = option),
          ),
          const SizedBox(height: 8),
        ],
      ],
    );
  }

  Widget _buildBodyStep() {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: _measurementField(
            label: 'Height',
            controller: _heightController,
            unit: 'cm',
            hint: '175',
            error: _numberError(_heightController.text, 'Height', 50, 272),
            action: TextInputAction.next,
            onSubmitted: () => _weightFocus.requestFocus(),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: _measurementField(
            label: 'Weight',
            controller: _weightController,
            focusNode: _weightFocus,
            unit: 'kg',
            hint: '70',
            error: _numberError(_weightController.text, 'Weight', 20, 500),
            action: TextInputAction.done,
            onSubmitted: _goNext,
          ),
        ),
      ],
    );
  }

  Widget _measurementField({
    required String label,
    required TextEditingController controller,
    required String unit,
    required String hint,
    required String? error,
    required TextInputAction action,
    required VoidCallback onSubmitted,
    FocusNode? focusNode,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FieldLabel(label),
        TextField(
          controller: controller,
          focusNode: focusNode,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          inputFormatters: [
            FilteringTextInputFormatter.allow(RegExp(r'[0-9.]')),
          ],
          textInputAction: action,
          onChanged: (_) => setState(() {}),
          onSubmitted: (_) => onSubmitted(),
          style: AppTextStyles.body.copyWith(
            fontSize: 22,
            fontWeight: FontWeight.w700,
          ),
          decoration: InputDecoration(
            hintText: hint,
            errorText: error,
            errorMaxLines: 2,
            suffixText: unit,
            suffixStyle: AppTextStyles.body.copyWith(
              color: AppColours.textSubtle,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildActivityStep() {
    return Column(
      children: [
        for (final level in UserProfile.activityLevels) ...[
          ChoiceTile(
            title: level,
            subtitle: _activityDetails[level]?.$1,
            icon: _activityDetails[level]?.$2,
            iconColour: AppColours.activitySteps,
            selected: _activityLevel == level,
            onTap: () => setState(() => _activityLevel = level),
          ),
          const SizedBox(height: 10),
        ],
      ],
    );
  }

  Widget _buildFoodStep() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _chipSection(
          label: 'Allergies',
          options: _allergyOptions,
          chosen: _allergies,
          none: _noAllergies,
          onNone: (value) => _noAllergies = value,
          others: _otherAllergiesController,
          othersHint: 'Other allergies, separated by commas',
        ),
        const SizedBox(height: 28),
        _chipSection(
          label: 'Diet',
          options: _dietOptions,
          chosen: _diets,
          none: _noDiet,
          onNone: (value) => _noDiet = value,
          others: _otherDietController,
          othersHint: 'Anything else, separated by commas',
        ),
      ],
    );
  }

  Widget _chipSection({
    required String label,
    required List<String> options,
    required Set<String> chosen,
    required bool none,
    required ValueChanged<bool> onNone,
    required TextEditingController others,
    required String othersHint,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FieldLabel(label),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            ToggleChip(
              label: 'None',
              selected: none,
              onTap: () => setState(() {
                onNone(!none);
                if (!none) {
                  chosen.clear();
                  others.clear();
                }
              }),
            ),
            for (final option in options)
              ToggleChip(
                label: option,
                selected: chosen.contains(option),
                onTap: () => setState(() {
                  onNone(false);
                  if (!chosen.remove(option)) chosen.add(option);
                }),
              ),
          ],
        ),
        const SizedBox(height: 12),
        TextField(
          controller: others,
          textCapitalization: TextCapitalization.sentences,
          style: AppTextStyles.body,
          onChanged: (value) {
            if (value.trim().isNotEmpty && none) setState(() => onNone(false));
          },
          decoration: InputDecoration(
            hintText: othersHint,
            isDense: true,
            prefixIcon: Icon(
              AppIcons.addRounded,
              color: AppColours.textSubtle,
              size: 20,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildLoadError() {
    return Scaffold(
      backgroundColor: AppColours.background,
      body: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(28),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                OnboardingHeroIcon(
                  icon: AppIcons.cloudOffRounded,
                  colour: AppColours.textSubtle,
                ),
                const SizedBox(height: 20),
                Text(
                  "Couldn't load your profile",
                  textAlign: TextAlign.center,
                  style: AppTextStyles.headline.copyWith(fontSize: 24),
                ),
                const SizedBox(height: 8),
                Text(
                  _loadError!,
                  textAlign: TextAlign.center,
                  style: AppTextStyles.bodyMuted.copyWith(
                    color: AppColours.textSubtle,
                  ),
                ),
                const SizedBox(height: 24),
                PrimaryButton(
                  label: 'Try again',
                  onPressed: _loadExistingProfile,
                ),
                if (widget.isEditingProfile)
                  TextButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('Close'),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  static List<String> _splitCommaSeparated(String value) {
    final unique = <String>[];
    for (final part in value.split(',')) {
      final entry = part.trim();
      if (entry.isNotEmpty && !unique.contains(entry)) unique.add(entry);
    }
    return unique;
  }

  static String? _clean(String? value) {
    final trimmed = value?.trim() ?? '';
    return trimmed.isEmpty ? null : trimmed;
  }

  /// Null when [value] is empty or in range.
  static String? _numberError(
    String value,
    String label,
    double min,
    double max,
  ) {
    final trimmed = value.trim();
    if (trimmed.isEmpty) return null;
    final parsed = double.tryParse(trimmed);
    if (parsed == null) return 'Enter a number';
    if (parsed < min || parsed > max) {
      return '${_formatDecimal(min)} to ${_formatDecimal(max)}';
    }
    return null;
  }

  static String _formatDecimal(double? value) {
    if (value == null) return '';
    return value == value.roundToDouble()
        ? value.toStringAsFixed(0)
        : value.toStringAsFixed(1);
  }

  static String _formatDate(DateTime value) {
    const months = [
      'January',
      'February',
      'March',
      'April',
      'May',
      'June',
      'July',
      'August',
      'September',
      'October',
      'November',
      'December',
    ];
    return '${value.day} ${months[value.month - 1]} ${value.year}';
  }
}
