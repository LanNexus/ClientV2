// ignore_for_file: avoid_print
import 'dart:convert';
import 'dart:io';

import 'package:cryptography_plus/cryptography_plus.dart';

/// Generates an Ed25519 keypair for signing update hashes.
///
/// Run once:  dart run scripts/generate_update_keypair.dart
///
/// Outputs:
///   - Saves private key seed to .update_private_key (gitignored)
///   - Prints public key bytes to paste into update_trust_config.dart
///   - Prints base64 seed to add as GitHub Secret UPDATE_SIGNING_KEY
void main() async {
  final keyFile = File('.update_private_key');
  if (keyFile.existsSync()) {
    print('ERROR: .update_private_key already exists.');
    print('Delete it first if you intentionally want to rotate the keypair.');
    print('WARNING: Rotating the key requires rebuilding and redistributing the app.');
    exit(1);
  }

  print('Generating Ed25519 keypair...');

  final algorithm = Ed25519();
  final keyPair = await algorithm.newKeyPair();
  final keyPairData = await keyPair.extract() as SimpleKeyPairData;
  final seedBytes = keyPairData.bytes; // 32-byte seed
  final publicKeyBytes = keyPairData.publicKey.bytes; // 32 bytes

  // Save seed bytes (raw) to file for local signing
  await keyFile.writeAsBytes(seedBytes);
  print('Saved private key seed to .update_private_key\n');

  print('=' * 72);
  print('STEP 1 — Paste into lib/core/utils/update_trust_config.dart:');
  print('=' * 72);
  print('  static const List<int> ed25519PublicKeyBytes = ${publicKeyBytes.toList()};');
  print('  static const bool enforceSignature = true;');
  print('');
  print('=' * 72);
  print('STEP 2 — Add as GitHub Secret named UPDATE_SIGNING_KEY:');
  print('=' * 72);
  print(base64.encode(seedBytes));
  print('');
  print('=' * 72);
  print('NEXT STEPS:');
  print('  1. Update update_trust_config.dart with the bytes above.');
  print('  2. Add UPDATE_SIGNING_KEY to GitHub Secrets.');
  print('  3. NEVER commit .update_private_key to git!');
  print('  4. Run: dart run scripts/sign_release.dart windows');
  print('=' * 72);
}
