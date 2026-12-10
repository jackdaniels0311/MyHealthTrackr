import 'package:flutter/foundation.dart';

/// Whether the app could reach the server on its most recent request.
///
/// There is no connectivity plugin: the app learns it is offline when a
/// request fails to reach the server, and online again as soon as any
/// request gets an answer (even an error status).
class ConnectivityStatus extends ChangeNotifier {
  ConnectivityStatus._();

  static final ConnectivityStatus instance = ConnectivityStatus._();

  bool _isOffline = false;

  bool get isOffline => _isOffline;

  void reportOffline() => _set(true);

  void reportOnline() => _set(false);

  @visibleForTesting
  void reset() => _isOffline = false;

  void _set(bool offline) {
    if (_isOffline == offline) return;
    _isOffline = offline;
    notifyListeners();
  }
}
