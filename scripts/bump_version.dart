import 'dart:io';

/// Bumps the version in pubspec.yaml.
///
/// Usage:
///   dart run scripts/bump_version.dart [major|minor|patch|build]
///
/// Examples:
///   dart run scripts/bump_version.dart build   # 2.0.4+4 → 2.0.4+5
///   dart run scripts/bump_version.dart patch   # 2.0.4+4 → 2.0.5+5
///   dart run scripts/bump_version.dart minor   # 2.0.4+4 → 2.1.0+5
///   dart run scripts/bump_version.dart major   # 2.0.4+4 → 3.0.0+5
void main(List<String> arguments) {
  final part = arguments.isNotEmpty ? arguments[0] : 'build';

  const pubspecPath = 'pubspec.yaml';
  final file = File(pubspecPath);

  if (!file.existsSync()) {
    stderr.writeln('Error: $pubspecPath not found.');
    exit(1);
  }

  final lines = file.readAsLinesSync();
  String? newVersion;

  for (int i = 0; i < lines.length; i++) {
    if (lines[i].startsWith('version:')) {
      final versionStr = lines[i].replaceFirst('version:', '').trim();
      final versionParts = versionStr.split('+');
      final semanticParts = versionParts[0].split('.');

      if (semanticParts.length != 3) {
        stderr.writeln('Error: unexpected version format "$versionStr". Expected major.minor.patch+build.');
        exit(1);
      }

      int major = int.parse(semanticParts[0]);
      int minor = int.parse(semanticParts[1]);
      int patch = int.parse(semanticParts[2]);
      int build = versionParts.length > 1 ? int.parse(versionParts[1]) : 0;

      switch (part) {
        case 'major':
          major++;
          minor = 0;
          patch = 0;
          build++;
        case 'minor':
          minor++;
          patch = 0;
          build++;
        case 'patch':
          patch++;
          build++;
        case 'build':
          build++;
        default:
          stderr.writeln('Unknown argument: "$part". Use major, minor, patch, or build.');
          exit(1);
      }

      newVersion = '$major.$minor.$patch+$build';
      lines[i] = 'version: $newVersion';
      break;
    }
  }

  if (newVersion == null) {
    stderr.writeln('Error: could not find version line in $pubspecPath.');
    exit(1);
  }

  file.writeAsStringSync('${lines.join('\n')}\n');
  print('Version bumped to $newVersion');
}
