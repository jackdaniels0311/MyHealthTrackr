/// A food checked by the API against the allergies in the user's profile.
///
/// Each of the user's allergies is in one of the lists. None of them means
/// "safe": the food database can be incomplete or out of date.
class FoodAllergyCheck {
  const FoodAllergyCheck({
    this.contains = const <String>[],
    this.likely = const <String>[],
    this.mayContain = const <String>[],
    this.notListed = const <String>[],
    this.unknown = const <String>[],
    this.isComplete = true,
  });

  /// Declared as an allergen, or in the ingredients.
  final List<String> contains;

  /// Guessed from the food's name.
  final List<String> likely;

  /// On the label as "may contain", or a related food was declared.
  final List<String> mayContain;

  /// The food's details don't mention these.
  final List<String> notListed;

  /// The food has no details to check these against.
  final List<String> unknown;

  /// False when looking up the barcode can give a better answer.
  final bool isComplete;

  /// Null when the user has no allergies saved, or from an older API.
  static FoodAllergyCheck? fromApi(Object? json) {
    if (json is! Map<String, dynamic>) return null;
    List<String> read(String key) {
      final value = json[key];
      return value is List
          ? value.map((item) => item.toString()).toList(growable: false)
          : const <String>[];
    }

    return FoodAllergyCheck(
      contains: read('contains'),
      likely: read('likely'),
      mayContain: read('may_contain'),
      notListed: read('not_listed'),
      unknown: read('unknown'),
      isComplete: json['complete'] != false,
    );
  }

  /// Whether the food has, or probably has, one of the user's allergens.
  bool get isStrongWarning => contains.isNotEmpty || likely.isNotEmpty;

  bool get isWarning => isStrongWarning || mayContain.isNotEmpty;

  /// The warnings, strongest first, such as "Contains milk and eggs".
  List<String> get warnings => [
    if (contains.isNotEmpty) 'Contains ${_join(contains, 'and')}',
    if (likely.isNotEmpty) 'Likely contains ${_join(likely, 'and')}',
    if (mayContain.isNotEmpty) 'May contain ${_join(mayContain, 'and')}',
  ];

  /// What is known about the allergens there is no warning for.
  String? get note {
    final parts = [
      if (notListed.isNotEmpty) 'No ${_join(notListed, 'or')} listed.',
      if (unknown.isNotEmpty)
        'No details about ${_join(unknown, 'or')} for this food.',
    ];
    return parts.isEmpty ? null : parts.join(' ');
  }

  static String _join(List<String> items, String word) => items.length < 2
      ? items.join()
      : '${items.sublist(0, items.length - 1).join(', ')} $word ${items.last}';
}
