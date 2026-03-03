import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'dart:convert';

/// Available rotation angles for DiceBear avatars
enum Rotate {
  rotate0(0),
  rotate90(90),
  rotate180(180),
  rotate270(270),
  rotate360(360);

  final int value;
  const Rotate(this.value);
}

/// Base class for all DiceBear avatar configurations
abstract class DiceBearAvatar {
  final String seed;
  final int size;
  final Color? backgroundColor;
  final int radius;
  final Rotate? rotate;
  final bool flip;

  const DiceBearAvatar({
    required this.seed,
    this.size = 200,
    this.backgroundColor,
    this.radius = 0,
    this.rotate,
    this.flip = false,
  });

  /// Get the style name for the avatar
  String get styleName;

  /// Build URL parameters specific to this avatar style
  Map<String, String> buildParams() {
    final params = <String, String>{'seed': seed};

    if (backgroundColor != null) {
      params['backgroundColor'] = _toHex(backgroundColor!);
    }

    if (radius > 0 && radius <= 50) {
      params['radius'] = radius.toString();
    }

    if (rotate != null) {
      params['rotate'] = rotate!.value.toString();
    }

    if (flip) {
      params['flip'] = 'true';
    }

    return params;
  }
}

String _toHex(Color color) {
  return color.toARGB32().toRadixString(16).padLeft(8, '0').substring(2);
}

/// Eyebrows styles specific to Avataaars
enum AvataaarsEyebrows {
  angry('angry'),
  angryNatural('angryNatural'),
  defaultStyle('default'),
  defaultNatural('defaultNatural'),
  flatNatural('flatNatural'),
  frownNatural('frownNatural'),
  raisedExcited('raisedExcited'),
  raisedExcitedNatural('raisedExcitedNatural'),
  sadConcerned('sadConcerned'),
  sadConcernedNatural('sadConcernedNatural'),
  unibrowNatural('unibrowNatural'),
  upDown('upDown'),
  upDownNatural('upDownNatural');

  final String value;
  const AvataaarsEyebrows(this.value);
}

/// Eyes styles specific to Avataaars
enum AvataaarsEyes {
  closed('closed'),
  cry('cry'),
  defaultStyle('default'),
  eyeRoll('eyeRoll'),
  happy('happy'),
  hearts('hearts'),
  side('side'),
  squint('squint'),
  surprised('surprised'),
  wink('wink'),
  winkWacky('winkWacky'),
  xDizzy('xDizzy');

  final String value;
  const AvataaarsEyes(this.value);
}

/// Accessories styles specific to Avataaars
enum AvataaarsAccessories {
  eyepatch('eyepatch'),
  kurt('kurt'),
  prescription01('prescription01'),
  prescription02('prescription02'),
  round('round'),
  sunglasses('sunglasses'),
  wayfarers('wayfarers');

  final String value;
  const AvataaarsAccessories(this.value);
}

/// Facial hair styles specific to Avataaars
enum AvataarasFacialHair {
  beardLight('beardLight'),
  beardMajestic('beardMajestic'),
  beardMedium('beardMedium'),
  moustacheFancy('moustacheFancy'),
  moustacheMagnum('moustacheMagnum');

  final String value;
  const AvataarasFacialHair(this.value);
}

/// Mouth styles specific to Avataaars
enum AvataaarsMouth {
  concerned('concerned'),
  defaultStyle('default'),
  disbelief('disbelief'),
  eating('eating'),
  grimace('grimace'),
  sad('sad'),
  screamOpen('screamOpen'),
  serious('serious'),
  smile('smile'),
  tongue('tongue'),
  twinkle('twinkle'),
  vomit('vomit');

  final String value;
  const AvataaarsMouth(this.value);
}

/// Clothing styles specific to Avataaars
enum AvataaarsClothing {
  blazerAndShirt('blazerAndShirt'),
  blazerAndSweater('blazerAndSweater'),
  collarAndSweater('collarAndSweater'),
  graphicShirt('graphicShirt'),
  hoodie('hoodie'),
  overall('overall'),
  shirtCrewNeck('shirtCrewNeck'),
  shirtScoopNeck('shirtScoopNeck'),
  shirtVNeck('shirtVNeck');

  final String value;
  const AvataaarsClothing(this.value);
}

/// Clothing graphic styles specific to Avataaars
enum AvataaarsClothingGraphic {
  bat('bat'),
  bear('bear'),
  continuum('continuum'),
  cumbia('cumbia'),
  deer('deer'),
  diamond('diamond'),
  hola('hola'),
  lanNexus('lannexus'),
  pizza('pizza'),
  resist('resist'),
  skull('skull'),
  skullOutline('skullOutline');

  final String value;
  const AvataaarsClothingGraphic(this.value);
}

/// Top (hair/hat) styles specific to Avataaars
enum AvataaarsTop {
  bigHair('bigHair'),
  bob('bob'),
  bun('bun'),
  curly('curly'),
  curvy('curvy'),
  dreads('dreads'),
  dreads01('dreads01'),
  dreads02('dreads02'),
  frida('frida'),
  frizzle('frizzle'),
  fro('fro'),
  froBand('froBand'),
  hat('hat'),
  hijab('hijab'),
  longButNotTooLong('longButNotTooLong'),
  miaWallace('miaWallace'),
  shaggy('shaggy'),
  shaggyMullet('shaggyMullet'),
  shavedSides('shavedSides'),
  shortCurly('shortCurly'),
  shortFlat('shortFlat'),
  shortRound('shortRound'),
  shortWaved('shortWaved'),
  sides('sides'),
  straight01('straight01'),
  straight02('straight02'),
  straightAndStrand('straightAndStrand'),
  theCaesar('theCaesar'),
  theCaesarAndSidePart('theCaesarAndSidePart'),
  turban('turban'),
  winterHat1('winterHat1'),
  winterHat02('winterHat02'),
  winterHat03('winterHat03'),
  winterHat04('winterHat04');

  final String value;
  const AvataaarsTop(this.value);
}

/// Avataaars avatar style configuration
class Avataaars extends DiceBearAvatar {
  final AvataaarsEyebrows? eyebrows;
  final AvataaarsEyes? eyes;
  final AvataaarsAccessories? accessories;
  final AvataarasFacialHair? facialHair;
  final AvataaarsMouth? mouth;
  final AvataaarsClothing? clothing;
  final AvataaarsClothingGraphic? clothingGraphic;
  final AvataaarsTop? top;
  final Color? skinColor;
  final Color? hairColor;
  final Color? hatColor;
  final Color? clothesColor;
  final Color? accessoriesColor;
  final Color? facialHairColor;

  const Avataaars({
    required super.seed,
    super.size,
    super.backgroundColor,
    super.radius,
    super.rotate,
    super.flip,
    this.eyebrows,
    this.eyes,
    this.accessories,
    this.facialHair,
    this.mouth,
    this.clothing,
    this.clothingGraphic,
    this.top,
    this.skinColor,
    this.hairColor,
    this.hatColor,
    this.clothesColor,
    this.accessoriesColor,
    this.facialHairColor,
  });

  @override
  String get styleName => 'avataaars';

  @override
  Map<String, String> buildParams() {
    final params = super.buildParams();

    params['style'] = 'circle';

    if (backgroundColor != null) {
      params['backgroundColor'] = _toHex(backgroundColor!);
    }

    if (eyebrows != null) {
      params['eyebrows'] = eyebrows!.value;
    }

    if (eyes != null) {
      params['eyes'] = eyes!.value;
    }

    if (accessories != null) {
      params['accessories'] = accessories!.value;
      params['accessoriesProbability'] = '100';
    }

    if (facialHair != null) {
      params['facialHair'] = facialHair!.value;
      params['facialHairProbability'] = '100';
    }

    if (mouth != null) {
      params['mouth'] = mouth!.value;
    }

    if (clothing != null) {
      params['clothing'] = clothing!.value;
    }

    if (clothingGraphic != null) {
      params['clothingGraphic'] = clothingGraphic!.value;
    }

    if (top != null) {
      params['top'] = top!.value;
      params['topProbability'] = '100';
    }

    if (skinColor != null) {
      params['skinColor'] = _toHex(skinColor!);
    }

    if (hairColor != null) {
      params['hairColor'] = _toHex(hairColor!);
    }

    if (hatColor != null) {
      params['hatColor'] = _toHex(hatColor!);
    }

    if (clothesColor != null) {
      params['clothesColor'] = _toHex(clothesColor!);
    }

    if (accessoriesColor != null) {
      params['accessoriesColor'] = _toHex(accessoriesColor!);
    }

    if (facialHairColor != null) {
      params['facialHairColor'] = _toHex(facialHairColor!);
    }

    return params;
  }
}

/// Avataaars Neutral avatar style configuration
class AvataaarsNeutral extends DiceBearAvatar {
  final AvataaarsEyebrows? eyebrows;
  final AvataaarsEyes? eyes;
  final AvataaarsAccessories? accessories;
  final AvataarasFacialHair? facialHair;
  final AvataaarsMouth? mouth;
  final AvataaarsClothing? clothing;
  final AvataaarsTop? top;
  final String? skinColor;
  final String? hairColor;
  final String? hatColor;
  final String? clothesColor;
  final String? accessoriesColor;

  const AvataaarsNeutral({
    required super.seed,
    super.size,
    super.backgroundColor,
    super.radius,
    super.rotate,
    super.flip,
    this.eyebrows,
    this.eyes,
    this.accessories,
    this.facialHair,
    this.mouth,
    this.clothing,
    this.top,
    this.skinColor,
    this.hairColor,
    this.hatColor,
    this.clothesColor,
    this.accessoriesColor,
  });

  @override
  String get styleName => 'avataaars-neutral';

  @override
  Map<String, String> buildParams() {
    final params = super.buildParams();

    params['style'] = 'circle';

    if (eyebrows != null) {
      params['eyebrows'] = eyebrows!.value;
    }

    if (eyes != null) {
      params['eyes'] = eyes!.value;
    }

    if (accessories != null) {
      params['accessories'] = accessories!.value;
      params['accessoriesProbability'] = '100';
    }

    if (facialHair != null) {
      params['facialHair'] = facialHair!.value;
      params['facialHairProbability'] = '100';
    }

    if (mouth != null) {
      params['mouth'] = mouth!.value;
    }

    if (clothing != null) {
      params['clothing'] = clothing!.value;
    }

    if (top != null) {
      params['top'] = top!.value;
      params['topProbability'] = '100';
    }

    if (skinColor != null) {
      params['skinColor'] = skinColor!;
    }

    if (hairColor != null) {
      params['hairColor'] = hairColor!;
    }

    if (hatColor != null) {
      params['hatColor'] = hatColor!;
    }

    if (clothesColor != null) {
      params['clothesColor'] = clothesColor!;
    }

    if (accessoriesColor != null) {
      params['accessoriesColor'] = accessoriesColor!;
    }

    return params;
  }
}

/// Adventurer avatar style configuration
class Adventurer extends DiceBearAvatar {
  const Adventurer({required super.seed, super.size, super.backgroundColor, super.radius, super.rotate, super.flip});

  @override
  String get styleName => 'adventurer';
}

/// Adventurer Neutral avatar style configuration
class AdventurerNeutral extends DiceBearAvatar {
  const AdventurerNeutral({
    required super.seed,
    super.size,
    super.backgroundColor,
    super.radius,
    super.rotate,
    super.flip,
  });

  @override
  String get styleName => 'adventurer-neutral';
}

/// Bottts avatar style configuration
class Bottts extends DiceBearAvatar {
  const Bottts({required super.seed, super.size, super.backgroundColor, super.radius, super.rotate, super.flip});

  @override
  String get styleName => 'bottts';
}

/// Service for generating DiceBear avatars
class DiceBearAvatarService {
  static const String _baseUrl = 'https://api.dicebear.com/9.x';
  static const String _localAvatarUrl = 'http://avatar-lannexus.local';

  /// Generate a base64url-encoded JSON string for local avatar service
  static String _generateLocalAvatarParams(DiceBearAvatar avatar) {
    final json = <String, dynamic>{};

    // Add seed
    if (avatar.seed.isNotEmpty) {
      json['seed'] = avatar.seed;
    }

    // Add background color
    if (avatar.backgroundColor != null) {
      json['backgroundColor'] = [_toHex(avatar.backgroundColor!)];
    }

    // Add Avataaars-specific params
    if (avatar is Avataaars) {
      if (avatar.eyebrows != null) json['eyebrows'] = [avatar.eyebrows!.value];
      if (avatar.eyes != null) json['eyes'] = [avatar.eyes!.value];
      if (avatar.accessories != null) {
        json['accessories'] = [avatar.accessories!.value];
        json['accessoriesProbability'] = 100;
      }
      if (avatar.facialHair != null) {
        json['facialHair'] = [avatar.facialHair!.value];
        json['facialHairProbability'] = 100;
      }
      if (avatar.facialHairColor != null) {
        json['facialHairColor'] = [_toHex(avatar.facialHairColor!)];
      }
      if (avatar.mouth != null) json['mouth'] = [avatar.mouth!.value];
      if (avatar.clothing != null) json['clothing'] = [avatar.clothing!.value];
      if (avatar.top != null) {
        json['top'] = [avatar.top!.value];
        json['topProbability'] = 100;
      }
      if (avatar.clothingGraphic != null) json['clothingGraphic'] = [avatar.clothingGraphic!.value];

      if (avatar.skinColor != null) json['skinColor'] = [_toHex(avatar.skinColor!)];
      if (avatar.hairColor != null) json['hairColor'] = [_toHex(avatar.hairColor!)];
      if (avatar.hatColor != null) json['hatColor'] = [_toHex(avatar.hatColor!)];
      if (avatar.clothesColor != null) json['clothesColor'] = [_toHex(avatar.clothesColor!)];
      if (avatar.accessoriesColor != null) json['accessoriesColor'] = [_toHex(avatar.accessoriesColor!)];
    }

    json['style'] = 'circle';

    // Convert to base64url
    final jsonStr = jsonEncode(json);
    final bytes = utf8.encode(jsonStr);
    final base64 = base64Encode(bytes);
    // Convert to base64url: replace +/= with -_
    final base64url = base64.replaceAll('+', '-').replaceAll('/', '_').replaceAll(RegExp(r'=+$'), '');

    return base64url;
  }

  /// Generate avatar URL from local avatar service
  static String _generateLocalUrl(DiceBearAvatar avatar) {
    final params = _generateLocalAvatarParams(avatar);
    return '$_localAvatarUrl/avataaars.png?q=$params';
  }

  /// Generate fallback URL from public DiceBear API
  static String _generatePublicUrl(DiceBearAvatar avatar) {
    final params = avatar.buildParams();
    final queryString = params.entries.map((e) => '${e.key}=${Uri.encodeComponent(e.value)}').join('&');
    return '$_baseUrl/${avatar.styleName}/svg?$queryString';
  }

  /// Generate a DiceBear avatar URL from an avatar configuration
  /// For Avataaars, always tries local service first
  static String generateUrl(DiceBearAvatar avatar) {
    // For Avataaars, use local service (will fallback in widget if unavailable)
    if (avatar is Avataaars) {
      return _generateLocalUrl(avatar);
    }

    // For other avatar types, use public DiceBear API
    return _generatePublicUrl(avatar);
  }

  /// Injects (or replaces) the backgroundColor param in a local avatar URL.
  /// The local service uses a base64url-encoded JSON `q` param.
  /// Returns the original URL unchanged if it is not a local avatar URL or
  /// if the `q` param cannot be decoded.
  static String injectBackgroundColor(String avatarUrl, Color color) {
    try {
      final uri = Uri.tryParse(avatarUrl);
      if (uri == null) return avatarUrl;

      // Only modify local avatar-lannexus URLs.
      if (!avatarUrl.startsWith(_localAvatarUrl)) return avatarUrl;

      final qParam = uri.queryParameters['q'];
      if (qParam == null || qParam.isEmpty) return avatarUrl;

      // Decode base64url → JSON.
      final base64Standard = qParam.replaceAll('-', '+').replaceAll('_', '/');
      final padded = base64Standard.padRight((base64Standard.length + 3) ~/ 4 * 4, '=');
      final decoded = utf8.decode(base64Decode(padded));
      final Map<String, dynamic> json = jsonDecode(decoded);

      // Inject background color (6-char hex, no alpha prefix).
      json['backgroundColor'] = [_toHex(color)];

      // Re-encode.
      final newJsonStr = jsonEncode(json);
      final newBytes = utf8.encode(newJsonStr);
      final newBase64 = base64Encode(newBytes);
      final newBase64url = newBase64.replaceAll('+', '-').replaceAll('/', '_').replaceAll(RegExp(r'=+$'), '');

      return uri.replace(queryParameters: {'q': newBase64url}).toString();
    } catch (_) {
      return avatarUrl;
    }
  }

  /// Generate fallback URL for when local service fails
  static String generateFallbackUrl(DiceBearAvatar avatar) {
    return _generatePublicUrl(avatar);
  }

  /// Create an Image widget from an avatar configuration
  static Widget toImage(DiceBearAvatar avatar, {BoxFit fit = BoxFit.cover}) {
    final url = generateUrl(avatar);

    // Check if URL is for PNG (local service) or SVG (public API)
    if (url.contains('.png')) {
      return Image.network(
        url,
        width: avatar.size.toDouble(),
        height: avatar.size.toDouble(),
        fit: fit,
        errorBuilder: (context, error, stackTrace) {
          // If local service fails, fall back to public API
          final fallbackUrl = generateFallbackUrl(avatar);
          return SvgPicture.network(
            fallbackUrl,
            width: avatar.size.toDouble(),
            height: avatar.size.toDouble(),
            fit: fit,
            placeholderBuilder: (context) => SizedBox(
              width: avatar.size.toDouble(),
              height: avatar.size.toDouble(),
              child: const Center(child: CircularProgressIndicator()),
            ),
          );
        },
        loadingBuilder: (context, child, loadingProgress) {
          if (loadingProgress == null) return child;
          return SizedBox(
            width: avatar.size.toDouble(),
            height: avatar.size.toDouble(),
            child: const Center(child: CircularProgressIndicator()),
          );
        },
      );
    } else {
      return SvgPicture.network(
        url,
        width: avatar.size.toDouble(),
        height: avatar.size.toDouble(),
        fit: fit,
        placeholderBuilder: (context) => SizedBox(
          width: avatar.size.toDouble(),
          height: avatar.size.toDouble(),
          child: const Center(child: CircularProgressIndicator()),
        ),
      );
    }
  }

  // Create a circular avatar widget from an avatar configuration
  static Widget toCircularAvatar(DiceBearAvatar avatar, {double? radius}) {
    final avatarRadius = radius ?? (avatar.size / 2);
    return _CachedCircularAvatar(avatar: avatar, radius: avatarRadius);
  }
}

/// Internal widget that caches the avatar SVG and only reloads when parameters change
class _CachedCircularAvatar extends StatefulWidget {
  final DiceBearAvatar avatar;
  final double radius;

  const _CachedCircularAvatar({required this.avatar, required this.radius});

  @override
  State<_CachedCircularAvatar> createState() => _CachedCircularAvatarState();
}

class _CachedCircularAvatarState extends State<_CachedCircularAvatar> {
  late String _currentUrl;
  late Widget _avatarWidget;

  @override
  void initState() {
    super.initState();
    _currentUrl = DiceBearAvatarService.generateUrl(widget.avatar);
    _avatarWidget = _buildAvatar(_currentUrl, widget.radius * 2, widget.radius * 2);
  }

  @override
  void didUpdateWidget(_CachedCircularAvatar oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Check if parameters changed by comparing URLs
    final newUrl = DiceBearAvatarService.generateUrl(widget.avatar);
    if (newUrl != _currentUrl) {
      setState(() {
        _currentUrl = newUrl;
        _avatarWidget = _buildAvatar(_currentUrl, widget.radius * 2, widget.radius * 2);
      });
    }
  }

  Widget _buildAvatar(String url, double width, double height) {
    // Check if URL is for PNG (local service) or SVG (public API)
    if (url.contains('.png')) {
      return Image.network(
        url,
        width: width,
        height: height,
        errorBuilder: (context, error, stackTrace) {
          // If local service fails, fall back to public DiceBear API
          final fallbackUrl = DiceBearAvatarService.generateFallbackUrl(widget.avatar);
          return SvgPicture.network(
            fallbackUrl,
            width: width,
            height: height,
            placeholderBuilder: (context) => Container(
              width: width,
              height: height,
              decoration: BoxDecoration(color: Colors.grey.withValues(alpha: 0.2), shape: BoxShape.circle),
              child: Icon(Icons.person, size: width * 0.5, color: Colors.grey),
            ),
          );
        },
        loadingBuilder: (context, child, loadingProgress) {
          if (loadingProgress == null) return child;
          return Container(
            width: width,
            height: height,
            decoration: BoxDecoration(color: Colors.grey.withValues(alpha: 0.1), shape: BoxShape.circle),
            child: Icon(Icons.person, size: width * 0.5, color: Colors.grey.withValues(alpha: 0.5)),
          );
        },
      );
    } else {
      return SvgPicture.network(
        url,
        width: width,
        height: height,
        fit: BoxFit.cover,
        placeholderBuilder: (context) => Icon(Icons.person, size: 44),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return _avatarWidget;
  }
}
