import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:myhealthtrackr/services/auth_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A saved copy of one GET response.
class CachedResponse {
  const CachedResponse({required this.json, required this.savedAt});

  final Object? json;
  final DateTime savedAt;
}

/// Keeps the last answer to the user's own GET requests (diary, targets,
/// water, weight, recent foods, profile) so screens can still show them when
/// the phone is offline.
///
/// Entries are keyed by user and path, kept on the phone in
/// SharedPreferences, and capped at [maxEntries] (oldest dropped first).
class OfflineCache {
  OfflineCache({
    Future<SharedPreferences>? preferences,
    this.maxEntries = 200,
    this.saveDelay = const Duration(milliseconds: 300),
  }) : _preferences = preferences ?? SharedPreferences.getInstance();

  /// The app's cache, set up in main(). Null in tests unless a test sets it.
  static OfflineCache? shared;

  static const String storageKey = 'offline_cache.v1';

  /// Bigger answers are not worth keeping on the phone.
  static const int _maxBodyLength = 256 * 1024;

  final Future<SharedPreferences> _preferences;
  final int maxEntries;
  final Duration saveDelay;

  Map<String, _Entry>? _entries;
  Future<Map<String, _Entry>>? _loading;
  Timer? _saveTimer;

  /// Only the signed-in user's own data is cached. Food search results are
  /// not: search is online only. The empty search (the recent foods list) is.
  static bool isCacheable(Uri uri) {
    final path = uri.path;
    if (!path.startsWith('/users/')) return false;
    // A full copy of the user's data: large, and only wanted fresh.
    if (path == '/users/me/export') return false;
    if (path.endsWith('/foods/search')) {
      return (uri.queryParameters['q'] ?? '').trim().isEmpty;
    }
    return true;
  }

  static String keyFor(Uri uri, AuthSession? session) {
    final query = uri.queryParameters.entries.toList()
      ..sort((left, right) => left.key.compareTo(right.key));
    final queryText = query
        .map((entry) => '${entry.key}=${entry.value}')
        .join('&');
    return '${session?.userId ?? 0}|${uri.path}?$queryText';
  }

  Future<CachedResponse?> read(Uri uri, AuthSession? session) async {
    final entries = await _load();
    final entry = entries[keyFor(uri, session)];
    if (entry == null) return null;
    return CachedResponse(json: jsonDecode(entry.body), savedAt: entry.savedAt);
  }

  Future<void> write(Uri uri, AuthSession? session, Object? json) async {
    final body = jsonEncode(json);
    if (body.length > _maxBodyLength) return;
    final entries = await _load();
    final key = keyFor(uri, session);
    entries.remove(key);
    entries[key] = _Entry(body: body, savedAt: DateTime.now());
    while (entries.length > maxEntries) {
      entries.remove(entries.keys.first);
    }
    _scheduleSave();
  }

  /// Forgets everything, for example when the user signs out.
  Future<void> clear() async {
    _saveTimer?.cancel();
    _entries = <String, _Entry>{};
    final preferences = await _preferences;
    await preferences.remove(storageKey);
  }

  /// Writes any pending changes now.
  Future<void> flush() async {
    _saveTimer?.cancel();
    _saveTimer = null;
    final entries = _entries;
    if (entries == null) return;
    final preferences = await _preferences;
    await preferences.setString(
      storageKey,
      jsonEncode({
        for (final entry in entries.entries) entry.key: entry.value.toJson(),
      }),
    );
  }

  void _scheduleSave() {
    _saveTimer?.cancel();
    _saveTimer = Timer(saveDelay, () {
      unawaited(
        flush().catchError((Object error) {
          debugPrint('Failed to save the offline cache: $error');
        }),
      );
    });
  }

  Future<Map<String, _Entry>> _load() {
    final entries = _entries;
    if (entries != null) return Future.value(entries);
    return _loading ??= _readFromStorage().then((loaded) {
      // A write may have happened while loading: keep the loaded map.
      return _entries ??= loaded;
    });
  }

  Future<Map<String, _Entry>> _readFromStorage() async {
    try {
      final preferences = await _preferences;
      final raw = preferences.getString(storageKey);
      if (raw == null || raw.isEmpty) return <String, _Entry>{};
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return <String, _Entry>{};
      final entries = <String, _Entry>{};
      for (final item in decoded.entries) {
        final entry = _Entry.fromJson(item.value);
        if (entry != null) entries[item.key] = entry;
      }
      // Oldest first, so trimming drops the oldest.
      final sorted = entries.entries.toList()
        ..sort(
          (left, right) => left.value.savedAt.compareTo(right.value.savedAt),
        );
      return {for (final entry in sorted) entry.key: entry.value};
    } catch (error) {
      debugPrint('Failed to read the offline cache: $error');
      return <String, _Entry>{};
    }
  }
}

class _Entry {
  const _Entry({required this.body, required this.savedAt});

  final String body;
  final DateTime savedAt;

  Map<String, Object> toJson() => {
    'body': body,
    'saved_at': savedAt.toIso8601String(),
  };

  static _Entry? fromJson(Object? json) {
    if (json is! Map<String, dynamic>) return null;
    final body = json['body'];
    final savedAt = DateTime.tryParse(json['saved_at']?.toString() ?? '');
    if (body is! String || savedAt == null) return null;
    return _Entry(body: body, savedAt: savedAt);
  }
}
