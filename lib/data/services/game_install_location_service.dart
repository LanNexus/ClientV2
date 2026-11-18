import 'dart:io';

import '../../domain/services/game_install_location_service.dart';

GameInstallLocationService createGameInstallLocationService() {
  if (Platform.isWindows) return const WindowsGameInstallLocationService();
  if (Platform.isLinux) return const LinuxGameInstallLocationService();
  throw UnsupportedError(
    'Unsupported desktop platform: ${Platform.operatingSystem}.',
  );
}

abstract class ProcessGameInstallLocationService
    implements GameInstallLocationService {
  const ProcessGameInstallLocationService();

  String get revealExecutable;

  List<String> revealArguments(String installPath);

  @override
  Future<void> reveal(String installPath) async {
    final result = await Process.run(
      revealExecutable,
      revealArguments(installPath),
    );
    if (result.exitCode != 0) {
      throw ProcessException(
        revealExecutable,
        revealArguments(installPath),
        result.stderr.toString().trim(),
        result.exitCode,
      );
    }
  }

  @override
  Future<GameInstallRemovalResult> remove(String installPath) async {
    final type = await FileSystemEntity.type(installPath);
    final directoryPath = switch (type) {
      FileSystemEntityType.directory => installPath,
      FileSystemEntityType.file => File(installPath).parent.path,
      _ => installPath,
    };

    if (directoryPath.isEmpty || directoryPath == Directory.current.path) {
      throw StateError('Refusing to remove an unsafe installation directory.');
    }

    final directory = Directory(directoryPath);
    if (!await directory.exists()) {
      return GameInstallRemovalResult(
        removed: false,
        directoryPath: directoryPath,
      );
    }

    try {
      await directory.delete(recursive: true);
      return GameInstallRemovalResult(
        removed: true,
        directoryPath: directoryPath,
      );
    } on FileSystemException {
      return GameInstallRemovalResult(
        removed: false,
        directoryPath: directoryPath,
      );
    }
  }
}

class WindowsGameInstallLocationService
    extends ProcessGameInstallLocationService {
  const WindowsGameInstallLocationService();

  @override
  String get revealExecutable => 'explorer';

  @override
  List<String> revealArguments(String installPath) => [installPath];
}

class LinuxGameInstallLocationService
    extends ProcessGameInstallLocationService {
  const LinuxGameInstallLocationService();

  @override
  String get revealExecutable => 'xdg-open';

  @override
  List<String> revealArguments(String installPath) {
    final type = FileSystemEntity.typeSync(installPath);
    return [
      type == FileSystemEntityType.file
          ? File(installPath).parent.path
          : installPath,
    ];
  }
}
