import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sentry_flutter/sentry_flutter.dart';
import 'dart:convert';
import '../../data/services/dicebear_avatar_service.dart';
import '../../data/services/auth_service.dart';
import 'package:http/http.dart' as http;
import '../providers/server_provider.dart';

/// Provider to manage avatar configuration across the app
class AvatarConfigProvider extends ChangeNotifier {
  static final AvatarConfigProvider _instance =
      AvatarConfigProvider._internal();
  factory AvatarConfigProvider() => _instance;

  final AuthService _authService = AuthService();

  AvatarConfigProvider._internal() {
    _loadFromLocalStorage();
  }

  static const String _storageKey = 'avatar_config';

  // Helper function to convert Color to hex string
  String _colorToHex(Color color) {
    return color.toARGB32().toRadixString(16).padLeft(8, '0').substring(2);
  }

  // Helper function to parse hex string to Color
  Color _hexToColor(String hex) {
    return Color(int.parse(hex, radix: 16));
  }

  // Current avatar configuration
  AvataaarsEyebrows _eyebrows = AvataaarsEyebrows.defaultNatural;
  AvataaarsAccessories? _accessories = AvataaarsAccessories.prescription02;
  Color _accessoriesColor = const Color(0xFF4A312C);
  AvataaarsTop _top = AvataaarsTop.shortFlat;
  Color _skinColor = const Color(0xFFFFDBB5);
  AvataaarsMouth _mouth = AvataaarsMouth.twinkle;
  AvataarasFacialHair? _facialHair = AvataarasFacialHair.beardLight;
  Color _hairColor = const Color(0xFF4A312C);
  AvataaarsClothing _clothing = AvataaarsClothing.hoodie;
  Color _clothesColor = const Color(0xFF3C4F5C);
  Color _backgroundColor = Colors.pink;
  AvataaarsEyes _eyes = AvataaarsEyes.defaultStyle;

  // Getters
  AvataaarsEyebrows get eyebrows => _eyebrows;
  AvataaarsAccessories? get accessories => _accessories;
  Color get accessoriesColor => _accessoriesColor;
  AvataaarsTop get top => _top;
  Color get skinColor => _skinColor;
  AvataaarsMouth get mouth => _mouth;
  AvataarasFacialHair? get facialHair => _facialHair;
  Color get hairColor => _hairColor;
  AvataaarsClothing get clothing => _clothing;
  Color get clothesColor => _clothesColor;
  Color get backgroundColor => _backgroundColor;
  AvataaarsEyes get eyes => _eyes;

  // Create Avataaars object from current configuration
  Avataaars generateAvatarWithFeatures({
    int? size,
    int? radius,
    Color? backgroundColor,
  }) {
    return Avataaars(
      seed: '',
      size: size ?? 200,
      radius: radius ?? 0,
      eyebrows: _eyebrows,
      accessories: _accessories,
      accessoriesColor: _accessoriesColor,
      top: _top,
      skinColor: _skinColor,
      mouth: _mouth,
      facialHair: _facialHair,
      hairColor: _hairColor,
      clothing: _clothing,
      clothesColor: _clothesColor,
      backgroundColor: backgroundColor,
      eyes: _eyes,
    );
  }

  Avataaars generateAvatar({
    int? size,
    int? radius,
    Color? backgroundColor,
    seed = '',
  }) {
    return Avataaars(
      seed: seed,
      size: size ?? 200,
      radius: radius ?? 0,
      backgroundColor: backgroundColor,
    );
  }

  // Update methods
  void setEyebrows(AvataaarsEyebrows value) {
    _eyebrows = value;
    notifyListeners();
    _saveToLocalStorage();
  }

  void setAccessories(AvataaarsAccessories? value) {
    _accessories = value;
    notifyListeners();
    _saveToLocalStorage();
  }

  void setAccessoriesColor(Color value) {
    _accessoriesColor = value;
    notifyListeners();
    _saveToLocalStorage();
  }

  void setTop(AvataaarsTop value) {
    _top = value;
    notifyListeners();
    _saveToLocalStorage();
  }

  void setSkinColor(Color value) {
    _skinColor = value;
    notifyListeners();
    _saveToLocalStorage();
  }

  void setMouth(AvataaarsMouth value) {
    _mouth = value;
    notifyListeners();
    _saveToLocalStorage();
  }

  void setFacialHair(AvataarasFacialHair? value) {
    _facialHair = value;
    notifyListeners();
    _saveToLocalStorage();
  }

  void setHairColor(Color value) {
    _hairColor = value;
    notifyListeners();
    _saveToLocalStorage();
  }

  void setClothing(AvataaarsClothing value) {
    _clothing = value;
    notifyListeners();
    _saveToLocalStorage();
  }

  void setClothesColor(Color value) {
    _clothesColor = value;
    notifyListeners();
    _saveToLocalStorage();
  }

  void setBackgroundColor(Color value) {
    _backgroundColor = value;
    notifyListeners();
    _saveToLocalStorage();
  }

  void setEyes(AvataaarsEyes value) {
    _eyes = value;
    notifyListeners();
    _saveToLocalStorage();
  }

  // Load avatar configuration from local storage
  Future<void> _loadFromLocalStorage() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final jsonString = prefs.getString(_storageKey);

      if (jsonString != null) {
        final Map<String, dynamic> config = jsonDecode(jsonString);

        // Load each property from saved config
        _eyebrows = AvataaarsEyebrows.values.firstWhere(
          (e) => e.value == config['eyebrows'],
          orElse: () => AvataaarsEyebrows.defaultNatural,
        );

        final accessoriesValue = config['accessories'];
        _accessories = accessoriesValue != null
            ? AvataaarsAccessories.values.firstWhere(
                (e) => e.value == accessoriesValue,
                orElse: () => AvataaarsAccessories.prescription02,
              )
            : null;

        final accessoriesColorValue = config['accessoriesColor'];
        _accessoriesColor = accessoriesColorValue is String
            ? _hexToColor(accessoriesColorValue)
            : Color(accessoriesColorValue ?? 0xFF4A312C);

        _top = AvataaarsTop.values.firstWhere(
          (e) => e.value == config['top'],
          orElse: () => AvataaarsTop.shortFlat,
        );

        final skinColorValue = config['skinColor'];
        _skinColor = skinColorValue is String
            ? _hexToColor(skinColorValue)
            : Color(skinColorValue ?? 0xFFFFDBB5);

        _mouth = AvataaarsMouth.values.firstWhere(
          (e) => e.value == config['mouth'],
          orElse: () => AvataaarsMouth.twinkle,
        );

        final facialHairValue = config['facialHair'];
        _facialHair = facialHairValue != null
            ? AvataarasFacialHair.values.firstWhere(
                (e) => e.value == facialHairValue,
                orElse: () => AvataarasFacialHair.beardLight,
              )
            : null;

        final hairColorValue = config['hairColor'];
        _hairColor = hairColorValue is String
            ? _hexToColor(hairColorValue)
            : Color(hairColorValue ?? 0xFF4A312C);

        _clothing = AvataaarsClothing.values.firstWhere(
          (e) => e.value == config['clothing'],
          orElse: () => AvataaarsClothing.hoodie,
        );

        final clothesColorValue = config['clothesColor'];
        _clothesColor = clothesColorValue is String
            ? _hexToColor(clothesColorValue)
            : Color(clothesColorValue ?? 0xFF3C4F5C);

        final backgroundColorValue = config['backgroundColor'];
        _backgroundColor = backgroundColorValue is String
            ? _hexToColor(backgroundColorValue)
            : Color(backgroundColorValue ?? 0xFFFF69B4);

        _eyes = AvataaarsEyes.values.firstWhere(
          (e) => e.value == config['eyes'],
          orElse: () => AvataaarsEyes.defaultStyle,
        );

        notifyListeners();
      }
    } catch (e, stackTrace) {
      print('Error loading avatar config: $e');
      await Sentry.captureException(
        e,
        stackTrace: stackTrace,
        hint: Hint.withMap({'context': 'Loading avatar config'}),
      );
    }
  }

  // Save avatar configuration to local storage
  Future<void> _saveToLocalStorage() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final config = {
        'eyebrows': _eyebrows.value,
        'accessories': _accessories?.value,
        'accessoriesColor': _colorToHex(_accessoriesColor),
        'top': _top.value,
        'skinColor': _colorToHex(_skinColor),
        'mouth': _mouth.value,
        'facialHair': _facialHair?.value,
        'hairColor': _colorToHex(_hairColor),
        'clothing': _clothing.value,
        'clothesColor': _colorToHex(_clothesColor),
        'eyes': _eyes.value,
      };

      await prefs.setString(_storageKey, jsonEncode(config));

      // Also sync to server
      await _syncToServer(config);
    } catch (e, stackTrace) {
      print('Error saving avatar config: $e');
      await Sentry.captureException(
        e,
        stackTrace: stackTrace,
        hint: Hint.withMap({'context': 'Saving avatar config'}),
      );
    }
  }

  // Sync avatar configuration to server
  Future<void> _syncToServer(Map<String, dynamic> config) async {
    try {
      final server = SelectedServer.server;
      if (server == null) return; // No server selected

      // Build base URL
      String baseUrl;
      if ((server.protocol == 'https' && server.port == 443) ||
          (server.protocol == 'http' && server.port == 80)) {
        baseUrl = '${server.protocol}://${server.ipAddress}';
      } else {
        baseUrl = '${server.protocol}://${server.ipAddress}:${server.port}';
      }

      // Send PATCH request to update avatar
      final token = await _authService.getToken();
      final response = await http.patch(
        Uri.parse('$baseUrl/api/user'),
        headers: {
          'Content-Type': 'application/json',
          'Accept': 'application/json',
          if (token != null) 'Authorization': 'Bearer $token',
        },
        body: jsonEncode({'avatar_config': config}),
      );

      if (response.statusCode == 200) {
        print('Avatar synced to server successfully');
      } else {
        print('Failed to sync avatar to server: ${response.statusCode}');
      }
    } catch (e, stackTrace) {
      print('Error syncing avatar to server: $e');
      await Sentry.captureException(
        e,
        stackTrace: stackTrace,
        hint: Hint.withMap({'context': 'Syncing avatar to server'}),
      );
      // Don't throw - offline mode should still work
    }
  }

  /// Check if server avatar config is null (all fields null or empty)
  bool _isServerAvatarNull(Map<String, dynamic>? config) {
    if (config == null) return true;

    // Check if all required fields are null or empty
    final top = config['top'];
    final eyes = config['eyes'];
    final mouth = config['mouth'];
    final eyebrows = config['eyebrows'];
    final hairColor = config['hairColor'];
    final skinColor = config['skinColor'];

    return (top == null || top == '') &&
        (eyes == null || eyes == '') &&
        (mouth == null || mouth == '') &&
        (eyebrows == null || eyebrows == '') &&
        (hairColor == null || hairColor == '') &&
        (skinColor == null || skinColor == '');
  }

  /// Compare current local avatar config with server config
  /// Returns true if they are the same
  bool _areAvatarsEqual(Map<String, dynamic> serverConfig) {
    try {
      // Compare each field
      if (serverConfig['top'] != _top.value) return false;
      if (serverConfig['eyes'] != _eyes.value) return false;
      if (serverConfig['mouth'] != _mouth.value) return false;
      if (serverConfig['eyebrows'] != _eyebrows.value) return false;
      if (serverConfig['clothing'] != _clothing.value) return false;

      // Compare optional accessories
      if (serverConfig['accessories'] != _accessories?.value) return false;
      if (serverConfig['facialHair'] != _facialHair?.value) return false;

      // Compare colors (convert both to hex for comparison)
      final serverHairColor = serverConfig['hairColor'];
      if (serverHairColor != null) {
        final localHairColorHex = _colorToHex(_hairColor);
        final serverHairColorHex = serverHairColor is String
            ? serverHairColor
            : serverHairColor.toRadixString(16).padLeft(6, '0');
        if (localHairColorHex != serverHairColorHex) return false;
      }

      final serverSkinColor = serverConfig['skinColor'];
      if (serverSkinColor != null) {
        final localSkinColorHex = _colorToHex(_skinColor);
        final serverSkinColorHex = serverSkinColor is String
            ? serverSkinColor
            : serverSkinColor.toRadixString(16).padLeft(6, '0');
        if (localSkinColorHex != serverSkinColorHex) return false;
      }

      final serverClothesColor = serverConfig['clothesColor'];
      if (serverClothesColor != null) {
        final localClothesColorHex = _colorToHex(_clothesColor);
        final serverClothesColorHex = serverClothesColor is String
            ? serverClothesColor
            : serverClothesColor.toRadixString(16).padLeft(6, '0');
        if (localClothesColorHex != serverClothesColorHex) return false;
      }

      final serverAccessoriesColor = serverConfig['accessoriesColor'];
      if (serverAccessoriesColor != null) {
        final localAccessoriesColorHex = _colorToHex(_accessoriesColor);
        final serverAccessoriesColorHex = serverAccessoriesColor is String
            ? serverAccessoriesColor
            : serverAccessoriesColor.toRadixString(16).padLeft(6, '0');
        if (localAccessoriesColorHex != serverAccessoriesColorHex) return false;
      }

      return true;
    } catch (e) {
      print('Error comparing avatars: $e');
      return false;
    }
  }

  /// Get current local avatar config as a map
  Map<String, dynamic> getLocalConfig() {
    return {
      'eyebrows': _eyebrows.value,
      'accessories': _accessories?.value,
      'accessoriesColor': _colorToHex(_accessoriesColor),
      'top': _top.value,
      'skinColor': _colorToHex(_skinColor),
      'mouth': _mouth.value,
      'facialHair': _facialHair?.value,
      'hairColor': _colorToHex(_hairColor),
      'clothing': _clothing.value,
      'clothesColor': _colorToHex(_clothesColor),
      'eyes': _eyes.value,
    };
  }

  /// Apply server config to local avatar (used when user chooses server avatar)
  void applyServerConfig(Map<String, dynamic> config) {
    _eyebrows = AvataaarsEyebrows.values.firstWhere(
      (e) => e.value == config['eyebrows'],
      orElse: () => _eyebrows,
    );

    final accessoriesValue = config['accessories'];
    _accessories = accessoriesValue != null
        ? AvataaarsAccessories.values.firstWhere(
            (e) => e.value == accessoriesValue,
            orElse: () => _accessories ?? AvataaarsAccessories.prescription02,
          )
        : null;

    if (config['accessoriesColor'] != null) {
      final value = config['accessoriesColor'];
      _accessoriesColor = value is String ? _hexToColor(value) : Color(value);
    }

    _top = AvataaarsTop.values.firstWhere(
      (e) => e.value == config['top'],
      orElse: () => _top,
    );

    if (config['skinColor'] != null) {
      final value = config['skinColor'];
      _skinColor = value is String ? _hexToColor(value) : Color(value);
    }

    _mouth = AvataaarsMouth.values.firstWhere(
      (e) => e.value == config['mouth'],
      orElse: () => _mouth,
    );

    final facialHairValue = config['facialHair'];
    _facialHair = facialHairValue != null
        ? AvataarasFacialHair.values.firstWhere(
            (e) => e.value == facialHairValue,
            orElse: () => _facialHair ?? AvataarasFacialHair.beardLight,
          )
        : null;

    if (config['hairColor'] != null) {
      final value = config['hairColor'];
      _hairColor = value is String ? _hexToColor(value) : Color(value);
    }

    _clothing = AvataaarsClothing.values.firstWhere(
      (e) => e.value == config['clothing'],
      orElse: () => _clothing,
    );

    if (config['clothesColor'] != null) {
      final value = config['clothesColor'];
      _clothesColor = value is String ? _hexToColor(value) : Color(value);
    }

    _eyes = AvataaarsEyes.values.firstWhere(
      (e) => e.value == config['eyes'],
      orElse: () => _eyes,
    );

    notifyListeners();
    _saveToLocalStorage();
  }

  // Load avatar configuration from server
  Future<void> loadFromServer() async {
    try {
      final server = SelectedServer.server;
      if (server == null) return; // No server selected

      // Build base URL
      String baseUrl;
      if ((server.protocol == 'https' && server.port == 443) ||
          (server.protocol == 'http' && server.port == 80)) {
        baseUrl = '${server.protocol}://${server.ipAddress}';
      } else {
        baseUrl = '${server.protocol}://${server.ipAddress}:${server.port}';
      }

      // Send GET request to fetch user data
      final token = await _authService.getToken();
      final response = await http.get(
        Uri.parse('$baseUrl/api/user'),
        headers: {
          'Accept': 'application/json',
          if (token != null) 'Authorization': 'Bearer $token',
        },
      );

      if (response.statusCode == 200) {
        final Map<String, dynamic> userData = jsonDecode(response.body);
        final Map<String, dynamic>? config = userData['avatar_config'];

        if (config != null) {
          // Update local state with server data
          _eyebrows = AvataaarsEyebrows.values.firstWhere(
            (e) => e.value == config['eyebrows'],
            orElse: () => _eyebrows,
          );

          final accessoriesValue = config['accessories'];
          _accessories = accessoriesValue != null
              ? AvataaarsAccessories.values.firstWhere(
                  (e) => e.value == accessoriesValue,
                  orElse: () =>
                      _accessories ?? AvataaarsAccessories.prescription02,
                )
              : null;

          if (config['accessoriesColor'] != null) {
            final value = config['accessoriesColor'];
            _accessoriesColor = value is String
                ? _hexToColor(value)
                : Color(value);
          }

          _top = AvataaarsTop.values.firstWhere(
            (e) => e.value == config['top'],
            orElse: () => _top,
          );

          if (config['skinColor'] != null) {
            final value = config['skinColor'];
            _skinColor = value is String ? _hexToColor(value) : Color(value);
          }

          _mouth = AvataaarsMouth.values.firstWhere(
            (e) => e.value == config['mouth'],
            orElse: () => _mouth,
          );

          final facialHairValue = config['facialHair'];
          _facialHair = facialHairValue != null
              ? AvataarasFacialHair.values.firstWhere(
                  (e) => e.value == facialHairValue,
                  orElse: () => _facialHair ?? AvataarasFacialHair.beardLight,
                )
              : null;

          if (config['hairColor'] != null) {
            final value = config['hairColor'];
            _hairColor = value is String ? _hexToColor(value) : Color(value);
          }

          _clothing = AvataaarsClothing.values.firstWhere(
            (e) => e.value == config['clothing'],
            orElse: () => _clothing,
          );

          if (config['clothesColor'] != null) {
            final value = config['clothesColor'];
            _clothesColor = value is String ? _hexToColor(value) : Color(value);
          }

          if (config['backgroundColor'] != null) {
            final value = config['backgroundColor'];
            if (value is List && value.isNotEmpty) {
              final colorHex = value[0];
              _backgroundColor = colorHex is String
                  ? _hexToColor(colorHex)
                  : Color(colorHex);
            } else if (value is String) {
              _backgroundColor = _hexToColor(value);
            } else if (value is int) {
              _backgroundColor = Color(value);
            }
          }

          _eyes = AvataaarsEyes.values.firstWhere(
            (e) => e.value == config['eyes'],
            orElse: () => _eyes,
          );

          // Save to local storage as cache
          final prefs = await SharedPreferences.getInstance();
          await prefs.setString(_storageKey, jsonEncode(config));
          notifyListeners();

          print('Avatar loaded from server successfully');
        }
      } else {
        print('Failed to load avatar from server: ${response.statusCode}');
      }
    } catch (e, stackTrace) {
      print('Error loading avatar from server: $e');
      await Sentry.captureException(
        e,
        stackTrace: stackTrace,
        hint: Hint.withMap({'context': 'Loading avatar from server'}),
      );
      // Fallback to local storage
    }
  }

  /// Check avatar sync status after connecting to server
  /// Returns:
  /// - 'synced': Avatars are the same, no action needed
  /// - 'push': Server has null avatar, push local to server
  /// - 'conflict': Avatars are different, user needs to choose
  /// - null: Error or no server
  Future<AvatarSyncResult?> checkAvatarSync() async {
    try {
      final server = SelectedServer.server;
      if (server == null) return null;

      // Build base URL
      String baseUrl;
      if ((server.protocol == 'https' && server.port == 443) ||
          (server.protocol == 'http' && server.port == 80)) {
        baseUrl = '${server.protocol}://${server.ipAddress}';
      } else {
        baseUrl = '${server.protocol}://${server.ipAddress}:${server.port}';
      }

      // Send GET request to fetch user data
      final token = await _authService.getToken();
      final response = await http.get(
        Uri.parse('$baseUrl/api/user'),
        headers: {
          'Accept': 'application/json',
          if (token != null) 'Authorization': 'Bearer $token',
        },
      );

      if (response.statusCode == 200) {
        final Map<String, dynamic> userData = jsonDecode(response.body);
        final Map<String, dynamic>? serverConfig = userData['avatar_config'];

        // Check if server avatar is null
        if (_isServerAvatarNull(serverConfig)) {
          print('Server avatar is null, will push local avatar');
          return AvatarSyncResult(
            status: AvatarSyncStatus.push,
            serverConfig: serverConfig,
          );
        }

        // Check if avatars are the same
        if (_areAvatarsEqual(serverConfig!)) {
          print('Avatars are already synced');
          return AvatarSyncResult(
            status: AvatarSyncStatus.synced,
            serverConfig: serverConfig,
          );
        }

        // Avatars are different
        print('Avatar conflict detected');
        return AvatarSyncResult(
          status: AvatarSyncStatus.conflict,
          serverConfig: serverConfig,
          localConfig: getLocalConfig(),
        );
      } else {
        print('Failed to check avatar sync: ${response.statusCode}');
        return null;
      }
    } catch (e, stackTrace) {
      print('Error checking avatar sync: $e');
      await Sentry.captureException(
        e,
        stackTrace: stackTrace,
        hint: Hint.withMap({'context': 'Checking avatar sync'}),
      );
      return null;
    }
  }

  /// Push local avatar config to server (without syncing back)
  Future<bool> pushAvatarToServer() async {
    try {
      final config = getLocalConfig();
      await _syncToServer(config);
      print('Avatar pushed to server successfully');
      return true;
    } catch (e) {
      print('Error pushing avatar to server: $e');
      return false;
    }
  }
}

/// Result of avatar sync check
class AvatarSyncResult {
  final AvatarSyncStatus status;
  final Map<String, dynamic>? serverConfig;
  final Map<String, dynamic>? localConfig;

  AvatarSyncResult({required this.status, this.serverConfig, this.localConfig});
}

/// Status of avatar sync
enum AvatarSyncStatus {
  synced, // Avatars are the same
  push, // Server has null avatar, push local
  conflict, // Avatars are different, need user choice
}
