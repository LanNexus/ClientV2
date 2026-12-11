import 'dart:async';
import 'dart:ui';

Future<void> refreshRestoredWindow({
  required Future<bool> Function() isMaximized,
  required Future<Size> Function() getSize,
  required Future<void> Function(Size) setSize,
  Future<void> Function(Duration)? wait,
}) async {
  try {
    if (await isMaximized()) return;
    final original = await getSize();
    final temporary = Size(original.width + 1, original.height);
    await setSize(temporary);
    await (wait ?? Future<void>.delayed)(const Duration(milliseconds: 300));
    if (!await isMaximized() && await getSize() == temporary) {
      await setSize(original);
    }
  } catch (_) {}
}
