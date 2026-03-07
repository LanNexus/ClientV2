/// Represents a prerequisite software package that must be downloaded
/// and installed before (or alongside) a game archive installation.
///
/// Packages are downloaded while the main game archive is being downloaded,
/// then the install_script is executed to extract and run the installer.
class GamePackage {
  final int id;
  final String name;
  final String? version;

  /// JavaScript install script executed after the package file is downloaded.
  /// Context variables available:
  ///   packageFile     - full path to the downloaded file
  ///   packageLocation - directory that contains the downloaded file
  final String? installScript;

  /// Direct download URL for the package archive/installer.
  final String url;

  /// Filename to use when saving the downloaded file (e.g. "dxredist.zip").
  final String filename;

  const GamePackage({
    required this.id,
    required this.name,
    this.version,
    this.installScript,
    required this.url,
    required this.filename,
  });

  factory GamePackage.fromJson(Map<String, dynamic> json) {
    return GamePackage(
      id: (json['id'] as num?)?.toInt() ?? 0,
      name: json['name']?.toString() ?? '',
      version: json['version']?.toString(),
      installScript: json['install_script']?.toString(),
      url: json['url']?.toString() ?? '',
      filename: json['filename']?.toString() ?? 'package.zip',
    );
  }

  @override
  String toString() => 'GamePackage(id: $id, name: $name, version: $version)';
}
