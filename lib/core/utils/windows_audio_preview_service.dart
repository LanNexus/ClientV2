import 'dart:io';

import 'package:flutter/services.dart';

class WindowsAudioPreviewService {
  static const MethodChannel _channel = MethodChannel('com.lannexus.app/windows_audio');

  Future<bool> startLoop({
    required Uint8List wavBytes,
    required String? deviceId,
    String? deviceLabel,
    required double volume,
  }) async {
    if (!Platform.isWindows) return false;

    final ok = await _channel.invokeMethod<bool>('startLoop', <String, Object?>{
      'wav': wavBytes,
      'deviceId': deviceId,
      'deviceLabel': deviceLabel,
      'volume': volume,
    });

    return ok ?? false;
  }

  Future<void> setVolume(double volume) async {
    if (!Platform.isWindows) return;

    await _channel.invokeMethod<void>('setVolume', <String, Object?>{'volume': volume});
  }

  /// Best-effort: sets the current process' Windows audio-session volume.
  ///
  /// This is used to apply the app's speaker volume setting to audio paths
  /// that don't expose a per-stream volume control (e.g. WebRTC call audio).
  ///
  /// Returns true if at least one session was updated.
  Future<bool> setAppVolume(double volume) async {
    if (!Platform.isWindows) return false;

    final ok = await _channel.invokeMethod<bool>('setAppVolume', <String, Object?>{'volume': volume});
    return ok ?? false;
  }

  Future<void> stop() async {
    if (!Platform.isWindows) return;

    await _channel.invokeMethod<void>('stop');
  }
}
