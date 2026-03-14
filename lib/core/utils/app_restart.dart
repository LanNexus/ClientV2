import 'package:desktop_updater/updater_controller.dart';

/// Restarts the app and applies any staged update via the plugin's native
/// bat-file mechanism. Works because the app installs to %LOCALAPPDATA% (writable).
void restartApp({DesktopUpdaterController? controller}) {
  controller?.restartApp();
}
