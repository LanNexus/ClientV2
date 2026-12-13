import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:cryptography_plus/cryptography_plus.dart';
import 'package:desktop_updater/src/core/release_descriptor.dart';
import 'package:desktop_updater/src/core/release_index.dart';
import 'package:desktop_updater/src/core/release_index_signature_verifier.dart';
import 'package:desktop_updater/src/release_cli/sign_command.dart';
import 'package:path/path.dart' as path;
import 'package:pub_semver/pub_semver.dart';

Future<void> main(List<String> args) async {
  try {
    await runGithubUpdateRelease(args, Platform.environment);
  } on ReleaseValidationException catch (error) {
    stderr.writeln('Release operation failed: ${error.message}');
    exitCode = 1;
  } on Object {
    stderr.writeln(
      'Release operation failed. Check arguments, signing key, and release metadata.',
    );
    exitCode = 1;
  }
}

class ReleaseValidationException extends FormatException {
  const ReleaseValidationException(super.message);
}

Future<void> runGithubUpdateRelease(
  List<String> args,
  Map<String, String> environment,
) async {
  if (args.isEmpty ||
      (args.first == 'key' && args.length != 2) ||
      (args.first == 'sign' && args.length != 7 && args.length != 8) ||
      (args.first != 'key' && args.first != 'sign')) {
    throw const ReleaseValidationException('Invalid arguments.');
  }
  final seedValue = environment['UPDATE_SIGNING_KEY'];
  if (seedValue == null || seedValue.isEmpty) {
    throw const ReleaseValidationException('Missing signing key.');
  }
  final seed = base64Decode(seedValue);
  if (seed.length != 32) {
    throw const ReleaseValidationException('Invalid signing key.');
  }
  final keyId = (environment['UPDATE_SIGNING_KEY_ID'] ?? 'stable-2026').trim();
  if (keyId.isEmpty) throw const ReleaseValidationException('Invalid key id.');
  final keyPair = await Ed25519().newKeyPairFromSeed(seed);
  final publicKey = await keyPair.extractPublicKey();
  final keys = <String, String>{keyId: base64Encode(publicKey.bytes)};

  if (args.first == 'key') {
    await File(args[1]).writeAsString(
      '${const JsonEncoder.withIndent('  ').convert({'UPDATE_TRUSTED_PUBLIC_KEYS_JSON': jsonEncode(keys), 'UPDATER_TRUSTED_PUBLIC_KEYS_JSON': jsonEncode(keys)})}\n',
    );
    return;
  }

  final outputDirectory = Directory(args[1]);
  final repository = args[2];
  final tag = args[3];
  final version = args[4];
  final buildText = args[5];
  if (!RegExp(r'^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$').hasMatch(repository) ||
      repository.split('/').any((part) => part == '.' || part == '..') ||
      !RegExp(r'^[A-Za-z0-9_.+-]+(?:/[A-Za-z0-9_.+-]+)*$').hasMatch(tag) ||
      tag.split('/').any((part) => part == '.' || part == '..') ||
      !RegExp(r'^(0|[1-9][0-9]*)$').hasMatch(buildText)) {
    throw const ReleaseValidationException('Invalid release arguments.');
  }
  final build = int.parse(buildText);
  final parsedVersion = Version.parse('$version+$build');
  if (version.contains('+') ||
      parsedVersion.canonicalizedVersion != '$version+$build') {
    throw const ReleaseValidationException('Invalid version.');
  }
  final precedenceVersion = Version.parse(version);

  if (args[6] != '-') {
    final previousJson = jsonDecode(await File(args[6]).readAsString());
    if (previousJson is! Map<String, dynamic>) {
      throw const ReleaseValidationException('Invalid previous index.');
    }
    final previous = ReleaseIndex.fromJson(previousJson);
    if (!await Ed25519ReleaseIndexSignatureVerifier(keys).verify(previous)) {
      throw const ReleaseValidationException(
        'Invalid previous index signature.',
      );
    }
    final platforms = {'windows', if (args.length == 8) 'linux'};
    for (final item in previous.items.where(
      (item) => platforms.contains(item.platform),
    )) {
      if (item.buildNumber == null ||
          item.buildNumber! < 0 ||
          item.version.contains('+')) {
        throw const ReleaseValidationException('Invalid previous version.');
      }
      final previousVersion = Version.parse(item.version);
      if (previousVersion.canonicalizedVersion != item.version) {
        throw const ReleaseValidationException('Invalid previous version.');
      }
      final comparison = precedenceVersion.compareTo(previousVersion);
      if (comparison < 0 || (comparison == 0 && build <= item.buildNumber!)) {
        throw const ReleaseValidationException('Release would roll back.');
      }
    }
  }

  final baseUrl = 'https://github.com/$repository/releases/download/$tag';
  final releaseFiles = <File>[];
  final items = <ReleaseIndexItem>[];
  String? appName;
  for (final (platform, directory) in [
    ('windows', outputDirectory),
    if (args.length == 8) ('linux', Directory(args[7])),
  ]) {
    final releaseFile = File(path.join(directory.path, 'release.json'));
    final releaseJson = jsonDecode(await releaseFile.readAsString());
    if (releaseJson is! Map<String, dynamic>) {
      throw const ReleaseValidationException('Invalid release descriptor.');
    }
    final descriptor = ReleaseDescriptor.fromJson(releaseJson);
    final artifactName = 'LAN-Nexus-$version-$platform.zip';
    final expectedUrl = '$baseUrl/$artifactName';
    final artifactJson = releaseJson['artifact'];
    if (releaseJson['packageId'] != 'online.lan-nexus' ||
        releaseJson['appName'] != 'LAN-Nexus' ||
        releaseJson['platform'] != platform ||
        releaseJson['version'] != version ||
        releaseJson['buildNumber'] != build ||
        releaseJson['channel'] != 'stable' ||
        artifactJson is! Map ||
        artifactJson['url'] != expectedUrl ||
        descriptor.artifact.kind != 'zip' ||
        descriptor.install.strategy != 'wholeDirectoryReplace' ||
        descriptor.artifact.url.toString() != expectedUrl) {
      throw const ReleaseValidationException('Release metadata mismatch.');
    }
    final artifact = File(path.join(directory.path, artifactName));
    if (await artifact.length() != descriptor.artifact.length ||
        (await sha256.bind(artifact.openRead()).first).toString() !=
            descriptor.artifact.sha256) {
      throw const ReleaseValidationException('Release artifact mismatch.');
    }
    appName ??= descriptor.appName;
    releaseFiles.add(releaseFile);
    items.add(
      ReleaseIndexItem(
        version: version,
        buildNumber: build,
        platform: platform,
        channel: 'stable',
        mandatory: false,
        release: Uri.parse(
          '$baseUrl/${platform == 'linux' ? 'release-linux.json' : 'release.json'}',
        ),
        freshInstall: platform == 'linux'
            ? ReleaseFreshInstall(
                downloadUrl: Uri.parse(
                  '$baseUrl/LANexus-$version-x86_64.AppImage',
                ),
                message: 'Download the latest AppImage to update.',
              )
            : null,
      ),
    );
  }
  final index = ReleaseIndex(schemaVersion: 3, appName: appName!, items: items);
  final signedIndex = await ReleaseIndexSigner().signIndex(
    index: index,
    publicKeyId: keyId,
    privateKeyBase64: seedValue,
  );
  for (final releaseFile in releaseFiles) {
    await ReleaseDescriptorSigner().sign(
      releaseFile: releaseFile,
      publicKeyId: keyId,
      privateKeyBase64: seedValue,
    );
  }
  await File(path.join(outputDirectory.path, 'app-archive.json')).writeAsString(
    '${const JsonEncoder.withIndent('  ').convert(signedIndex.toJson())}\n',
  );
}
