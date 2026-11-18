/// External store/platform metadata derived from a catalogue payload.
class GamePlatformIdentity {
  final String type;
  final String id;

  const GamePlatformIdentity({required this.type, required this.id});
}

const _localTypes = {'', 'local', 'custom', 'archive', 'standalone'};
const _knownExternalTypes = {'steam', 'epic', 'gog'};

/// Resolves a platform only when the payload contains a usable launch ID.
///
/// Store-specific IDs (for example `steamAppId`) take precedence. `platformId`
/// supports new stores without requiring client changes; otherwise a gameId is
/// accepted only when paired with an explicit external platform type.
GamePlatformIdentity? resolveGamePlatform(Map<String, dynamic> json) {
  for (final entry in json.entries) {
    final id = entry.value?.toString().trim() ?? '';
    if (id.isEmpty) continue;

    final key = entry.key.toLowerCase();
    String? type;
    if (key == 'steamappid' || key == 'steamgameid') {
      type = 'steam';
    } else if (key == 'epicappid' || key == 'epicgameid' || key == 'epicid') {
      type = 'epic';
    } else if (key == 'gogappid' || key == 'goggameid' || key == 'gogid') {
      type = 'gog';
    } else if (key.endsWith('appid')) {
      type = entry.key
          .substring(0, entry.key.length - 'appId'.length)
          .trim()
          .toLowerCase();
    }

    if (type != null && type.isNotEmpty) {
      return GamePlatformIdentity(type: type, id: id);
    }
  }

  final explicitType = _readString(json, const [
    'platform',
    'platformName',
    'platform_name',
    'type',
  ]).toLowerCase();
  final platformId = _readString(json, const ['platformId', 'platform_id']);
  if (explicitType.isNotEmpty &&
      !_localTypes.contains(explicitType) &&
      platformId.isNotEmpty) {
    return GamePlatformIdentity(type: explicitType, id: platformId);
  }

  final gameId = _readString(json, const ['gameId', 'game_id']);
  if (_knownExternalTypes.contains(explicitType) && gameId.isNotEmpty) {
    return GamePlatformIdentity(type: explicitType, id: gameId);
  }

  return null;
}

bool isLocalGameType(String? type) =>
    _localTypes.contains(type?.trim().toLowerCase() ?? '');

String _readString(Map<String, dynamic> json, List<String> keys) {
  for (final key in keys) {
    final value = json[key]?.toString().trim() ?? '';
    if (value.isNotEmpty) return value;
  }
  return '';
}
