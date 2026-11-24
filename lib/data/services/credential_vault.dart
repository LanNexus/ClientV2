import 'dart:convert';
import 'dart:ffi';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:ffi/ffi.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:win32/win32.dart';

abstract interface class CredentialVault {
  Future<String?> read(String scope);
  Future<void> write(String scope, String value);
  Future<void> delete(String scope);
}

String _credentialTarget(String scope) =>
    'LAN Nexus:desktop:${sha256.convert(utf8.encode(scope))}';

/// Selects a native operating-system vault. There is deliberately no
/// preferences or plaintext fallback for credentials.
CredentialVault createCredentialVault() {
  if (Platform.isWindows) return WindowsCredentialVault();
  if (Platform.isLinux) return LinuxCredentialVault();
  throw UnsupportedError(
    'Secure desktop sign-in requires Windows Credential Manager or Linux Secret Service.',
  );
}

/// Generic credentials in the current Linux user's Secret Service keyring.
/// Requires a running org.freedesktop.secrets provider, such as GNOME Keyring
/// or KWallet's Secret Service bridge.
class LinuxCredentialVault implements CredentialVault {
  LinuxCredentialVault({FlutterSecureStorage? storage})
    : _storage = storage ?? const FlutterSecureStorage();

  final FlutterSecureStorage _storage;

  void _requireLinux() {
    if (!Platform.isLinux) {
      throw UnsupportedError(
        'Linux Secret Service is only available on Linux.',
      );
    }
  }

  @override
  Future<String?> read(String scope) async {
    _requireLinux();
    return _storage.read(key: _credentialTarget(scope));
  }

  @override
  Future<void> write(String scope, String value) async {
    _requireLinux();
    await _storage.write(key: _credentialTarget(scope), value: value);
  }

  @override
  Future<void> delete(String scope) async {
    _requireLinux();
    await _storage.delete(key: _credentialTarget(scope));
  }
}

/// Generic credentials in the current Windows user's Credential Manager.
class WindowsCredentialVault implements CredentialVault {
  String _target(String scope) => _credentialTarget(scope);

  void _requireWindows() {
    if (!Platform.isWindows) {
      throw UnsupportedError(
        'Windows Credential Manager is only available on Windows.',
      );
    }
  }

  @override
  Future<String?> read(String scope) async {
    _requireWindows();
    final target = _target(scope).toNativeUtf16();
    final output = calloc<Pointer<CREDENTIAL>>();
    try {
      final result = CredRead(PCWSTR(target), CRED_TYPE_GENERIC, output);
      if (!result.value) {
        if (result.error == ERROR_NOT_FOUND) return null;
        throw StateError(
          'Windows Credential Manager could not read credentials.',
        );
      }
      final credential = output.value;
      try {
        final blob = credential.ref.CredentialBlob.asTypedList(
          credential.ref.CredentialBlobSize,
        );
        return utf8.decode(blob);
      } finally {
        final blob = credential.ref.CredentialBlob.asTypedList(
          credential.ref.CredentialBlobSize,
        );
        blob.fillRange(0, blob.length, 0);
        CredFree(credential);
      }
    } finally {
      calloc.free(output);
      calloc.free(target);
    }
  }

  @override
  Future<void> write(String scope, String value) async {
    _requireWindows();
    final bytes = utf8.encode(value);
    if (bytes.length > 2560) {
      throw StateError('Credential exceeds the vault size limit.');
    }
    final target = _target(scope).toNativeUtf16();
    final userName = 'LAN Nexus'.toNativeUtf16();
    final blob = calloc<Uint8>(bytes.length);
    final credential = calloc<CREDENTIAL>();
    try {
      blob.asTypedList(bytes.length).setAll(0, bytes);
      credential.ref
        ..Type = CRED_TYPE_GENERIC
        ..TargetName = PWSTR(target)
        ..UserName = PWSTR(userName)
        ..Persist = CRED_PERSIST_LOCAL_MACHINE
        ..CredentialBlobSize = bytes.length
        ..CredentialBlob = blob;
      if (!CredWrite(credential, 0).value) {
        throw StateError(
          'Windows Credential Manager could not save credentials.',
        );
      }
    } finally {
      blob.asTypedList(bytes.length).fillRange(0, bytes.length, 0);
      bytes.fillRange(0, bytes.length, 0);
      calloc.free(blob);
      calloc.free(credential);
      calloc.free(userName);
      calloc.free(target);
    }
  }

  @override
  Future<void> delete(String scope) async {
    _requireWindows();
    final target = _target(scope).toNativeUtf16();
    try {
      final result = CredDelete(PCWSTR(target), CRED_TYPE_GENERIC);
      if (!result.value && result.error != ERROR_NOT_FOUND) {
        throw StateError(
          'Windows Credential Manager could not delete credentials.',
        );
      }
    } finally {
      calloc.free(target);
    }
  }
}
