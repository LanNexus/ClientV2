import 'dart:ffi';
import 'dart:io';

import 'package:quickjs_engine/quickjs_engine.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lannexus/data/services/handlers/js_game_handlers.dart';
import 'package:lannexus/data/services/js_bridge_handler_context.dart';
import 'package:lannexus/data/services/js_script_executor_service.dart';

class _FakeRuntime implements JavascriptRuntime {
  final handlers = <String, dynamic Function(dynamic)>{};

  @override
  dynamic onMessage(String channelName, dynamic Function(dynamic) handler) {
    handlers[channelName] = handler;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

bool _quickJsAvailable() {
  if (!Platform.isLinux) return true;
  try {
    DynamicLibrary.open('libquickjs_c_bridge_plugin.so');
    return true;
  } on ArgumentError {
    return false;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('signBytes handler validates and signs hex input', () {
    final runtime = _FakeRuntime();
    registerGameHandlers(
      JsBridgeHandlerContext(runtime: runtime, callbacks: {}),
    );
    final sign = runtime.handlers['signBytes']!;
    expect(
      sign({
        'algorithm': 'hmac-sha1',
        'keyHex': '0b' * 20,
        'hex': '4869205468657265',
      }),
      'b617318655057264e28bc0b6fb378c8ef146be00',
    );
    expect(
      sign({'algorithm': 'HMAC-SHA1', 'keyHex': '', 'hex': ''}),
      'fbdb1d1b18aa6c08324b7d64b71fb76370690e1d',
    );
    expect(
      sign({'algorithm': 'SHA1', 'keyHex': '00', 'hex': ''}),
      startsWith('error:'),
    );
    expect(
      sign({'algorithm': 'HMAC-SHA1', 'keyHex': 'xyz', 'hex': ''}),
      startsWith('error:'),
    );
    expect(
      sign({'algorithm': 'HMAC-SHA1', 'keyHex': '00', 'hex': '0'}),
      startsWith('error:'),
    );
  });

  test(
    'signBytes returns an HMAC-SHA1 signature through the JS bridge',
    () async {
      final executor = JsScriptExecutorService();
      await executor.executeScriptWithContext('''
        const buffer = new Uint8Array([0xff, 0x48, 0x69, 0x20, 0x54, 0x68, 0x65, 0x72, 0x65, 0xff]);
        const signature = await signBytes(buffer.subarray(1, 9), {
          algorithm: 'HMAC-SHA1', keyHex: '0b'.repeat(20)
        });
        const hex = Array.from(signature, byte => byte.toString(16).padStart(2, '0')).join('');
        if (!(signature instanceof Uint8Array) || hex !== 'b617318655057264e28bc0b6fb378c8ef146be00') {
          throw new Error('Incorrect HMAC-SHA1 signature: ' + hex);
        }
        for (const options of [
          { algorithm: 'SHA256', keyHex: '00' },
          { algorithm: 'HMAC-SHA1', keyHex: '0x00' },
          { algorithm: 'HMAC-SHA1', keyHex: '0' }
        ]) {
          let failed = false;
          try { await signBytes([], options); } catch (error) { failed = true; }
          if (!failed) throw new Error('Invalid signing options were accepted');
        }
        for (const bytes of [[256], [-1], [1.5], 'bytes']) {
          let failed = false;
          try { await signBytes(bytes, { algorithm: 'HMAC-SHA1', keyHex: '00' }); }
          catch (error) { failed = true; }
          if (!failed) throw new Error('Invalid bytes were accepted');
        }
      ''', {});
    },
    skip: _quickJsAvailable()
        ? false
        : 'QuickJS native library is not on the library path',
  );
}
