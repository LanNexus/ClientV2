import 'package:flutter_test/flutter_test.dart';
import 'package:lannexus/core/utils/game_launch_link.dart';

void main() {
  test('accepts a game and canonicalizes its server identity', () {
    final link = GameLaunchLink.parse(
      'lannexus://play?game=abc-123&server=AAAAAAAA-AAAA-4AAA-8AAA-AAAAAAAAAAAA',
    );
    expect(link?.gameId, 'abc-123');
    expect(link?.serverId, 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa');
  });

  test('rejects malformed or ambiguous requests', () {
    for (final value in [
      'lannexus://play?game=a&server=aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa&game=b',
      'lannexus://play?game=a&server=http%3A%2F%2Fexample.test',
      'lannexus://play?game=a%2Fb&server=aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa',
    ]) {
      expect(GameLaunchLink.parse(value), isNull, reason: value);
    }
  });

  test('accepts a distinct selected-server join link', () {
    final link = GameLaunchLink.parse(
      'lannexus://join?game=abc-123&server=aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa&gameServer=123',
    );
    expect(link?.gameId, 'abc-123');
    expect(link?.gameServerId, '123');
    for (final id in ['0', '-1', '01', '9007199254740992', '1%2F2']) {
      expect(
        GameLaunchLink.parse(
          'lannexus://join?game=abc&server=aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa&gameServer=$id',
        ),
        isNull,
      );
    }
    expect(
      GameLaunchLink.parse(
        'lannexus://play?game=abc&server=aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa&gameServer=1',
      ),
      isNull,
    );
  });
}
