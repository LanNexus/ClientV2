bool isLinuxWaylandSession({
  required bool isLinux,
  required String? sessionType,
  required String? gdkBackend,
}) {
  if (!isLinux) return false;
  final backend = gdkBackend?.split(',').first.trim().toLowerCase();
  if (backend == 'x11') return false;
  if (backend == 'wayland') return true;
  return sessionType?.toLowerCase() == 'wayland';
}

class TrayWindowController {
  final Future<void> Function() hide;
  final Future<void> Function() show;
  final Future<void> Function()? activateDesktop;
  final Future<void> Function()? refreshAfterShow;
  bool _hiddenToTray = false;

  TrayWindowController({
    required this.hide,
    required this.show,
    this.activateDesktop,
    this.refreshAfterShow,
  });

  Future<void> closeToTray() async {
    await hide();
    _hiddenToTray = true;
  }

  Future<void> showFromTray() async {
    await show();
    final wasHidden = _hiddenToTray;
    _hiddenToTray = false;
    await activateDesktop?.call();
    if (wasHidden) await refreshAfterShow?.call();
  }
}
