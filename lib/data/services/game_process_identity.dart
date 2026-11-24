import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'game_run_tracking_service.dart';

/// Returns a stable process creation token that distinguishes reused PIDs.
Future<String?> readGameProcessStart(int pid) async {
  if (pid <= 0) throw ArgumentError.value(pid, 'pid');

  if (Platform.isLinux) {
    try {
      final stat = await File('/proc/$pid/stat').readAsString();
      final commandEnd = stat.lastIndexOf(')');
      if (commandEnd < 0) {
        throw const FormatException('Invalid Linux process stat data');
      }
      // Fields 3 onward start after the closing parenthesis around the command.
      // starttime is field 22, hence index 19 in this slice.
      final fields = stat
          .substring(commandEnd + 1)
          .trim()
          .split(RegExp(r'\s+'));
      if (fields.length <= 19) {
        throw const FormatException('Incomplete Linux process stat data');
      }
      final startTime = fields[19];
      if (!RegExp(r'^\d+$').hasMatch(startTime)) {
        throw const FormatException('Invalid Linux process creation time');
      }
      return startTime;
    } on FileSystemException {
      return null; // The process exited or disappeared between observations.
    }
  }

  final result = await Process.run('powershell', [
    '-NoProfile',
    '-NonInteractive',
    '-Command',
    r"$ErrorActionPreference='Stop'; "
        '\$process=Get-Process -Id $pid -ErrorAction SilentlyContinue; '
        r'if ($process) { $process.StartTime.ToUniversalTime().Ticks.ToString() }',
  ]);
  if (result.exitCode != 0) {
    throw StateError('Could not read game process creation time for PID $pid');
  }
  final ticks = result.stdout.toString().trim();
  if (ticks.isEmpty) return null; // The process has already exited.
  if (!RegExp(r'^\d+$').hasMatch(ticks)) {
    throw const FormatException('Invalid game process creation time');
  }
  return ticks;
}

class GameProcessIdentity {
  static Future<String>? _installation;

  static Future<String> _installationId() =>
      _installation ??= _loadInstallationId();

  static Future<String> _loadInstallationId() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      const key = 'game_tracking_installation_id';
      final existing = prefs.getString(key);
      if (existing != null) return existing;
      final id = createGameRunId();
      if (!await prefs.setString(key, id)) {
        throw StateError('Could not save game tracking installation identity');
      }
      return id;
    } catch (_) {
      _installation = null;
      rethrow;
    }
  }

  static Future<String> runId({
    required int pid,
    required String processStart,
    required String gameId,
    required String serverOrigin,
    required int? ownerId,
  }) async {
    final installationId = await _installationId();
    return deriveRunId(
      installationId: installationId,
      pid: pid,
      processStart: processStart,
      gameId: gameId,
      serverOrigin: serverOrigin,
      ownerId: ownerId,
    );
  }

  static String deriveRunId({
    required String installationId,
    required int pid,
    required String processStart,
    required String gameId,
    required String serverOrigin,
    required int? ownerId,
  }) {
    final namespace = List<int>.generate(
      16,
      (index) => int.parse(
        installationId.replaceAll('-', '').substring(index * 2, index * 2 + 2),
        radix: 16,
      ),
    );
    final name = utf8.encode(
      jsonEncode([serverOrigin, ownerId, gameId, pid, processStart]),
    );
    final bytes = sha1.convert([...namespace, ...name]).bytes.sublist(0, 16);
    bytes[6] = (bytes[6] & 0x0f) | 0x50;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;
    final hex = bytes
        .map((byte) => byte.toRadixString(16).padLeft(2, '0'))
        .join();
    return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}-'
        '${hex.substring(16, 20)}-${hex.substring(20)}';
  }
}
