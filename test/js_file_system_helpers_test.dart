import 'dart:convert';
import 'dart:ffi';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lannexus/data/services/js_script_executor_service.dart';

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

  test(
    'file helpers preserve install paths and encode signed byte patches',
    () async {
      final install = await Directory.systemTemp.createTemp(
        'lannexus-install-',
      );
      addTearDown(() => install.delete(recursive: true));
      final executor = JsScriptExecutorService();
      await executor.executeScriptWithContext(
        '''
        const directory = installPath + '/u/UDATA/6B59DB97DAF9';
        await createFile(directory, 'SaveMeta.xbx', [username]);
        await createHexFile(directory, 'blam.sav', 512, [{
          address: '0',
          data: new Uint8Array([221,142,11,118,128,187,210,9,215,33,195,229,114,146,81,221,66,148,96,244])
        }]);
        await createHexFile(directory, 'array.bin', 4, [{address: 0, data: [0, 128, 255]}]);
        await copyFile(directory, 'array.bin', directory + '/copies', 'array-copy.bin');
        await createHexFile(directory + '/hex.bin', 4, [{address: '0x1', data: '0x80ff'}]);
        await createFolder(directory, 'child');
        await createFolder(directory, 'obsolete');
        await removeFolder(directory, 'obsolete');
        await appendFile(directory, 'SaveMeta.xbx', ['second']);
        for (const bytes of [[256], [-1], [1.5]]) {
          let failed = false;
          try { await createHexFile(directory, 'invalid.bin', 4, [{address: 0, data: bytes}]); }
          catch (error) { failed = true; }
          if (!failed) throw new Error('Invalid patch bytes accepted');
        }
        for (const [base, expected] of [
          ['/', '/child'],
          ['/home/user/', '/home/user/child'],
          ['relative', 'relative/child'],
          ['C:\\\\Games\\\\', 'C:\\\\Games/child'],
          ['\\\\\\\\server\\\\share\\\\', '\\\\\\\\server\\\\share/child']
        ]) {
          if (_joinPath(base, 'child') !== expected) throw new Error('Incorrect join: ' + base);
        }
      ''',
        {'installPath': install.path, 'username': 'Slayer'},
      );

      final directory = '${install.path}/u/UDATA/6B59DB97DAF9';
      expect(
        await File('$directory/SaveMeta.xbx').readAsString(),
        'Slayer\nsecond',
      );
      final bytes = await File('$directory/blam.sav').readAsBytes();
      expect(bytes.length, 512);
      expect(bytes.take(20), [
        221,
        142,
        11,
        118,
        128,
        187,
        210,
        9,
        215,
        33,
        195,
        229,
        114,
        146,
        81,
        221,
        66,
        148,
        96,
        244,
      ]);
      expect(bytes.skip(20), everyElement(0));
      expect(await File('$directory/array.bin').readAsBytes(), [
        0,
        128,
        255,
        0,
      ]);
      expect(await File('$directory/hex.bin').readAsBytes(), [0, 128, 255, 0]);
      expect(
        await File('$directory/copies/array-copy.bin').readAsBytes(),
        [0, 128, 255, 0],
      );
      expect(await Directory('$directory/child').exists(), isTrue);
      expect(await Directory('$directory/obsolete').exists(), isFalse);
      expect(await File('$directory/invalid.bin').exists(), isFalse);
    },
    skip: _quickJsAvailable()
        ? false
        : 'QuickJS native library is not on the library path',
  );

  test(
    'repeated INI updates preserve other settings',
    () async {
      final install = await Directory.systemTemp.createTemp('lannexus-ini-');
      addTearDown(() => install.delete(recursive: true));
      final ini = File('${install.path}/settings.ini');
      const prefix = '\uFEFF[PLAYER]\r\nName=';
      const suffix = '\r\nMain_Color=blue\r\n[NETWORK]\r\nName=LAN\r\n';
      await ini.writeAsString('${prefix}Major$suffix');

      final executor = JsScriptExecutorService();
      for (final name in ['First Player', r'Second $Player', '']) {
        await executor.executeScriptWithContext(
          'await setIniValue(installPath, "settings.ini", "PLAYER", "Name", username);',
          {'installPath': install.path, 'username': name},
        );
        final expectedName = name.isEmpty ? r'Second $Player' : name;
        expect(
          await ini.readAsBytes(),
          utf8.encode('$prefix$expectedName$suffix'),
        );
      }
    },
    skip: _quickJsAvailable()
        ? false
        : 'QuickJS native library is not on the library path',
  );

  test(
    'findSubfolder returns the only folder with the required files',
    () async {
      final install = await Directory.systemTemp.createTemp('lannexus-folders-');
      addTearDown(() => install.delete(recursive: true));
      final parent = '${install.path}/packages';
      final complete = await Directory('$parent/build-a').create(recursive: true);
      final incomplete = await Directory('$parent/build-b').create();
      await File('${complete.path}/build-a.json').create();
      await File('${complete.path}/data.bin').create();
      await File('${incomplete.path}/build-b.json').create();

      final executor = JsScriptExecutorService();
      final context = {'installPath': install.path};
      const lookup = 'await findSubfolder(installPath, "packages", "^build-", ["*.json", "data.bin"])';
      await executor.executeScriptWithContext(
        'if (($lookup) !== "build-a") throw new Error("Wrong folder");',
        context,
      );
      await File('${incomplete.path}/data.bin').create();
      await expectLater(
        executor.executeScriptWithContext('$lookup;', context),
        throwsA(predicate((error) => error.toString().contains('Multiple matching subfolders'))),
      );
    },
    skip: _quickJsAvailable()
        ? false
        : 'QuickJS native library is not on the library path',
  );
}
