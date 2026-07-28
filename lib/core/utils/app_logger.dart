import 'package:flutter/foundation.dart';

class AppLogger {
  static const bool _forceLogs = bool.fromEnvironment('LAN_NEXUS_LOGS', defaultValue: false);

  static void debug(String message) {
    if (kDebugMode || _forceLogs) {
      debugPrint(message);
    }
  }
}
