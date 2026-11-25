import 'dart:ffi';
import 'dart:io';

import 'package:crypto/crypto.dart';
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

  test('BigInt handler preserves precision and validates inputs', () {
    final runtime = _FakeRuntime();
    registerGameHandlers(
      JsBridgeHandlerContext(runtime: runtime, callbacks: {}),
    );
    final calculate = runtime.handlers['bigInt']!;
    expect(calculate({'operation': 'convert', 'left': '+00123'}), '123');
    expect(
      calculate({'operation': 'convert', 'left': '0xffffffffffff'}),
      '281474976710655',
    );
    expect(
      calculate({'operation': 'asUintN', 'left': '-1', 'bits': 64}),
      '18446744073709551615',
    );
    expect(calculate({'operation': 'asUintN', 'left': '-1', 'bits': 0}), '0');
    expect(
      calculate({
        'operation': 'multiply',
        'left': '18446744073709551615',
        'right': '2',
      }),
      '36893488147419103230',
    );
    expect(
      calculate({'operation': 'remainder', 'left': '-5', 'right': '2'}),
      '-1',
    );
    expect(
      calculate({'operation': 'divide', 'left': '-5', 'right': '2'}),
      '-2',
    );
    expect(
      calculate({'operation': 'and', 'left': '-1', 'right': '255'}),
      '255',
    );
    expect(calculate({'operation': 'or', 'left': '8', 'right': '1'}), '9');
    expect(
      calculate({'operation': 'subtract', 'left': '1', 'right': '2'}),
      '-1',
    );
    expect(calculate({'operation': 'add', 'left': '1', 'right': '2'}), '3');
    expect(
      calculate({
        'operation': 'toString',
        'left': '281474976710655',
        'radix': 16,
      }),
      'ffffffffffff',
    );
    expect(
      calculate({'operation': 'toString', 'left': '1', 'radix': 1}),
      startsWith('error:'),
    );
    expect(
      calculate({'operation': 'asUintN', 'left': '1', 'bits': -1}),
      startsWith('error:'),
    );
    expect(
      calculate({'operation': 'asUintN', 'left': '1', 'bits': 65537}),
      startsWith('error:'),
    );
    expect(
      calculate({'operation': 'convert', 'left': 'NaN'}),
      startsWith('error:'),
    );
    expect(
      calculate({'operation': 'divide', 'left': '1', 'right': '0'}),
      startsWith('error:'),
    );
  });

  test(
    'server BigInt expressions produce the expected profile hash',
    () async {
      final executor = JsScriptExecutorService();
      await executor.executeScriptWithContext(
        '''
        let dirHash = BigInt("1469598103934665603");
        for (let INDEX = 0; INDEX < username.length; INDEX++) {
          dirHash = BigInt.asUintN(64, ((dirHash ^ BigInt(username.charCodeAt(INDEX))) * BigInt("1099511628211")));
        }
        const folderName = (dirHash & BigInt("0xffffffffffff")).toString(16).toUpperCase().padStart(12, "0");
        if (folderName !== 'FBE4671057F5') throw new Error('Incorrect server hash: ' + folderName);
        if ((12345678901234567890n + 10n).toString() !== '12345678901234567900') throw new Error('Incorrect BigInt literal');
      ''',
        {'username': 'Slayer'},
      );
    },
    skip: _quickJsAvailable()
        ? false
        : 'QuickJS native library is not on the library path',
  );

  test(
    'BigInt helpers calculate synchronously through the JS bridge',
    () async {
      final executor = JsScriptExecutorService();
      await executor.executeScriptWithContext('''
      const code = bigInt('A'.charCodeAt(0));
      if (code !== '65') throw new Error('Incorrect character code: ' + code);
      if (bigInt('\\uD83D\\uDE00'.charCodeAt(0)) !== '55357') throw new Error('Incorrect UTF-16 code unit');
      const value = bigIntAsUintN(64, bigIntOp('multiply', '-1', '2'));
      if (value !== '18446744073709551614') throw new Error('Incorrect result: ' + value);
      if (bigIntOp('xor', '18446744073709551615', code) !== '18446744073709551550') {
        throw new Error('Incorrect xor result');
      }
      if (bigIntToString('281474976710655', 16) !== 'ffffffffffff') throw new Error('Incorrect radix formatting');
      let hash = DartBigInt('1469598103934665603');
      for (const code of [83, 108, 97, 121, 101, 114]) {
        hash = DartBigInt.asUintN(64, hash.xor(DartBigInt(code)).multiply('1099511628211'));
      }
      if (hash.and('0xffffffffffff').toString(16).toUpperCase().padStart(12, '0') !== 'FBE4671057F5') {
        throw new Error('Incorrect DartBigInt hash');
      }
      if (String(DartBigInt('-123')) !== '-123') throw new Error('Incorrect string conversion');
      if (DartBigInt.asUintN(64, '-1').toString() !== '18446744073709551615') throw new Error('Incorrect unsigned conversion');
      if (DartBigInt(7).add(3).subtract(1).divide(3).remainder(2).or(8).toString() !== '9') throw new Error('Incorrect arithmetic');
      if (typeof BigInt === 'undefined') throw new Error('BigInt constructor missing');
      if (BigInt === DartBigInt && BigInt('0xffffffffffff').toString(16) !== 'ffffffffffff') throw new Error('Incorrect BigInt fallback');
      let constructionFailed = false;
      try { new DartBigInt(1); } catch (error) { constructionFailed = true; }
      if (!constructionFailed) throw new Error('Construction should fail');
      for (const operation of [() => hash ^ 1, () => hash * 2, () => hash + '']) {
        let failed = false;
        try { operation(); } catch (error) { failed = true; }
        if (!failed) throw new Error('Unsafe operator was accepted');
      }
      if (sha1Hex('616263') !== 'a9993e364706816aba3e25717850c26c9cd0d89d') throw new Error('Incorrect SHA-1 digest');
      const digestInput = new Uint8Array([0, 97, 98, 99, 0]);
      const digest = await crypto.subtle.digest('SHA-1', digestInput.subarray(1, 4));
      const digestHex = Array.from(new Uint8Array(digest), byte => byte.toString(16).padStart(2, '0')).join('');
      if (!(digest instanceof ArrayBuffer) || digestHex !== 'a9993e364706816aba3e25717850c26c9cd0d89d') {
        throw new Error('Incorrect Web Crypto SHA-1 digest');
      }
      const emptyDigest = await crypto.subtle.digest({name: 'SHA-1'}, new ArrayBuffer(0));
      const emptyHex = Array.from(new Uint8Array(emptyDigest), byte => byte.toString(16).padStart(2, '0')).join('');
      if (emptyHex !== 'da39a3ee5e6b4b0d3255bfef95601890afd80709') throw new Error('Incorrect empty digest');
      for (const [algorithm, input] of [['SHA-256', new Uint8Array(0)], ['SHA-1', 'abc']]) {
        let failed = false;
        try { await crypto.subtle.digest(algorithm, input); } catch (error) { failed = true; }
        if (!failed) throw new Error('Invalid digest input was accepted');
      }
      let invalidHexFailed = false;
      try { sha1Hex('abc'); } catch (error) { invalidHexFailed = true; }
      if (!invalidHexFailed) throw new Error('Invalid hex was accepted');
      for (const invalid of [NaN, 1.5, Number.MAX_SAFE_INTEGER + 1]) {
        let failed = false;
        try { bigInt(invalid); } catch (error) { failed = true; }
        if (!failed) throw new Error('Invalid BigInt value was accepted');
      }
      for (const bits of [-1, 1.5, 65537]) {
        let failed = false;
        try { bigIntAsUintN(bits, 1); } catch (error) { failed = true; }
        if (!failed) throw new Error('Invalid bit width was accepted');
      }
    ''', {});
    },
    skip: _quickJsAvailable()
        ? false
        : 'QuickJS native library is not on the library path',
  );

  test(
    'profile script creates the expected files and SHA-1 signature',
    () async {
      final install = await Directory.systemTemp.createTemp(
        'lannexus-profile-',
      );
      addTearDown(() => install.delete(recursive: true));
      final executor = JsScriptExecutorService();
      var launched = false;
      executor.registerCallback('run', (args) async {
        launched = true;
      });
      await executor.executeScriptWithContext(
        '''
        ((text) => { if (typeof text !== "string" || text.length < 1 || text.length > 11) throw new Error("Text length must be between 1 and 11 UTF-16 code units"); })(username);
        let profileType = `player`;
        let dirHash = BigInt("1469598103934665603");
        for (let INDEX = 0; INDEX < username.length; INDEX++) {
          dirHash = BigInt.asUintN(64, ((dirHash ^ BigInt(username.charCodeAt(INDEX))) * BigInt("1099511628211")));
        }
        let folderName = (dirHash & BigInt("0xffffffffffff")).toString(16).toUpperCase().padStart(12, "0");
        let nameHex = toUtf16LE(username);
        let profileData = `\${nameHex.padEnd(48, `0`)}\${profileType === `variant` ? `020000000000000003000000000000000000000000000000000000002c010000000000000000803f0f000000000000000200000000000000000000000000000000000000000000000000000001000000` : `ffff00000000000000000000000000000000030000000000`}`;
        let signature = await (async (prefix, data) => {
          const toBytes = (hex) => Uint8Array.from(hex.match(/../g) || [], (byte) => parseInt(byte, 16));
          prefix = toBytes(prefix);
          data = toBytes(data);
          const combined = new Uint8Array(prefix.length + data.length);
          combined.set(prefix);
          combined.set(data, prefix.length);
          const digest = new Uint8Array(await globalThis.crypto.subtle.digest('SHA-1', combined));
          return Array.from(digest, (byte) => byte.toString(16).padStart(2, '0')).join('');
        })(`68616c6f2d6c696e757820636f6e74656e74207369676e617475726500`, profileData);
        await createFolder(`\${installPath}/u/UDATA`, folderName);
        let profilePath = `\${installPath}/u/UDATA/\${folderName}`;
        await createHexFile(profilePath, `SaveMeta.xbx`, nameHex.length / 2, [{address: `0`, data: nameHex}]);
        await createHexFile(profilePath, profileType === `variant` ? `blam.lst` : `blam.sav`, 512, [{address: `0`, data: profileData}, {address: profileType === `variant` ? `104` : `48`, data: signature}]);
        await run(executable, {});
      ''',
        {
          'username': 'Slayer',
          'installPath': install.path,
          'executable': 'game',
        },
      );

      var hash = BigInt.parse('1469598103934665603');
      for (final code in 'Slayer'.codeUnits) {
        hash = ((hash ^ BigInt.from(code)) * BigInt.parse('1099511628211'))
            .toUnsigned(64);
      }
      final folder = hash
          .toUnsigned(48)
          .toRadixString(16)
          .toUpperCase()
          .padLeft(12, '0');
      final path = '${install.path}/u/UDATA/$folder';
      final nameBytes = 'Slayer'.codeUnits.expand((code) => [code, 0]).toList();
      expect(await File('$path/SaveMeta.xbx').readAsBytes(), nameBytes);
      final data = [
        ...nameBytes,
        ...List<int>.filled(24 - nameBytes.length, 0),
        255,
        255,
        ...List<int>.filled(16, 0),
        3,
        ...List<int>.filled(5, 0),
      ];
      final signature = sha1.convert([
        ...'halo-linux content signature'.codeUnits,
        0,
        ...data,
      ]).bytes;
      final save = await File('$path/blam.sav').readAsBytes();
      expect(save.length, 512);
      expect(save.take(48), data);
      expect(save.skip(48).take(20), signature);
      expect(launched, isTrue);
    },
    skip: _quickJsAvailable()
        ? false
        : 'QuickJS native library is not on the library path',
  );
}
