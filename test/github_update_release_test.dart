import 'dart:convert';
import 'dart:io';

import 'package:desktop_updater/src/core/release_descriptor.dart';
import 'package:desktop_updater/src/core/release_index.dart';
import 'package:desktop_updater/src/core/release_index_signature_verifier.dart';
import 'package:desktop_updater/src/core/release_signature_verifier.dart';
import 'package:desktop_updater/src/core/update_client.dart';
import 'package:desktop_updater/src/io/update_transport.dart';
import 'package:desktop_updater/src/package/release_packager.dart';
import 'package:desktop_updater/src/package/zip_release_packager.dart';
import 'package:desktop_updater/src/release_cli/sign_command.dart';
import 'package:desktop_updater/src/version_info.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;

import '../scripts/github_update_release.dart';

void main() {
  const repository = 'example/client';
  const tag = 'v1.2.3+10';
  const version = '1.2.3';
  const build = '10';
  const baseUrl = 'https://github.com/$repository/releases/download/$tag';
  final seed = base64Encode(List<int>.generate(32, (index) => index));
  final otherSeed = base64Encode(List<int>.filled(32, 42));
  late Directory temporary;
  late Directory output;
  late File releaseFile;
  late File artifact;
  late Map<String, String> environment;

  List<String> signArguments([String previous = '-']) => [
    'sign',
    output.path,
    repository,
    tag,
    version,
    build,
    previous,
  ];

  Future<Map<String, dynamic>> readJson(File file) async =>
      jsonDecode(await file.readAsString()) as Map<String, dynamic>;

  Future<String> dartExecutable() async {
    final config = File('.dart_tool/package_config.json');
    final packages = (await readJson(config))['packages'] as List;
    final flutter = packages.cast<Map<String, dynamic>>().firstWhere(
      (package) => package['name'] == 'flutter',
    );
    final flutterRoot = config.absolute.uri
        .resolve(flutter['rootUri'] as String)
        .toFilePath();
    return path.normalize(
      path.join(
        flutterRoot,
        '..',
        '..',
        'bin',
        'cache',
        'dart-sdk',
        'bin',
        Platform.isWindows ? 'dart.exe' : 'dart',
      ),
    );
  }

  Future<Map<String, String>> publicKeys() async {
    final defines = File(path.join(temporary.path, 'defines.json'));
    await runGithubUpdateRelease(['key', defines.path], environment);
    final contents = await readJson(defines);
    expect(
      contents['UPDATER_TRUSTED_PUBLIC_KEYS_JSON'],
      contents['UPDATE_TRUSTED_PUBLIC_KEYS_JSON'],
    );
    return Map<String, String>.from(
      jsonDecode(contents['UPDATE_TRUSTED_PUBLIC_KEYS_JSON'] as String) as Map,
    );
  }

  Future<File> previousIndex({
    String previousVersion = '1.2.3',
    int? previousBuild = 9,
    String signingSeed = '',
    String platform = 'windows',
  }) async {
    final index = ReleaseIndex(
      schemaVersion: 3,
      appName: 'LAN-Nexus',
      items: [
        ReleaseIndexItem(
          version: previousVersion,
          buildNumber: previousBuild,
          platform: platform,
          channel: 'stable',
          mandatory: false,
          release: Uri.parse('$baseUrl/release.json'),
        ),
      ],
    );
    final signed = await ReleaseIndexSigner().signIndex(
      index: index,
      publicKeyId: 'stable-2026',
      privateKeyBase64: signingSeed.isEmpty ? seed : signingSeed,
    );
    final file = File(path.join(temporary.path, 'previous.json'));
    await file.writeAsString(jsonEncode(signed.toJson()));
    return file;
  }

  setUp(() async {
    temporary = await Directory.systemTemp.createTemp('github-update-test-');
    final input = await Directory(path.join(temporary.path, 'input')).create();
    await File(path.join(input.path, 'LAN-Nexus.exe')).writeAsString('fixture');
    output = Directory(path.join(temporary.path, 'output'));
    final result = await const ZipReleasePackager().package(
      ReleasePackageRequest(
        input: input,
        outputDirectory: output,
        packageId: 'online.lan-nexus',
        appName: 'LAN-Nexus',
        version: version,
        buildNumber: int.parse(build),
        platform: 'windows',
        channel: 'stable',
        artifactUrl: Uri.parse('$baseUrl/LAN-Nexus-$version-windows.zip'),
        installStrategy: 'wholeDirectoryReplace',
      ),
    );
    releaseFile = result.releaseFile;
    artifact = result.artifact;
    environment = {'UPDATE_SIGNING_KEY': seed};
  });

  tearDown(() async => temporary.delete(recursive: true));

  test('packages, signs and verifies a release and index', () async {
    final keys = await publicKeys();
    expect(keys.keys, ['stable-2026']);
    final previous = await previousIndex();
    await runGithubUpdateRelease(signArguments(previous.path), environment);
    final descriptor = ReleaseDescriptor.fromJson(await readJson(releaseFile));
    final index = ReleaseIndex.fromJson(
      await readJson(File(path.join(output.path, 'app-archive.json'))),
    );
    expect(
      await Ed25519ReleaseSignatureVerifier(keys).verify(descriptor),
      isTrue,
    );
    expect(
      await Ed25519ReleaseIndexSignatureVerifier(keys).verify(index),
      isTrue,
    );
    expect(index.items, hasLength(1));
    expect(index.items.single.release.toString(), '$baseUrl/release.json');
    expect(index.items.single.version, version);
    expect(index.items.single.buildNumber, 10);
  });

  test('signs a combined Windows and Linux release index', () async {
    final keys = await publicKeys();
    final linuxInput = await Directory(path.join(temporary.path, 'linux-input'))
        .create();
    await File(path.join(linuxInput.path, 'LanNexus'))
        .writeAsString('linux fixture');
    final linuxOutput = Directory(path.join(temporary.path, 'linux-output'));
    final linuxRelease = await const ZipReleasePackager().package(
      ReleasePackageRequest(
        input: linuxInput,
        outputDirectory: linuxOutput,
        packageId: 'online.lan-nexus',
        appName: 'LAN-Nexus',
        version: version,
        buildNumber: int.parse(build),
        platform: 'linux',
        channel: 'stable',
        artifactUrl: Uri.parse('$baseUrl/LAN-Nexus-$version-linux.zip'),
        installStrategy: 'wholeDirectoryReplace',
      ),
    );

    final previous = await previousIndex(platform: 'linux', previousBuild: 10);
    await expectLater(
      runGithubUpdateRelease([
        ...signArguments(previous.path),
        linuxOutput.path,
      ], environment),
      throwsFormatException,
    );
    final originalLinux = await readJson(linuxRelease.releaseFile);
    await linuxRelease.releaseFile.writeAsString(
      jsonEncode({...originalLinux, 'platform': 'windows'}),
    );
    await expectLater(
      runGithubUpdateRelease([
        ...signArguments(),
        linuxOutput.path,
      ], environment),
      throwsFormatException,
    );
    expect((await readJson(releaseFile))['signature'], isNull);
    expect(
      await File(path.join(output.path, 'app-archive.json')).exists(),
      isFalse,
    );
    await linuxRelease.releaseFile.writeAsString(jsonEncode(originalLinux));

    await runGithubUpdateRelease([
      ...signArguments(),
      linuxOutput.path,
    ], environment);

    final index = ReleaseIndex.fromJson(
      await readJson(File(path.join(output.path, 'app-archive.json'))),
    );
    expect(
      await Ed25519ReleaseIndexSignatureVerifier(keys).verify(index),
      isTrue,
    );
    expect(index.items.map((item) => item.platform), ['windows', 'linux']);
    expect(index.items.last.release.toString(), '$baseUrl/release-linux.json');
    expect(index.items.first.freshInstall, isNull);
    expect(
      index.items.last.freshInstall?.downloadUrl.toString(),
      '$baseUrl/LANexus-$version-x86_64.AppImage',
    );
    final linuxDescriptor = ReleaseDescriptor.fromJson(
      await readJson(linuxRelease.releaseFile),
    );
    expect(
      await Ed25519ReleaseSignatureVerifier(keys).verify(linuxDescriptor),
      isTrue,
    );
    final indexFile = File(path.join(output.path, 'app-archive.json'));
    final transport = _FixtureTransport({
      '$baseUrl/app-archive.json': indexFile,
      '$baseUrl/release.json': releaseFile,
      '$baseUrl/release-linux.json': linuxRelease.releaseFile,
    });
    for (final platform in ['windows', 'linux']) {
      final result = await UpdateClient(
        appArchiveUrl: Uri.parse('$baseUrl/app-archive.json'),
        currentVersion: DesktopVersionInfo.parse('1.2.2+9'),
        expectedPackageId: 'online.lan-nexus',
        trustedReleasePublicKeys: keys,
        platform: platform,
        transport: transport,
      ).checkForUpdate();
      expect(result?.descriptor.platform, platform);
      expect(result?.item.freshInstall != null, platform == 'linux');
    }
  });

  test('rejects invalid prior signatures without modifying release', () async {
    final previous = await previousIndex(signingSeed: otherSeed);
    final original = await releaseFile.readAsString();
    await expectLater(
      runGithubUpdateRelease(signArguments(previous.path), environment),
      throwsFormatException,
    );
    expect(await releaseFile.readAsString(), original);
    expect(
      await File(path.join(output.path, 'app-archive.json')).exists(),
      isFalse,
    );
    await expectLater(
      runGithubUpdateRelease(
        signArguments('${previous.path}.missing'),
        environment,
      ),
      throwsA(isA<FileSystemException>()),
    );
  });

  test(
    'CLI reports safe validation failures without exposing the key',
    () async {
      final previous = await previousIndex(signingSeed: otherSeed);
      final result = await Process.run(
        await dartExecutable(),
        [
          'run',
          'scripts/github_update_release.dart',
          ...signArguments(previous.path),
        ],
        environment: {'UPDATE_SIGNING_KEY': seed},
      );
      expect(result.exitCode, isNot(0));
      expect(result.stderr, contains('Invalid previous index signature.'));
      expect('${result.stdout}${result.stderr}', isNot(contains(seed)));
      expect('${result.stdout}${result.stderr}', isNot(contains(otherSeed)));
    },
  );

  test('rejects rollback and malformed previous versions', () async {
    for (final (priorVersion, priorBuild) in [
      ('1.2.3', 10),
      ('1.2.3', 11),
      ('1.2.4', 1),
      ('1.2.3', null),
      ('1.2.3+4', 2),
      ('01.2.3', 2),
      ('not-semver', 2),
    ]) {
      final previous = await previousIndex(
        previousVersion: priorVersion,
        previousBuild: priorBuild,
      );
      await expectLater(
        runGithubUpdateRelease(signArguments(previous.path), environment),
        throwsA(anything),
        reason: '$priorVersion+$priorBuild',
      );
    }
  });

  test(
    'orders semver prereleases and numeric build numbers correctly',
    () async {
      for (final (priorVersion, priorBuild) in [
        ('1.2.3', 9),
        ('1.2.3-rc.10', 100),
        ('1.2.2', 100),
      ]) {
        final previous = await previousIndex(
          previousVersion: priorVersion,
          previousBuild: priorBuild,
        );
        await runGithubUpdateRelease(signArguments(previous.path), environment);
      }
    },
  );

  test('rejects modified release metadata and artifact bytes', () async {
    final original = await readJson(releaseFile);
    final variations = <Map<String, dynamic>>[
      {...original, 'packageId': 'other'},
      {...original, 'packageId': ' online.lan-nexus '},
      {...original, 'platform': 'linux'},
      {...original, 'version': '1.2.4'},
      {...original, 'buildNumber': 11},
      {...original, 'channel': 'beta'},
      {
        ...original,
        'install': {'strategy': 'replace'},
      },
      {...original}..remove('channel'),
      {
        ...original,
        'artifact': {...original['artifact'] as Map, 'kind': 'exe'},
      },
      {
        ...original,
        'artifact': {
          ...original['artifact'] as Map,
          'url': '$baseUrl/other.zip',
        },
      },
      {
        ...original,
        'artifact': {
          ...original['artifact'] as Map,
          'url':
              'https://GITHUB.COM/$repository/releases/download/$tag/LAN-Nexus-$version-windows.zip',
        },
      },
      {
        ...original,
        'artifact': {...original['artifact'] as Map, 'sha256': '0' * 64},
      },
      {
        ...original,
        'artifact': {...original['artifact'] as Map, 'length': 1},
      },
      {...original, 'schemaVersion': 0},
    ];
    for (final variation in variations) {
      await releaseFile.writeAsString(jsonEncode(variation));
      await expectLater(
        runGithubUpdateRelease(signArguments(), environment),
        throwsA(anything),
      );
    }
    await releaseFile.writeAsString(jsonEncode(original));
    final bytes = await artifact.readAsBytes();
    bytes[0] ^= 1;
    await artifact.writeAsBytes(bytes);
    await expectLater(
      runGithubUpdateRelease(signArguments(), environment),
      throwsFormatException,
    );
  });

  test('key mode supports a custom id and never prints the seed', () async {
    final defines = File(path.join(temporary.path, 'cli-defines.json'));
    final result = await Process.run(
      await dartExecutable(),
      ['run', 'scripts/github_update_release.dart', 'key', defines.path],
      environment: {
        'UPDATE_SIGNING_KEY': seed,
        'UPDATE_SIGNING_KEY_ID': 'custom',
      },
    );
    expect(result.exitCode, 0, reason: '${result.stderr}');
    expect('${result.stdout}${result.stderr}', isNot(contains(seed)));
    final contents = await readJson(defines);
    final keys = jsonDecode(
      contents['UPDATE_TRUSTED_PUBLIC_KEYS_JSON'] as String,
    ) as Map;
    expect(
      contents['UPDATER_TRUSTED_PUBLIC_KEYS_JSON'],
      contents['UPDATE_TRUSTED_PUBLIC_KEYS_JSON'],
    );
    expect(keys.keys, ['custom']);
    expect(await defines.readAsString(), isNot(contains(seed)));
  });

  test('missing or malformed seed fails without leaking input', () async {
    final defines = File(path.join(temporary.path, 'missing.json'));
    for (final value in ['', 'not-base64-secret']) {
      final result = await Process.run(
        await dartExecutable(),
        ['run', 'scripts/github_update_release.dart', 'key', defines.path],
        environment: {'UPDATE_SIGNING_KEY': value},
      );
      expect(result.exitCode, isNot(0));
      if (value.isNotEmpty) {
        expect('${result.stdout}${result.stderr}', isNot(contains(value)));
      }
      expect(await defines.exists(), isFalse);
    }
  });
}

class _FixtureTransport implements UpdateTransport {
  _FixtureTransport(this.files);

  final Map<String, File> files;

  @override
  Future<void> download(
    Uri source,
    File destination, {
    void Function(int receivedBytes, int? totalBytes)? onProgress,
    Duration? timeout,
  }) async {
    final file = files[source.toString()];
    if (file == null) throw StateError('Unexpected URL: $source');
    await file.copy(destination.path);
  }
}
