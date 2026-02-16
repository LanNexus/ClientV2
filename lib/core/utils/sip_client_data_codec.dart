import 'dart:convert';

class SipClientDataCodec {
  static String normalizeBase64(String value) {
    final unquoted = value.replaceAll('"', '').replaceAll("'", '').trim();
    final compact = unquoted.replaceAll(RegExp(r'\s+'), '');
    final standardAlphabet = compact.replaceAll('-', '+').replaceAll('_', '/');
    final remainder = standardAlphabet.length % 4;
    if (remainder == 0) {
      return standardAlphabet;
    }
    final paddingNeeded = 4 - remainder;
    return '$standardAlphabet${'=' * paddingNeeded}';
  }

  static String? decodeBase64Utf8(String? encoded) {
    if (encoded == null || encoded.trim().isEmpty) {
      return null;
    }

    try {
      return utf8.decode(base64.decode(normalizeBase64(encoded)));
    } catch (_) {
      return null;
    }
  }

  static Map<String, dynamic>? decodeJsonMap(String? jsonString) {
    if (jsonString == null || jsonString.isEmpty) {
      return null;
    }

    try {
      final decoded = jsonDecode(jsonString);
      if (decoded is Map<String, dynamic>) {
        return decoded;
      }
      if (decoded is Map) {
        return decoded.map((key, value) => MapEntry(key.toString(), value));
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  static Map<String, dynamic>? decodeBase64JsonMap(String? encoded) {
    final decodedString = decodeBase64Utf8(encoded);
    return decodeJsonMap(decodedString);
  }
}
