import 'dart:convert';

class LaunchSignal {
  final String? link;
  final String? activationToken;

  const LaunchSignal({this.link, this.activationToken});

  String encode() =>
      jsonEncode({'link': link, 'activationToken': activationToken});

  static LaunchSignal decode(String value) {
    try {
      final decoded = jsonDecode(value);
      if (decoded is Map<String, dynamic>) {
        return LaunchSignal(
          link: decoded['link'] is String ? decoded['link'] as String : null,
          activationToken: decoded['activationToken'] is String
              ? decoded['activationToken'] as String
              : null,
        );
      }
    } on FormatException catch (_) {}
    return LaunchSignal(link: value);
  }
}
