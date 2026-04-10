// ignore_for_file: avoid_print
import 'dart:io';

import 'package:path/path.dart' as p;

/// Renames the release directory from:
///   dist/<buildNumber>/<appName>-<version>-<platform>
/// to the update-server-compatible archive path:
///   dist/<buildNumber>/<version>-<platform>
///
/// This replaces `dart run desktop_updater:archive` which has a lexicographic
/// string-sort bug that selects the wrong folder whenever build numbers are
/// mixed single- and multi-digit (e.g. 3–9 present alongside 10–14, string
/// sort makes "9" sort after "14" so archive always picks dist/9/).
///
/// Usage:  dart run scripts/archive_release.dart <platform>
/// Example: dart run scripts/archive_release.dart windows
void main(List<String> args) {
  final platform = args.isNotEmpty ? args[0] : 'windows';
  if (!['windows', 'macos', 'linux'].contains(platform)) {
    stderr.writeln('Unknown platform "$platform". Use: windows | macos | linux');
    exit(1);
  }

  final pubspec = File('pubspec.yaml').readAsStringSync();

  final versionMatch = RegExp(r'^version:\s*(.+)$', multiLine: true).firstMatch(pubspec);
  if (versionMatch == null) {
    stderr.writeln('ERROR: Could not find version in pubspec.yaml');
    exit(1);
  }
  final version = versionMatch.group(1)!.trim();
  final buildNumber = version.split('+').last;

  final appNameMatch = RegExp(r'^name:\s*(.+)$', multiLine: true).firstMatch(pubspec);
  if (appNameMatch == null) {
    stderr.writeln('ERROR: Could not find name in pubspec.yaml');
    exit(1);
  }
  final appName = appNameMatch.group(1)!.trim();

  final srcPath = p.join('dist', buildNumber, '$appName-$version-$platform');
  final destPath = p.join('dist', buildNumber, '$version-$platform');

  final destDir = Directory(destPath);
  if (destDir.existsSync()) {
    print('Archive already exists at $destPath — skipping rename.');
    return;
  }

  final srcDir = Directory(srcPath);
  if (!srcDir.existsSync()) {
    stderr.writeln('ERROR: Release directory not found: $srcPath');
    stderr.writeln('Run first: dart run desktop_updater:release $platform');
    exit(1);
  }

  srcDir.renameSync(destPath);
  print('Archived: $srcPath');
  print('      → $destPath');
}
