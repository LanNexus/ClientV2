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
  final (hashesFile, version, buildNumber) = await _findHashesFile(platform);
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

/// Compute Blake2b hash of [fileBytes] and return as base64, matching
/// the algorithm used by desktop_updater:archive.
Future<String> _fileHash(List<int> fileBytes) async {
  final hash = await Blake2b().hash(fileBytes);
  return base64.encode(hash.bytes);
}

/// Generate hashes.json inside [archiveDir] by hashing every file within it.
/// The JSON structure matches the FileHashModel used by desktop_updater.
Future<void> _generateHashes(Directory archiveDir) async {
  final hashList = <Map<String, dynamic>>[];
  await for (final entity in archiveDir.list(recursive: true, followLinks: false)) {
    if (entity is File &&
        !entity.path.endsWith('hashes.json') &&
        !entity.path.endsWith('.DS_Store')) {
      final bytes = await entity.readAsBytes();
      final hash = await _fileHash(bytes);
      final rel = entity.path.substring(archiveDir.path.length + 1);
      hashList.add({'filePath': rel, 'calculatedHash': hash, 'length': entity.lengthSync()});
    }
  }
  final out = File(p.join(archiveDir.path, 'hashes.json'));
  await out.writeAsString(jsonEncode(hashList));
  print('Generated: ${out.path}');
}

Future<(File, String, String)> _findHashesFile(String platform) async {
  final pubspec = File('pubspec.yaml').readAsStringSync();
  final versionMatch = RegExp(r'^version:\s*(.+)$', multiLine: true).firstMatch(pubspec);
  if (versionMatch == null) {
    print('ERROR: Could not find version in pubspec.yaml');
    exit(1);
  }

  final version = versionMatch.group(1)!.trim();
  final buildNumber = version.contains('+') ? version.split('+').last : '1';

  // Scan dist/<buildNumber>/ for a directory ending in -<platform>.
  // desktop_updater:release names it like "lannexus-2.0.11+11-windows".
  final buildDir = Directory(p.join('dist', buildNumber));
  if (!buildDir.existsSync()) {
    print('ERROR: dist/$buildNumber/ not found. Run: dart run desktop_updater:release $platform');
    exit(1);
  }

  Directory? archiveDir;
  for (final entity in buildDir.listSync().whereType<Directory>()) {
    if (p.basename(entity.path).endsWith('-$platform')) {
      archiveDir = entity;
      break;
    }
  }

  if (archiveDir == null) {
    print('ERROR: No release archive found in dist/$buildNumber/ for platform $platform.');
    print('Run first:  dart run desktop_updater:release $platform');
    exit(1);
  }

  final hashesFile = File(p.join(archiveDir.path, 'hashes.json'));
  if (!hashesFile.existsSync()) {
    print('hashes.json not found — generating...');
    await _generateHashes(archiveDir);
  }

  return (hashesFile, version, buildNumber);
}
