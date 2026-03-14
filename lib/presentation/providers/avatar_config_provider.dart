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
  SharedPreferences? prefs;

  final AuthService _authService = AuthService();

  AvatarConfigProvider._internal() {
    _loadFromLocalStorage();
  }

  static const String _storageKey = 'avatar_config';
  static const String _avatarUrlOverrideKey = 'avatar_url_override';
  String? _avatarUrlOverride;

  // Helper function to convert Color to hex string
  String _colorToHex(Color color) {
    return color.toARGB32().toRadixString(16).padLeft(8, '0').substring(2);
  }

  // Helper function to parse hex string to Color
  // Stored as 6-char RGB hex (no alpha), so prepend 'ff' for full opacity.
  Color _hexToColor(String hex) {
    final normalized = hex.startsWith('#') ? hex.substring(1) : hex;
    final argbHex = normalized.length == 6 ? 'ff$normalized' : normalized;
    return Color(int.parse(argbHex, radix: 16));
  }

  // Current avatar configuration
  AvataaarsEyebrows? _eyebrows;
  AvataaarsAccessories? _accessories;
  Color? _accessoriesColor;
  AvataaarsTop? _top;
  Color? _skinColor;
  AvataaarsMouth? _mouth;
  AvataarasFacialHair? _facialHair;
  Color? _facialHairColor;
  Color? _hairColor;
  Color? _hatColor;
  AvataaarsClothing? _clothing;
  AvataaarsClothingGraphic? _clothingGraphic;
  Color? _clothesColor;
  Color? _backgroundColor;
  AvataaarsEyes? _eyes;

  // Getters
  AvataaarsEyebrows? get eyebrows => _eyebrows;
  AvataaarsAccessories? get accessories => _accessories;
  Color? get accessoriesColor => _accessoriesColor;
  AvataaarsTop? get top => _top;
  Color? get skinColor => _skinColor;
  AvataaarsMouth? get mouth => _mouth;
  AvataarasFacialHair? get facialHair => _facialHair;
  Color? get facialHairColor => _facialHairColor;
  Color? get hairColor => _hairColor;
  Color? get hatColor => _hatColor;
  AvataaarsClothing? get clothing => _clothing;
  AvataaarsClothingGraphic? get clothingGraphic => _clothingGraphic;
  Color? get clothesColor => _clothesColor;
  Color? get backgroundColor => _backgroundColor;
  AvataaarsEyes? get eyes => _eyes;

  // Create Avataaars object from current configuration
  Avataaars generateAvatarWithFeatures({int? size, int? radius, Color? backgroundColor, String? seed}) {
    final String? username = prefs?.getString('user_name');
    return Avataaars(
      seed: seed ?? username ?? '',
      size: size ?? 200,
      radius: radius ?? 0,
      eyebrows: _eyebrows,
      accessories: _accessories,
      accessoriesColor: _accessoriesColor,
      top: _top,
      skinColor: _skinColor,
      mouth: _mouth,
      facialHair: _facialHair,
      facialHairColor: _facialHairColor,
      hairColor: _hairColor,
      hatColor: _hatColor,
      clothing: _clothing,
      clothingGraphic: _clothingGraphic,
      clothesColor: _clothesColor,
      backgroundColor: backgroundColor,
      eyes: _eyes,
    );
  }

  Avataaars generateAvatar({int? size, int? radius, Color? backgroundColor, String? seed}) {
    final String? username = prefs?.getString('user_name');
    return Avataaars(
      seed: seed ?? username ?? '',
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

  void setFacialHairColor(Color value) {
    _facialHairColor = value;
    notifyListeners();
    _saveToLocalStorage();
  }

  void setHairColor(Color value) {
    _hairColor = value;
    notifyListeners();
    _saveToLocalStorage();
  }

  void setHatColor(Color value) {
    _hatColor = value;
    notifyListeners();
    _saveToLocalStorage();
  }

  void setClothing(AvataaarsClothing value) {
    _clothing = value;
    notifyListeners();
    _saveToLocalStorage();
  }

  void setClothingGraphic(AvataaarsClothingGraphic? value) {
    _clothingGraphic = value;
    notifyListeners();
    _saveToLocalStorage();
  }

  void setClothesColor(Color value) {
    _clothesColor = value;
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
      prefs = await SharedPreferences.getInstance();
      final jsonString = prefs!.getString(_storageKey);
      final overrideUrl = prefs!.getString(_avatarUrlOverrideKey);
      if (overrideUrl != null && overrideUrl.trim().isNotEmpty) {
        _avatarUrlOverride = overrideUrl.trim();
      }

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

        final facialHairColorValue = config['facialHairColor'];
        _facialHairColor = facialHairColorValue is String
            ? _hexToColor(facialHairColorValue)
            : (facialHairColorValue != null ? Color(facialHairColorValue) : null);

        final hairColorValue = config['hairColor'];
        _hairColor = hairColorValue is String ? _hexToColor(hairColorValue) : Color(hairColorValue ?? 0xFF4A312C);

        final hatColorValue = config['hatColor'];
        _hatColor = hatColorValue is String
            ? _hexToColor(hatColorValue)
            : (hatColorValue != null ? Color(hatColorValue) : null);

        _clothing = AvataaarsClothing.values.firstWhere(
          (e) => e.value == config['clothing'],
          orElse: () => AvataaarsClothing.hoodie,
        );

        final clothingGraphicValue = config['clothingGraphic'];
        _clothingGraphic = clothingGraphicValue != null
            ? AvataaarsClothingGraphic.values.firstWhere(
                (e) => e.value == clothingGraphicValue,
                orElse: () => AvataaarsClothingGraphic.skull,
              )
            : null;

        final clothesColorValue = config['clothesColor'];
        _clothesColor = clothesColorValue is String
            ? _hexToColor(clothesColorValue)
            : Color(clothesColorValue ?? 0xFF3C4F5C);

        // backgroundColor is intentionally NOT loaded from prefs.
        // It is always theme-driven at runtime via notifyThemeChanged().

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

  /// Called whenever the app theme changes.
  /// Updates [_backgroundColor] in-memory only — synchronously, no server call.
  /// The new color will be included automatically the next time any avatar
  /// feature is edited (which triggers _saveToLocalStorage → _syncToServer).
  void notifyThemeChanged(Color primaryContainer) {
    _backgroundColor = primaryContainer;
  }

  // Save avatar configuration to local storage
  Future<void> _saveToLocalStorage() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final config = {
        'eyebrows': _eyebrows?.value,
        'accessories': _accessories?.value,
        'accessoriesColor': _accessoriesColor != null ? _colorToHex(_accessoriesColor!) : null,
        'top': _top?.value,
        'skinColor': _skinColor != null ? _colorToHex(_skinColor!) : null,
        'mouth': _mouth?.value,
        'facialHair': _facialHair?.value,
        'facialHairColor': _facialHairColor != null ? _colorToHex(_facialHairColor!) : null,
        'hairColor': _hairColor != null ? _colorToHex(_hairColor!) : null,
        'hatColor': _hatColor != null ? _colorToHex(_hatColor!) : null,
        'clothing': _clothing?.value,
        'clothingGraphic': _clothingGraphic?.value,
        'clothesColor': _clothesColor != null ? _colorToHex(_clothesColor!) : null,
        'eyes': _eyes?.value,
      };

      await prefs.setString(_storageKey, jsonEncode(config));
      _avatarUrlOverride = null;
      await prefs.remove(_avatarUrlOverrideKey);

      // Also sync to server
      await _syncToServer();
    } catch (e, stackTrace) {
      print('Error saving avatar config: $e');
      await Sentry.captureException(e, stackTrace: stackTrace, hint: Hint.withMap({'context': 'Saving avatar config'}));
    }
  }

  // Sync avatar URL to server
  Future<bool> _syncToServer() async {
    try {
      final server = SelectedServer.server;
      if (server == null) return false; // No server selected

      final token = await _authService.getToken();
      if (token == null || token.isEmpty) {
        print('Cannot sync avatar URL: auth token is not available');
        return false;
      }

      final currentUser = _authService.currentUser;
      final userNameFromPrefs = prefs?.getString('user_name');
      final userIdentifiers = <String>{
        if (currentUser?.id != null) currentUser!.id.toString(),
        if (currentUser?.name != null && currentUser!.name.trim().isNotEmpty) currentUser.name.trim(),
        if (userNameFromPrefs != null && userNameFromPrefs.trim().isNotEmpty) userNameFromPrefs.trim(),
      }.toList();

      if (userIdentifiers.isEmpty) {
        print('Cannot sync avatar URL: no user identifier is available');
        return false;
      }

      // Build base URL
      String baseUrl;
      if ((server.protocol == 'https' && server.port == 443) || (server.protocol == 'http' && server.port == 80)) {
        baseUrl = '${server.protocol}://${server.ipAddress}';
      } else {
        baseUrl = '${server.protocol}://${server.ipAddress}:${server.port}';
      }

      // Build avatar URL from current effective local state (includes URL override when server avatar is selected)
      final avatarUrl = _buildLocalAvatarUrl();

      // Send PUT request to update avatar URL (retry with alternate user identifiers if needed)
      for (final userIdentifier in userIdentifiers) {
        final encodedUser = Uri.encodeComponent(userIdentifier);
        final response = await http.put(
          Uri.parse('$baseUrl/api/users/$encodedUser/avatar'),
          headers: {'Content-Type': 'application/json', 'Accept': 'application/json', 'Authorization': 'Bearer $token'},
          body: jsonEncode({'avatar_url': avatarUrl}),
        );

        if (response.statusCode >= 200 && response.statusCode < 300) {
          print('Avatar URL synced to server successfully for user: $userIdentifier');
          return true;
        }

        print('Avatar URL sync attempt failed for user "$userIdentifier": ${response.statusCode} ${response.body}');
      }

      return false;
    } catch (e, stackTrace) {
      print('Error syncing avatar URL to server: $e');
      await Sentry.captureException(
        e,
        stackTrace: stackTrace,
        hint: Hint.withMap({'context': 'Syncing avatar to server'}),
      );
      return false;
    }
  }

  String _normalizeAvatarUrl(String url) {
    final uri = Uri.tryParse(url.trim());
    if (uri == null) return url.trim();

    final sortedQueryEntries = uri.queryParametersAll.entries.toList()..sort((a, b) => a.key.compareTo(b.key));

    final sortedQuery = <String, dynamic>{
      for (final entry in sortedQueryEntries)
        entry.key: entry.value.length <= 1 ? (entry.value.isEmpty ? '' : entry.value.first) : entry.value,
    };

    final normalized = uri.replace(
      path: uri.path.endsWith('/') && uri.path.length > 1 ? uri.path.substring(0, uri.path.length - 1) : uri.path,
      queryParameters: sortedQuery.isEmpty ? null : sortedQuery,
    );

    return normalized.toString();
  }

  String _resolveAvatarUrl(String rawUrl, String baseUrl) {
    final trimmed = rawUrl.trim();
    final parsed = Uri.tryParse(trimmed);
    if (parsed == null) return trimmed;

    if (parsed.hasScheme) {
      return parsed.toString();
    }

    final baseUri = Uri.parse(baseUrl.endsWith('/') ? baseUrl : '$baseUrl/');
    return baseUri.resolveUri(parsed).toString();
  }

  String _buildLocalAvatarUrl() {
    if (_avatarUrlOverride != null && _avatarUrlOverride!.trim().isNotEmpty) {
      return _avatarUrlOverride!.trim();
    }

    final persistedOverride = prefs?.getString(_avatarUrlOverrideKey);
    if (persistedOverride != null && persistedOverride.trim().isNotEmpty) {
      return persistedOverride.trim();
    }

    final avatar = generateAvatarWithFeatures(backgroundColor: _backgroundColor);
    return DiceBearAvatarService.generateUrl(avatar);
  }

  /// Check if server avatar URL is null or empty
  bool _isServerAvatarNull(String? serverAvatarUrl) {
    return serverAvatarUrl == null || serverAvatarUrl.trim().isEmpty;
  }

  /// Compare current local avatar URL with server avatar URL
  /// Returns true if they are the same
  bool _areAvatarsEqual(String serverAvatarUrl) {
    try {
      final localAvatarUrl = _buildLocalAvatarUrl();
      final normalizedLocal = _normalizeAvatarUrl(localAvatarUrl);
      final normalizedServer = _normalizeAvatarUrl(serverAvatarUrl);
      return normalizedLocal == normalizedServer;
    } catch (e) {
      print('Error comparing avatars: $e');
      return false;
    }
  }

  /// Returns true if the only parameter difference between the local and server
  /// avatar URLs is [backgroundColor]. Used to auto-push the client theme color
  /// without surfacing a conflict dialog.
  ///
  /// Avatar params are base64url-encoded JSON in the `q` query parameter, so
  /// we decode both blobs and compare them with [backgroundColor] stripped out.
  bool _isOnlyBackgroundDifferent(String localUrl, String serverUrl) {
    try {
      Map<String, dynamic>? decodeQ(String url) {
        final q = Uri.tryParse(url.trim())?.queryParameters['q'];
        if (q == null || q.isEmpty) return null;
        var normalized = q.replaceAll('-', '+').replaceAll('_', '/');
        final padding = normalized.length % 4;
        if (padding > 0) normalized = normalized.padRight(normalized.length + (4 - padding), '=');
        final decoded = jsonDecode(utf8.decode(base64Decode(normalized)));
        return decoded is Map<String, dynamic> ? decoded : null;
      }

      final localParams = decodeQ(localUrl);
      final serverParams = decodeQ(serverUrl);
      if (localParams == null || serverParams == null) return false;

      localParams.remove('backgroundColor');
      serverParams.remove('backgroundColor');

      return jsonEncode(localParams) == jsonEncode(serverParams);
    } catch (e) {
      return false;
    }
  }

  /// Get current local avatar URL
  String getLocalAvatarUrl() {
    return _buildLocalAvatarUrl();
  }

  dynamic _firstParamValue(dynamic value) {
    if (value is List && value.isNotEmpty) {
      return value.first;
    }
    return value;
  }

  String? _stringParam(Map<String, dynamic> config, String key) {
    final value = _firstParamValue(config[key]);
    if (value == null) return null;
    return value.toString();
  }

  Color? _colorParam(Map<String, dynamic> config, String key) {
    final value = _stringParam(config, key);
    if (value == null || value.isEmpty) return null;
    return _hexToColor(value);
  }

  Future<void> _persistCurrentLocalConfig() async {
    prefs ??= await SharedPreferences.getInstance();
    final config = {
      'eyebrows': _eyebrows?.value,
      'accessories': _accessories?.value,
      'accessoriesColor': _accessoriesColor != null ? _colorToHex(_accessoriesColor!) : null,
      'top': _top?.value,
      'skinColor': _skinColor != null ? _colorToHex(_skinColor!) : null,
      'mouth': _mouth?.value,
      'facialHair': _facialHair?.value,
      'facialHairColor': _facialHairColor != null ? _colorToHex(_facialHairColor!) : null,
      'hairColor': _hairColor != null ? _colorToHex(_hairColor!) : null,
      'hatColor': _hatColor != null ? _colorToHex(_hatColor!) : null,
      'clothing': _clothing?.value,
      'clothingGraphic': _clothingGraphic?.value,
      'clothesColor': _clothesColor != null ? _colorToHex(_clothesColor!) : null,
      'eyes': _eyes?.value,
    };
    await prefs!.setString(_storageKey, jsonEncode(config));
  }

  bool _applyAvatarConfigFromUrl(String serverAvatarUrl) {
    final uri = Uri.tryParse(serverAvatarUrl);
    final encoded = uri?.queryParameters['q'];
    if (encoded == null || encoded.isEmpty) return false;

    try {
      var normalized = encoded.replaceAll('-', '+').replaceAll('_', '/');
      final padding = normalized.length % 4;
      if (padding > 0) {
        normalized = normalized.padRight(normalized.length + (4 - padding), '=');
      }

      final decodedJson = utf8.decode(base64Decode(normalized));
      final raw = jsonDecode(decodedJson);
      if (raw is! Map<String, dynamic>) return false;

      final eyebrows = _stringParam(raw, 'eyebrows');
      if (eyebrows != null) {
        _eyebrows = AvataaarsEyebrows.values.firstWhere(
          (e) => e.value == eyebrows,
          orElse: () => _eyebrows ?? AvataaarsEyebrows.defaultNatural,
        );
      }

      final accessories = _stringParam(raw, 'accessories');
      _accessories = accessories != null
          ? AvataaarsAccessories.values.firstWhere(
              (e) => e.value == accessories,
              orElse: () => _accessories ?? AvataaarsAccessories.prescription02,
            )
          : null;

      final top = _stringParam(raw, 'top');
      if (top != null) {
        _top = AvataaarsTop.values.firstWhere((e) => e.value == top, orElse: () => _top ?? AvataaarsTop.shortFlat);
      }

      final mouth = _stringParam(raw, 'mouth');
      if (mouth != null) {
        _mouth = AvataaarsMouth.values.firstWhere(
          (e) => e.value == mouth,
          orElse: () => _mouth ?? AvataaarsMouth.twinkle,
        );
      }

      final clothing = _stringParam(raw, 'clothing');
      if (clothing != null) {
        _clothing = AvataaarsClothing.values.firstWhere(
          (e) => e.value == clothing,
          orElse: () => _clothing ?? AvataaarsClothing.hoodie,
        );
      }

      final clothingGraphic = _stringParam(raw, 'clothingGraphic');
      _clothingGraphic = clothingGraphic != null
          ? AvataaarsClothingGraphic.values.firstWhere(
              (e) => e.value == clothingGraphic,
              orElse: () => _clothingGraphic ?? AvataaarsClothingGraphic.skull,
            )
          : null;

      final eyes = _stringParam(raw, 'eyes');
      if (eyes != null) {
        _eyes = AvataaarsEyes.values.firstWhere(
          (e) => e.value == eyes,
          orElse: () => _eyes ?? AvataaarsEyes.defaultStyle,
        );
      }

      final facialHair = _stringParam(raw, 'facialHair');
      _facialHair = facialHair != null
          ? AvataarasFacialHair.values.firstWhere(
              (e) => e.value == facialHair,
              orElse: () => _facialHair ?? AvataarasFacialHair.beardLight,
            )
          : null;

      _skinColor = _colorParam(raw, 'skinColor') ?? _skinColor;
      _hairColor = _colorParam(raw, 'hairColor') ?? _hairColor;
      _hatColor = _colorParam(raw, 'hatColor') ?? _hatColor;
      _clothesColor = _colorParam(raw, 'clothesColor') ?? _clothesColor;
      _accessoriesColor = _colorParam(raw, 'accessoriesColor') ?? _accessoriesColor;
      _facialHairColor = _colorParam(raw, 'facialHairColor') ?? _facialHairColor;
      _backgroundColor = _colorParam(raw, 'backgroundColor') ?? _backgroundColor;

      return true;
    } catch (e) {
      print('Failed to decode avatar config from URL: $e');
      return false;
    }
  }

  /// Apply server avatar URL locally (used when user chooses server avatar)
  Future<void> applyServerConfig(String serverAvatarUrl) async {
    final normalized = _normalizeAvatarUrl(serverAvatarUrl);
    _avatarUrlOverride = normalized;
    prefs ??= await SharedPreferences.getInstance();
    await prefs!.setString(_avatarUrlOverrideKey, normalized);

    final decodedAndApplied = _applyAvatarConfigFromUrl(normalized);
    if (decodedAndApplied) {
      await _persistCurrentLocalConfig();
    }

    notifyListeners();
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
            orElse: () => _eyebrows ?? AvataaarsEyebrows.defaultNatural,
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
            orElse: () => _top ?? AvataaarsTop.shortFlat,
          );

          if (config['skinColor'] != null) {
            final value = config['skinColor'];
            _skinColor = value is String ? _hexToColor(value) : Color(value);
          }

          _mouth = AvataaarsMouth.values.firstWhere(
            (e) => e.value == config['mouth'],
            orElse: () => _mouth ?? AvataaarsMouth.twinkle,
          );

          final facialHairValue = config['facialHair'];
          _facialHair = facialHairValue != null
              ? AvataarasFacialHair.values.firstWhere(
                  (e) => e.value == facialHairValue,
                  orElse: () => _facialHair ?? AvataarasFacialHair.beardLight,
                )
              : null;

          if (config['facialHairColor'] != null) {
            final value = config['facialHairColor'];
            _facialHairColor = value is String ? _hexToColor(value) : Color(value);
          }

          if (config['hairColor'] != null) {
            final value = config['hairColor'];
            _hairColor = value is String ? _hexToColor(value) : Color(value);
          }

          if (config['hatColor'] != null) {
            final value = config['hatColor'];
            _hatColor = value is String ? _hexToColor(value) : Color(value);
          }

          _clothing = AvataaarsClothing.values.firstWhere(
            (e) => e.value == config['clothing'],
            orElse: () => _clothing ?? AvataaarsClothing.hoodie,
          );

          final clothingGraphicValue = config['clothingGraphic'];
          _clothingGraphic = clothingGraphicValue != null
              ? AvataaarsClothingGraphic.values.firstWhere(
                  (e) => e.value == clothingGraphicValue,
                  orElse: () => AvataaarsClothingGraphic.skull,
                )
              : null;

          if (config['clothesColor'] != null) {
            final value = config['clothesColor'];
            _clothesColor = value is String ? _hexToColor(value) : Color(value);
          }

          // backgroundColor is intentionally not loaded from server — it is
          // always theme-driven at runtime via notifyThemeChanged().

          _eyes = AvataaarsEyes.values.firstWhere(
            (e) => e.value == config['eyes'],
            orElse: () => _eyes ?? AvataaarsEyes.defaultStyle,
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
        final dynamic avatarUrlData =
            userData['avatar_url'] ??
            ((userData['data'] is Map<String, dynamic>) ? userData['data']['avatar_url'] : null);
        final String? serverAvatarUrl = avatarUrlData is String ? _resolveAvatarUrl(avatarUrlData, baseUrl) : null;

        // Check if server avatar is null
        if (_isServerAvatarNull(serverAvatarUrl)) {
          print('Server avatar is null, will push local avatar');
          return AvatarSyncResult(status: AvatarSyncStatus.push, serverAvatarUrl: serverAvatarUrl);
        }

        // Check if avatars are the same
        if (_areAvatarsEqual(serverAvatarUrl!)) {
          print('Avatars are already synced');
          return AvatarSyncResult(status: AvatarSyncStatus.synced, serverAvatarUrl: serverAvatarUrl);
        }

        // Avatars are different — check if only the background color changed
        final localUrl = getLocalAvatarUrl();
        if (_isOnlyBackgroundDifferent(localUrl, serverAvatarUrl!)) {
          print('Avatar differs only in backgroundColor — pushing local background to server');
          return AvatarSyncResult(status: AvatarSyncStatus.push, serverAvatarUrl: serverAvatarUrl);
        }

        print('Avatar conflict detected');
        return AvatarSyncResult(
          status: AvatarSyncStatus.conflict,
          serverAvatarUrl: serverAvatarUrl,
          localAvatarUrl: localUrl,
        );
      } else {
        print('Failed to check avatar sync: ${response.statusCode}');
        return null;
      }
    } catch (e, stackTrace) {
      print('Error checking avatar sync: $e');
      await Sentry.captureException(e, stackTrace: stackTrace, hint: Hint.withMap({'context': 'Checking avatar sync'}));
      return null;
    }
  }

  /// Push local avatar config to server (without syncing back)
  Future<bool> pushAvatarToServer() async {
    try {
      final success = await _syncToServer();
      if (success) {
        print('Avatar pushed to server successfully');
      }
      return success;
    } catch (e) {
      print('Error pushing avatar to server: $e');
      return false;
    }
  }
}

/// Result of avatar sync check
class AvatarSyncResult {
  final AvatarSyncStatus status;
  final String? serverAvatarUrl;
  final String? localAvatarUrl;

  AvatarSyncResult({required this.status, this.serverAvatarUrl, this.localAvatarUrl});
}

/// Status of avatar sync
enum AvatarSyncStatus {
  synced, // Avatars are the same
  push, // Server has null avatar, push local
  conflict, // Avatars are different, need user choice
}
