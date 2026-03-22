import 'dart:io';
import 'dart:typed_data';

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

  Future<void> stop() async {
    if (!Platform.isWindows) return;

    await _channel.invokeMethod<void>('stop');
  }
}
