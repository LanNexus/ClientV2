import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:lannexus/core/utils/refresh_restored_window.dart';

void main() {
  test('refreshes and restores the original window size', () async {
    var size = const Size(1280, 720);
    final sizes = <Size>[];
    await refreshRestoredWindow(
      isMaximized: () async => false,
      getSize: () async => size,
      setSize: (value) async {
        size = value;
        sizes.add(value);
      },
      wait: (_) async {},
    );
    expect(sizes, [const Size(1281, 720), const Size(1280, 720)]);
  });

  test('does not overwrite a resize made during refresh', () async {
    var size = const Size(1280, 720);
    await refreshRestoredWindow(
      isMaximized: () async => false,
      getSize: () async => size,
      setSize: (value) async {
        size = value;
      },
      wait: (_) async {
        size = const Size(1400, 800);
      },
    );
    expect(size, const Size(1400, 800));
  });

  test('does not resize maximized windows', () async {
    var resized = false;
    await refreshRestoredWindow(
      isMaximized: () async => true,
      getSize: () async => const Size(1280, 720),
      setSize: (_) async {
        resized = true;
      },
    );
    expect(resized, isFalse);
  });
}
