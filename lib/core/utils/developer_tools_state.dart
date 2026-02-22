import 'package:flutter/foundation.dart';

/// Singleton class to manage developer tools unlock state across the app
/// This is memory-only and resets when the app restarts
class DeveloperToolsState extends ChangeNotifier {
  static final DeveloperToolsState _instance = DeveloperToolsState._internal();

  factory DeveloperToolsState() {
    return _instance;
  }

  DeveloperToolsState._internal();

  bool _isUnlocked = false;

  bool get isUnlocked => _isUnlocked;

  void unlock() {
    if (!_isUnlocked) {
      _isUnlocked = true;
      notifyListeners();
    }
  }

  void lock() {
    if (_isUnlocked) {
      _isUnlocked = false;
      notifyListeners();
    }
  }
}
