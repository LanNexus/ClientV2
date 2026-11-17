import 'dart:convert';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lannexus/data/services/dicebear_avatar_service.dart';

void main() {
  const avatar = Avataaars(
    seed: 'LAN player',
    size: 128,
    radius: 25,
    rotate: Rotate.rotate90,
    flip: true,
    backgroundColor: Color(0xff123456),
    eyes: AvataaarsEyes.happy,
    clothingGraphic: AvataaarsClothingGraphic.lanNexus,
  );

  test('uses the connected server PNG endpoint and base64url options', () {
    final uri = Uri.parse(DiceBearAvatarService.generateUrl(avatar, serverOrigin: 'https://lan.example:8443'));
    expect(uri.origin, 'https://lan.example:8443');
    expect(uri.path, '/api/v1/avatars/avataaars.png');
    final encoded = uri.queryParameters['q']!;
    expect(encoded, matches(RegExp(r'^[A-Za-z0-9_-]+$')));
    final options = jsonDecode(utf8.decode(base64Url.decode(base64Url.normalize(encoded))));
    expect(options, {
      'seed': 'LAN player',
      'backgroundColor': ['123456'],
      'eyes': ['happy'],
      'clothingGraphic': ['lannexus'],
      'style': 'circle',
      'size': 128,
      'radius': 25,
      'rotate': 90,
      'flip': true,
    });
  });

  test('switches avatar origin without changing the user profile', () {
    final first = Uri.parse(DiceBearAvatarService.generateUrl(avatar, serverOrigin: 'http://192.168.1.2:3000'));
    final second = Uri.parse(DiceBearAvatarService.generateUrl(avatar, serverOrigin: 'https://another-lan.example'));
    expect(first.origin, 'http://192.168.1.2:3000');
    expect(second.origin, 'https://another-lan.example');
    expect(first.queryParameters, second.queryParameters);
  });

  test('keeps other avatar styles on their existing renderer', () {
    final uri = Uri.parse(
      DiceBearAvatarService.generateUrl(const Bottts(seed: 'Robot'), serverOrigin: 'https://lan.example'),
    );
    expect(uri.host, 'api.dicebear.com');
    expect(uri.path, '/9.x/bottts/svg');
  });

  test('keeps offline avatar previews working without the old LAN hostname', () {
    final uri = Uri.parse(DiceBearAvatarService.generateUrl(avatar));
    expect(uri.host, 'api.dicebear.com');
    expect(uri.path, '/9.x/avataaars/svg');
  });
}
