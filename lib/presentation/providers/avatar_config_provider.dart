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
  static final AvatarConfigProvider _instance = AvatarConfigProvider._internal();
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
  Avataaars generateAvatarWithFeatures({int? size, int? radius, Color? backgroundColor}) {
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

  Avataaars generateAvatar({int? size, int? radius, Color? backgroundColor, seed = ''}) {
    return Avataaars(seed: seed, size: size ?? 200, radius: radius ?? 0, backgroundColor: backgroundColor);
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

        _top = AvataaarsTop.values.firstWhere((e) => e.value == config['top'], orElse: () => AvataaarsTop.shortFlat);

        final skinColorValue = config['skinColor'];
        _skinColor = skinColorValue is String ? _hexToColor(skinColorValue) : Color(skinColorValue ?? 0xFFFFDBB5);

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
        _hairColor = hairColorValue is String ? _hexToColor(hairColorValue) : Color(hairColorValue ?? 0xFF4A312C);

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
      await Sentry.captureException(e, stackTrace: stackTrace, hint: Hint.withMap({'context': 'Saving avatar config'}));
    }
  }

  // Sync avatar configuration to server
  Future<void> _syncToServer(Map<String, dynamic> config) async {
    try {
      final server = SelectedServer.server;
      if (server == null) return; // No server selected

      // Build base URL
      String baseUrl;
      if ((server.protocol == 'https' && server.port == 443) || (server.protocol == 'http' && server.port == 80)) {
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

  // Load avatar configuration from server
  Future<void> loadFromServer() async {
    try {
      final server = SelectedServer.server;
      if (server == null) return; // No server selected

      // Build base URL
      String baseUrl;
      if ((server.protocol == 'https' && server.port == 443) || (server.protocol == 'http' && server.port == 80)) {
        baseUrl = '${server.protocol}://${server.ipAddress}';
      } else {
        baseUrl = '${server.protocol}://${server.ipAddress}:${server.port}';
      }

      // Send GET request to fetch user data
      final token = await _authService.getToken();
      final response = await http.get(
        Uri.parse('$baseUrl/api/user'),
        headers: {'Accept': 'application/json', if (token != null) 'Authorization': 'Bearer $token'},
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
                  orElse: () => _accessories ?? AvataaarsAccessories.prescription02,
                )
              : null;

          if (config['accessoriesColor'] != null) {
            final value = config['accessoriesColor'];
            _accessoriesColor = value is String ? _hexToColor(value) : Color(value);
          }

          _top = AvataaarsTop.values.firstWhere((e) => e.value == config['top'], orElse: () => _top);

          if (config['skinColor'] != null) {
            final value = config['skinColor'];
            _skinColor = value is String ? _hexToColor(value) : Color(value);
          }

          _mouth = AvataaarsMouth.values.firstWhere((e) => e.value == config['mouth'], orElse: () => _mouth);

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
              _backgroundColor = colorHex is String ? _hexToColor(colorHex) : Color(colorHex);
            } else if (value is String) {
              _backgroundColor = _hexToColor(value);
            } else if (value is int) {
              _backgroundColor = Color(value);
            }
          }

          _eyes = AvataaarsEyes.values.firstWhere((e) => e.value == config['eyes'], orElse: () => _eyes);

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
}
