import 'dart:convert';
import 'dart:io';

import 'package:quickjs_engine/quickjs_engine.dart';

/// Callback function type for JS-to-Dart communication.
typedef DartCallback = Future<dynamic> Function(Map<String, dynamic> args);

/// Shared context passed to every JS message handler registrar.
/// Bundles the runtime, registered callbacks, and common utility methods.
class JsBridgeHandlerContext {
  final JavascriptRuntime runtime;
  final Map<String, DartCallback> callbacks;

  const JsBridgeHandlerContext({required this.runtime, required this.callbacks});

  // ---------------------------------------------------------------------------
  // Parsing helpers
  // ---------------------------------------------------------------------------

  Map<String, dynamic> parseArgs(dynamic message) {
    if (message is String) return _parseJson(message);
    if (message is Map) return Map<String, dynamic>.from(message);
    throw Exception('Unexpected message type: ${message.runtimeType}');
  }

  Map<String, dynamic> _parseJson(String message) {
    try {
      final decoded = jsonDecode(message);
      if (decoded is Map) return Map<String, dynamic>.from(decoded);
      throw Exception('Parsed JSON is not a Map: ${decoded.runtimeType}');
    } catch (e) {
      throw Exception('Failed to parse JSON message: $e');
    }
  }

  // ---------------------------------------------------------------------------
  // Path helpers
  // ---------------------------------------------------------------------------

  /// Expands %ENV_VAR% placeholders on Windows.
  String expandEnvVars(String input) {
    if (!Platform.isWindows) return input;
    return input.replaceAllMapped(RegExp(r'%([^%]+)%'), (match) {
      final name = match.group(1);
      if (name == null || name.isEmpty) return match.group(0) ?? '';
      return Platform.environment[name] ?? (match.group(0) ?? '');
    });
  }

  /// Expands env vars then normalises path separators for the current platform.
  String normalizePath(String input) {
    final expanded = expandEnvVars(input);
    return Platform.isWindows ? expanded.replaceAll('/', '\\') : expanded.replaceAll('\\', '/');
  }

  // ---------------------------------------------------------------------------
  // Content helpers
  // ---------------------------------------------------------------------------

  /// Normalises createFile content (String, List, or null) to a LF-only string.
  String normalizeFileContent(dynamic value) {
    if (value == null) return '';
    final String raw;
    if (value is List) {
      raw = value.map((line) => line?.toString() ?? '').join('\n');
    } else {
      raw = value.toString();
    }
    return raw.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
  }
}
