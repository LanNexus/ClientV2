import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

class PlatformSectionStateStore {
  static const String _storageKey = 'dashboard_platform_section_expanded_states';

  static Future<Map<String, bool>> loadStates() async {
    final prefs = await SharedPreferences.getInstance();
    final rawValue = prefs.getString(_storageKey);
    if (rawValue == null || rawValue.isEmpty) {
      return <String, bool>{};
    }

    try {
      final decoded = jsonDecode(rawValue);
      if (decoded is! Map<String, dynamic>) {
        return <String, bool>{};
      }

      return decoded.map<String, bool>((key, value) {
        final resolvedValue = value is bool ? value : value == true;
        return MapEntry(key, resolvedValue);
      });
    } catch (_) {
      return <String, bool>{};
    }
  }

  static Future<void> saveStates(Map<String, bool> states) async {
    final prefs = await SharedPreferences.getInstance();
    final normalized = states.map<String, bool>((key, value) => MapEntry(key, value));
    await prefs.setString(_storageKey, jsonEncode(normalized));
  }

  static Future<void> updateState(String sectionId, bool isExpanded) async {
    final currentStates = await loadStates();
    currentStates[sectionId] = isExpanded;
    await saveStates(currentStates);
  }
}
