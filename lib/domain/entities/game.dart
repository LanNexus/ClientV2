import 'game_package.dart';

class Game {
  final String id;
  final String? gameID;
  final String name;
  final String? imagePath;
  final String? description;
  final DateTime? lastPlayed;
  final List<String> playersOnline;
  final String? installPath;

  // API fields
  final String? icon;
  final String? logo;
  final String? headerImage;
  final String? imageCard;
  final String? heroImage;
  final String? archives; // Location of the zip file
  final int? archivesSizeBytes; // Archive size from API metadata
  final String? type; // archive, steam, etc.
  final String? installScript; // JS install script
  final String? uninstallScript; // JS uninstall script
  final String? playScript; // JS start script
  final String? joinScript; // JS script used to join a running server
  final String? launchOptions;
  final String? stopScript; // JS stop script
  final bool? needKeys;
  final String? executable; // Main binary
  final List<String>? executables; // For process monitoring
  final String? status;
  final List<GamePackage>? packages;

  // Cached image paths (local file system)
  final String? cachedIconPath;
  final String? cachedLogoPath;
  final String? cachedHeaderImagePath;
  final String? cachedImageCardPath;
  final String? cachedHeroImagePath;

  Game({
    required this.id,
    this.gameID,
    required this.name,
    this.imagePath,
    this.description,
    this.lastPlayed,
    this.playersOnline = const [],
    this.installPath,
    this.icon,
    this.logo,
    this.headerImage,
    this.imageCard,
    this.heroImage,
    this.archives,
    this.archivesSizeBytes,
    this.type,
    this.installScript,
    this.uninstallScript,
    this.playScript,
    this.joinScript,
    this.launchOptions,
    this.stopScript,
    this.needKeys,
    this.executable,
    this.executables,
    this.status,
    this.packages,
    this.cachedIconPath,
    this.cachedLogoPath,
    this.cachedHeaderImagePath,
    this.cachedImageCardPath,
    this.cachedHeroImagePath,
  });

  Game copyWith({
    String? id,
    String? gameID,
    String? name,
    String? imagePath,
    String? description,
    DateTime? lastPlayed,
    List<String>? playersOnline,
    String? installPath,
    String? icon,
    String? logo,
    String? headerImage,
    String? imageCard,
    String? heroImage,
    String? archives,
    int? archivesSizeBytes,
    String? type,
    String? installScript,
    String? uninstallScript,
    String? playScript,
    String? joinScript,
    String? launchOptions,
    String? stopScript,
    bool? needKeys,
    String? executable,
    List<String>? executables,
    String? status,
    List<GamePackage>? packages,
    String? cachedIconPath,
    String? cachedLogoPath,
    String? cachedHeaderImagePath,
    String? cachedImageCardPath,
    String? cachedHeroImagePath,
  }) {
    return Game(
      id: id ?? this.id,
      gameID: gameID ?? this.gameID,
      name: name ?? this.name,
      imagePath: imagePath ?? this.imagePath,
      description: description ?? this.description,
      lastPlayed: lastPlayed ?? this.lastPlayed,
      playersOnline: playersOnline ?? this.playersOnline,
      installPath: installPath ?? this.installPath,
      icon: icon ?? this.icon,
      logo: logo ?? this.logo,
      headerImage: headerImage ?? this.headerImage,
      imageCard: imageCard ?? this.imageCard,
      heroImage: heroImage ?? this.heroImage,
      archives: archives ?? this.archives,
      archivesSizeBytes: archivesSizeBytes ?? this.archivesSizeBytes,
      type: type ?? this.type,
      installScript: installScript ?? this.installScript,
      uninstallScript: uninstallScript ?? this.uninstallScript,
      playScript: playScript ?? this.playScript,
      joinScript: joinScript ?? this.joinScript,
      launchOptions: launchOptions ?? this.launchOptions,
      stopScript: stopScript ?? this.stopScript,
      needKeys: needKeys ?? this.needKeys,
      executable: executable ?? this.executable,
      executables: executables ?? this.executables,
      status: status ?? this.status,
      packages: packages ?? this.packages,
      cachedIconPath: cachedIconPath ?? this.cachedIconPath,
      cachedLogoPath: cachedLogoPath ?? this.cachedLogoPath,
      cachedHeaderImagePath:
          cachedHeaderImagePath ?? this.cachedHeaderImagePath,
      cachedImageCardPath: cachedImageCardPath ?? this.cachedImageCardPath,
      cachedHeroImagePath: cachedHeroImagePath ?? this.cachedHeroImagePath,
    );
  }

  // A declared external platform needs a launch ID. Without one, treat the
  // catalogue entry as downloadable regardless of a stale/missing type.
  String get platformType {
    final normalizedType = type?.trim().toLowerCase() ?? '';
    const externalPlatforms = {'steam', 'epic', 'gog'};
    if (externalPlatforms.contains(normalizedType) &&
        (gameID?.trim().isEmpty ?? true)) {
      return 'custom';
    }
    return normalizedType.isEmpty ? 'custom' : normalizedType;
  }

  bool get isDownloadable =>
      platformType != 'steam' &&
      platformType != 'epic' &&
      platformType != 'gog';
}
