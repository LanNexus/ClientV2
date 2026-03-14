// ignore_for_file: avoid_print
import 'dart:convert';
import 'dart:io';

import 'package:cryptography_plus/cryptography_plus.dart';
import 'package:path/path.dart' as p;

const _cloudBase = 'https://deploy.lannexus.cloud';

/// Signs the hashes.json for a given platform, producing hashes.json.sig,
/// and upserts the entry for this version+platform in app-archive.json.
///
/// Usage:  dart run scripts/sign_release.dart <platform>
/// Example: dart run scripts/sign_release.dart windows
///
/// The private key is read from:
///   1. Environment variable UPDATE_SIGNING_KEY (base64 seed, 32 bytes) — used in CI
///   2. File .update_private_key (raw bytes) — used locally
///
/// Run `dart run scripts/generate_update_keypair.dart` first to create the keypair.
void main(List<String> args) async {
  if (args.isEmpty) {
    print('Usage: dart run scripts/sign_release.dart <platform>');
    print('  platform: windows | macos | linux');
    exit(1);
  }

  final platform = args[0];
  if (!['windows', 'macos', 'linux'].contains(platform)) {
    print('Unknown platform "$platform". Use: windows | macos | linux');
    exit(1);
  }

  final seedBytes = _loadPrivateKey();
  final (hashesFile, version, buildNumber) = _findHashesFile(platform);
  final hashesBytes = await hashesFile.readAsBytes();

  // Sign hashes.json
  final algorithm = Ed25519();
  final keyPair = await algorithm.newKeyPairFromSeed(seedBytes);
  final sig = await algorithm.sign(hashesBytes, keyPair: keyPair);

  final sigFile = File(p.join(hashesFile.parent.path, 'hashes.json.sig'));
  await sigFile.writeAsString(base64.encode(sig.bytes));

  print('Signed:    ${hashesFile.path}');
  print('Signature: ${sigFile.path}');

  // Update app-archive.json
  _upsertAppArchive(version: version, buildNumber: buildNumber, platform: platform);
}

void _upsertAppArchive({required String version, required String buildNumber, required String platform}) {
  final archiveFile = File('app-archive.json');
  Map<String, dynamic> archive;

  if (archiveFile.existsSync()) {
    archive = jsonDecode(archiveFile.readAsStringSync()) as Map<String, dynamic>;
  } else {
    archive = {'appName': 'LAN Nexus', 'description': 'Game launcher for LAN parties', 'items': <dynamic>[]};
  }

  final items = (archive['items'] as List<dynamic>).map((e) => Map<String, dynamic>.from(e as Map)).toList();

  // Remove existing entry for same version+platform (upsert)
  items.removeWhere((e) => e['version'] == version.split('+').first && e['platform'] == platform);

  final today = DateTime.now();
  final dateStr = '${today.year}-${today.month.toString().padLeft(2, '0')}-${today.day.toString().padLeft(2, '0')}';

  final newEntry = {
    'version': version.split('+').first,
    'shortVersion': int.parse(buildNumber),
    'changes': <dynamic>[],
    'date': dateStr,
    'mandatory': false,
    'url': '$_cloudBase/updates/$version-$platform',
    'platform': platform,
  };

  // Newest first
  items.insert(0, newEntry);
  archive['items'] = items;

  const encoder = JsonEncoder.withIndent('  ');
  archiveFile.writeAsStringSync(encoder.convert(archive));
  print('Updated:   app-archive.json  (version $version, platform $platform)');
}

List<int> _loadPrivateKey() {
  final envKey = Platform.environment['UPDATE_SIGNING_KEY'];
  if (envKey != null && envKey.isNotEmpty) {
    return base64.decode(envKey.trim());
  }

  final keyFile = File('.update_private_key');
  if (!keyFile.existsSync()) {
    print('ERROR: No private key found.');
    print('  - Set env var UPDATE_SIGNING_KEY (base64 32-byte seed), OR');
    print('  - Run: dart run scripts/generate_update_keypair.dart');
    exit(1);
  }
  return keyFile.readAsBytesSync();
}

(File, String, String) _findHashesFile(String platform) {
  final pubspec = File('pubspec.yaml').readAsStringSync();
  final versionMatch = RegExp(r'^version:\s*(.+)$', multiLine: true).firstMatch(pubspec);
  if (versionMatch == null) {
    print('ERROR: Could not find version in pubspec.yaml');
    exit(1);
  }

  final version = versionMatch.group(1)!.trim();
  final buildNumber = version.contains('+') ? version.split('+').last : '1';

  final hashesPath = p.join('dist', buildNumber, '$version-$platform', 'hashes.json');
  final hashesFile = File(hashesPath);

  if (!hashesFile.existsSync()) {
    print('ERROR: hashes.json not found at $hashesPath');
    print('Run first:  dart run desktop_updater:archive $platform');
    exit(1);
  }

  return (hashesFile, version, buildNumber);
}
