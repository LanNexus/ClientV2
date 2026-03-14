import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

enum AppNotificationType { info, success, warning, error }

/// Data class representing a single in-app notification banner.
class AppNotification {
  final String message;

  /// Label for the primary (right-side) action button.
  final String? actionLabel;
  final VoidCallback? onAction;

  /// Label for a secondary action button (shown left of the primary).
  final String? secondaryActionLabel;
  final VoidCallback? onSecondaryAction;

  /// How long before the banner auto-dismisses. Use [Duration.zero] to disable.
  final Duration autoDismiss;

  /// Called when the banner is dismissed for any reason (timed out, replaced,
  /// or explicitly closed).
  final VoidCallback? onDismissed;

  /// Controls the color and icon of the banner.
  final AppNotificationType type;

  const AppNotification({
    required this.message,
    this.type = AppNotificationType.info,
    this.actionLabel,
    this.onAction,
    this.secondaryActionLabel,
    this.onSecondaryAction,
    this.autoDismiss = const Duration(seconds: 4),
    this.onDismissed,
  });
}

/// Global singleton that manages the currently displayed in-app banner.
///
/// Call [show] from anywhere (no BuildContext needed) to display a banner.
/// The [SidebarShellState] listens to this and renders [_UpdateBanner] in the
/// content area, so the banner never overlaps the nav sidebar or title bar.
///
/// New notifications immediately replace any current one.
class AppNotificationService extends ChangeNotifier {
  static final AppNotificationService _instance = AppNotificationService._();
  factory AppNotificationService() => _instance;
  AppNotificationService._();

  AppNotification? _current;
  AppNotification? get current => _current;

  Timer? _dismissTimer;

  void show(AppNotification notification) {
    _dismissTimer?.cancel();
    final prev = _current;
    _current = notification;
    notifyListeners();
    // Fire onDismissed for the notification that was replaced
    prev?.onDismissed?.call();
    if (notification.autoDismiss != Duration.zero) {
      _dismissTimer = Timer(notification.autoDismiss, dismiss);
    }
  }

  void dismiss() {
    if (_current == null) return;
    _dismissTimer?.cancel();
    final prev = _current;
    _current = null;
    notifyListeners();
    prev?.onDismissed?.call();
  }
}

/// Convenience extension so widgets can call [context.showBanner('...')] without
/// needing to import or reference [AppNotificationService] directly.
extension AppBannerContext on BuildContext {
  void showBanner(
    String message, {
    AppNotificationType type = AppNotificationType.info,
    String? actionLabel,
    VoidCallback? onAction,
    Duration autoDismiss = const Duration(seconds: 4),
  }) {
    AppNotificationService().show(
      AppNotification(
        message: message,
        type: type,
        actionLabel: actionLabel,
        onAction: onAction,
        autoDismiss: autoDismiss,
      ),
    );
  }
}
