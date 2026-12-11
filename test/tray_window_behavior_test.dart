import 'package:flutter_test/flutter_test.dart';
import 'package:lannexus/core/utils/tray_window_behavior.dart';

void main() {
  test('detects Linux Wayland sessions', () {
    expect(
      isLinuxWaylandSession(
        isLinux: true,
        sessionType: 'wayland',
        gdkBackend: null,
      ),
      isTrue,
    );
    expect(
      isLinuxWaylandSession(
        isLinux: true,
        sessionType: 'wayland',
        gdkBackend: 'x11',
      ),
      isFalse,
    );
    expect(
      isLinuxWaylandSession(
        isLinux: true,
        sessionType: 'x11',
        gdkBackend: 'wayland,x11',
      ),
      isTrue,
    );
    expect(
      isLinuxWaylandSession(
        isLinux: true,
        sessionType: 'x11',
        gdkBackend: null,
      ),
      isFalse,
    );
    expect(
      isLinuxWaylandSession(
        isLinux: false,
        sessionType: 'wayland',
        gdkBackend: null,
      ),
      isFalse,
    );
  });

  test('close hides the window and tray activation shows it', () async {
    final calls = <String>[];
    final controller = TrayWindowController(
      hide: () async => calls.add('hide'),
      show: () async => calls.add('show'),
      activateDesktop: () async => calls.add('activate'),
      refreshAfterShow: () async => calls.add('refresh'),
    );
    await controller.closeToTray();
    await controller.showFromTray();
    expect(calls, ['hide', 'show', 'activate', 'refresh']);
  });

  test('other platforms keep hiding and showing the window', () async {
    final calls = <String>[];
    final controller = TrayWindowController(
      hide: () async => calls.add('hide'),
      show: () async => calls.add('show'),
    );
    await controller.closeToTray();
    await controller.showFromTray();
    expect(calls, ['hide', 'show']);
  });
}
