import 'package:sentry_flutter/sentry_flutter.dart';

/// Utility class for common Sentry operations
class SentryHelper {
  /// Add a breadcrumb with a message
  static void addBreadcrumb(String message, {String? category, SentryLevel? level, Map<String, dynamic>? data}) {
    Sentry.addBreadcrumb(
      Breadcrumb(message: message, category: category, level: level ?? SentryLevel.info, data: data),
    );
  }

  /// Capture an exception with context
  static Future<void> captureException(
    dynamic exception, {
    StackTrace? stackTrace,
    String? context,
    Map<String, dynamic>? extras,
  }) async {
    final hint = Hint();
    if (context != null) {
      hint.set('context', context);
    }
    if (extras != null) {
      for (final entry in extras.entries) {
        hint.set(entry.key, entry.value);
      }
    }

    await Sentry.captureException(exception, stackTrace: stackTrace, hint: hint);
  }

  /// Capture a message with level
  static Future<void> captureMessage(
    String message, {
    SentryLevel level = SentryLevel.info,
    Map<String, dynamic>? extras,
  }) async {
    await Sentry.captureMessage(message, level: level);

    if (extras != null) {
      Sentry.configureScope((scope) {
        for (final entry in extras.entries) {
          scope.setExtra(entry.key, entry.value);
        }
      });
    }
  }

  /// Set user context (e.g., after login or server selection)
  static void setUser({String? id, String? username, String? email, Map<String, dynamic>? extras}) {
    Sentry.configureScope((scope) {
      scope.setUser(SentryUser(id: id, username: username, email: email, data: extras));
    });
  }

  /// Clear user context (e.g., after logout)
  static void clearUser() {
    Sentry.configureScope((scope) {
      scope.setUser(null);
    });
  }

  /// Set custom context for the current scope
  static void setContext(String key, Map<String, dynamic> context) {
    Sentry.configureScope((scope) {
      scope.setContexts(key, context);
    });
  }

  /// Add a tag to all future events
  static void setTag(String key, String value) {
    Sentry.configureScope((scope) {
      scope.setTag(key, value);
    });
  }

  /// Track a performance transaction
  static Future<T> trackTransaction<T>({
    required String operation,
    required String description,
    required Future<T> Function() task,
    Map<String, dynamic>? data,
  }) async {
    final transaction = Sentry.startTransaction(operation, description);
    try {
      final result = await task();
      transaction.status = const SpanStatus.ok();
      return result;
    } catch (e) {
      transaction.status = const SpanStatus.internalError();
      transaction.throwable = e;
      rethrow;
    } finally {
      await transaction.finish();
    }
  }

  /// Add network request breadcrumb
  static void addNetworkBreadcrumb({required String method, required String url, int? statusCode, String? reason}) {
    addBreadcrumb(
      '$method $url ${statusCode != null ? "($statusCode)" : ""}',
      category: 'http',
      level: statusCode != null && statusCode >= 400 ? SentryLevel.error : SentryLevel.info,
      data: {
        'method': method,
        'url': url,
        if (statusCode != null) 'status_code': statusCode,
        if (reason != null) 'reason': reason,
      },
    );
  }
}
