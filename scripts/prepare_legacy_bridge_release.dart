// ignore_for_file: avoid_print
import 'dart:convert';
import 'dart:io';

const _defaultChangeMessage = 'Bridge release: migrate legacy updater clients to the new zip-first update flow.';

void main(List<String> args) {
  final options = _parseArgs(args);

  final pubspec = File('pubspec.yaml').readAsStringSync();
  final appName = _readPubspecField(pubspec, 'name') ?? 'lannexus';
  final versionRaw = _readPubspecField(pubspec, 'version');
  if (versionRaw == null || versionRaw.trim().isEmpty) {
    stderr.writeln('ERROR: Could not find version in pubspec.yaml');
    exit(1);
  }

  final version = versionRaw.trim();
  final semver = version.contains('+') ? version.split('+').first : version;
  final buildPart = version.contains('+') ? version.split('+').last : '';
  final shortVersion = int.tryParse(buildPart);
  if (shortVersion == null) {
    stderr.writeln('ERROR: pubspec.yaml version must include numeric build metadata (e.g. 2.1.0+17).');
    exit(1);
  }

  final baseUrl = options.baseUrl.endsWith('/')
      ? options.baseUrl.substring(0, options.baseUrl.length - 1)
      : options.baseUrl;
  final itemUrl = '$baseUrl/updates/$version-${options.platform}';

  final manifestFile = File(options.manifestPath);
  Map<String, dynamic> manifest;
  if (manifestFile.existsSync()) {
    manifest = jsonDecode(manifestFile.readAsStringSync()) as Map<String, dynamic>;
  } else {
    manifest = <String, dynamic>{
      'appName': appName,
      'description': 'Game launcher for LAN parties',
      'items': <dynamic>[],
    };
  }

  final items = List<Map<String, dynamic>>.from(
    (manifest['items'] as List<dynamic>? ?? const <dynamic>[]).map((e) => Map<String, dynamic>.from(e as Map)),
  );

  items.removeWhere((item) => item['version'] == semver && item['platform'] == options.platform);

  final newItem = <String, dynamic>{
    'version': semver,
    'shortVersion': shortVersion,
    'changes': [
      {'type': 'migration', 'message': options.changeMessage},
    ],
    'date': DateTime.now().toUtc().toIso8601String().split('T').first,
    'mandatory': options.mandatory,
    'url': itemUrl,
    'platform': options.platform,
  };

  items.insert(0, newItem);
  manifest['items'] = items;

  final outputFile = File(options.outputPath);
  outputFile.parent.createSync(recursive: true);
  outputFile.writeAsStringSync(const JsonEncoder.withIndent('  ').convert(manifest));

  print('Prepared legacy bridge manifest: ${outputFile.path}');
  print('Release URL: $itemUrl');
  print('Mandatory: ${options.mandatory}');
}

class _Options {
  _Options({
    required this.baseUrl,
    required this.platform,
    required this.manifestPath,
    required this.outputPath,
    required this.changeMessage,
    required this.mandatory,
  });

  final String baseUrl;
  final String platform;
  final String manifestPath;
  final String outputPath;
  final String changeMessage;
  final bool mandatory;
}

_Options _parseArgs(List<String> args) {
  String? baseUrl;
  String platform = 'windows';
  String manifestPath = 'app-archive.json';
  String outputPath = 'dist/legacy_bridge/app-archive.json';
  String changeMessage = _defaultChangeMessage;
  bool mandatory = false;

  for (var i = 0; i < args.length; i++) {
    final arg = args[i];
    switch (arg) {
      case '--base-url':
        baseUrl = _nextArg(args, ++i, '--base-url');
        break;
      case '--platform':
        platform = _nextArg(args, ++i, '--platform');
        break;
      case '--manifest':
        manifestPath = _nextArg(args, ++i, '--manifest');
        break;
      case '--output':
        outputPath = _nextArg(args, ++i, '--output');
        break;
      case '--change-message':
        changeMessage = _nextArg(args, ++i, '--change-message');
        break;
      case '--mandatory':
        mandatory = true;
        break;
      case '--help':
      case '-h':
        _printUsageAndExit(0);
      default:
        stderr.writeln('Unknown argument: $arg');
        _printUsageAndExit(1);
    }
  }

  if (baseUrl == null || baseUrl.trim().isEmpty) {
    stderr.writeln('Missing required argument: --base-url');
    _printUsageAndExit(1);
  }

  if (!['windows', 'macos', 'linux'].contains(platform)) {
    stderr.writeln('Unsupported platform "$platform". Use: windows | macos | linux');
    _printUsageAndExit(1);
  }

  return _Options(
    baseUrl: baseUrl.trim(),
    platform: platform,
    manifestPath: manifestPath,
    outputPath: outputPath,
    changeMessage: changeMessage,
    mandatory: mandatory,
  );
}

String _nextArg(List<String> args, int index, String flag) {
  if (index >= args.length) {
    stderr.writeln('Missing value for $flag');
    _printUsageAndExit(1);
  }
  return args[index];
}

String? _readPubspecField(String pubspec, String field) {
  final pattern = '^${RegExp.escape(field)}:\\s*(.+)';
  final match = RegExp(pattern, multiLine: true).firstMatch(pubspec);
  return match?.group(1)?.trim();
}

Never _printUsageAndExit(int code) {
  print('Usage: dart run scripts/prepare_legacy_bridge_release.dart --base-url <url> [options]');
  print('Options:');
  print('  --platform <windows|macos|linux>   Platform (default: windows)');
  print('  --manifest <path>                   Source legacy manifest (default: app-archive.json)');
  print('  --output <path>                     Output manifest (default: dist/legacy_bridge/app-archive.json)');
  print('  --change-message <text>             Release note message for legacy clients');
  print('  --mandatory                         Mark bridge update as mandatory');
  print('  -h, --help                          Show help');
  exit(code);
}
