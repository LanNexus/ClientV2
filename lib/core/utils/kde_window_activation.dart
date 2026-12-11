import 'dart:async';

import 'package:dbus/dbus.dart';

abstract class KdeWindowApi {
  Future<List<String>> findWindows();
  Future<int?> windowPid(String windowId);
  Future<void> activate(String matchId);
}

Future<bool> activateOwnKdeWindow(KdeWindowApi api, int processId) async {
  final deadline = DateTime.now().add(const Duration(seconds: 2));
  Future<T> withinDeadline<T>(Future<T> Function() operation) {
    final remaining = deadline.difference(DateTime.now());
    if (remaining <= Duration.zero) {
      throw TimeoutException('KDE activation timed out');
    }
    return operation().timeout(remaining);
  }

  try {
    final matches = await withinDeadline(api.findWindows);
    final owned = <String>[];
    final pattern = RegExp(
      r'^0_\{[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}\}$',
    );
    for (final match in matches.take(32)) {
      if (!pattern.hasMatch(match)) continue;
      final windowPid = await withinDeadline(
        () => api.windowPid(match.substring(2)),
      );
      if (windowPid == processId) owned.add(match);
      if (owned.length > 1) return false;
    }
    if (owned.length != 1) return false;
    await withinDeadline(() => api.activate(owned.single));
    return true;
  } catch (_) {
    return false;
  }
}

class KdeDbusWindowApi implements KdeWindowApi {
  final DBusClient client;
  KdeDbusWindowApi(this.client);

  @override
  Future<List<String>> findWindows() async {
    final response = await client.callMethod(
      destination: 'org.kde.KWin',
      path: DBusObjectPath('/WindowsRunner'),
      interface: 'org.kde.krunner1',
      name: 'Match',
      values: [DBusString('LAN Nexus')],
    );
    return response.returnValues.single
        .asArray()
        .map((item) => item.asStruct().first.asString())
        .toList();
  }

  @override
  Future<int?> windowPid(String windowId) async {
    final response = await client.callMethod(
      destination: 'org.kde.KWin',
      path: DBusObjectPath('/KWin'),
      interface: 'org.kde.KWin',
      name: 'getWindowInfo',
      values: [DBusString(windowId)],
    );
    final pid = response.returnValues.single.asStringVariantDict()['pid'];
    if (pid is DBusInt32) return pid.value;
    if (pid is DBusUint32) return pid.value;
    return null;
  }

  @override
  Future<void> activate(String matchId) async {
    await client.callMethod(
      destination: 'org.kde.KWin',
      path: DBusObjectPath('/WindowsRunner'),
      interface: 'org.kde.krunner1',
      name: 'Run',
      values: [DBusString(matchId), DBusString('')],
    );
  }
}

Future<bool> activateKdeWindow(int processId) async {
  try {
    final client = DBusClient.session();
    try {
      return await activateOwnKdeWindow(KdeDbusWindowApi(client), processId);
    } finally {
      await client.close();
    }
  } catch (_) {
    return false;
  }
}
