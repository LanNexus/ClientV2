import 'dart:io';

import 'package:dbus/dbus.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lannexus/core/utils/kde_window_activation.dart';

class FakeKdeWindowApi implements KdeWindowApi {
  final Map<String, int?> windows;
  final List<String> activated = [];
  FakeKdeWindowApi(this.windows);

  @override
  Future<List<String>> findWindows() async => windows.keys.toList();
  @override
  Future<int?> windowPid(String windowId) async => windows['0_$windowId'];
  @override
  Future<void> activate(String matchId) async => activated.add(matchId);
}

class UnavailableKdeWindowApi implements KdeWindowApi {
  @override
  Future<List<String>> findWindows() async => throw StateError('unavailable');
  @override
  Future<int?> windowPid(String windowId) async => null;
  @override
  Future<void> activate(String matchId) async => throw StateError('unexpected');
}

void main() {
  const first = '0_{11111111-1111-4111-8111-111111111111}';
  const second = '0_{22222222-2222-4222-8222-222222222222}';

  test('activates only a window owned by this process', () async {
    final api = FakeKdeWindowApi({first: 7, second: 42, 'invalid': 42});
    expect(await activateOwnKdeWindow(api, 42), isTrue);
    expect(api.activated, [second]);
  });

  test('does not activate missing or ambiguous windows', () async {
    final missing = FakeKdeWindowApi({first: 7});
    final ambiguous = FakeKdeWindowApi({first: 42, second: 42});
    expect(await activateOwnKdeWindow(missing, 42), isFalse);
    expect(await activateOwnKdeWindow(ambiguous, 42), isFalse);
    expect(missing.activated, isEmpty);
    expect(ambiguous.activated, isEmpty);
  });

  test('returns safely when the desktop service is unavailable', () async {
    expect(await activateOwnKdeWindow(UnavailableKdeWindowApi(), 42), isFalse);
  });

  test('finds the running launcher through KDE D-Bus', () async {
    final targetPid = int.parse(Platform.environment['LANNEXUS_TEST_PID']!);
    final client = DBusClient.session();
    try {
      final api = KdeDbusWindowApi(client);
      final matches = await api.findWindows();
      final owners = <int?>[];
      for (final match in matches.where((value) => value.startsWith('0_'))) {
        owners.add(await api.windowPid(match.substring(2)));
      }
      expect(owners.where((owner) => owner == targetPid), hasLength(1));
    } finally {
      await client.close();
    }
  }, skip: Platform.environment['LANNEXUS_TEST_PID'] == null);
}
