import 'package:flutter_test/flutter_test.dart';
import 'package:lannexus/core/utils/game_launch_link.dart';

void main() {
  test('Discord join secrets round trip and reject invalid destinations', () {
    const link = GameLaunchLink(
      '4b5c6d7e-1234-4abc-8def-0123456789ab',
      'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa',
      gameServerId: '12',
    );
    final secret = link.toDiscordJoinSecret();
    expect(secret, isNotNull);
    expect(secret, matches(RegExp(r'^[a-zA-Z0-9]+$')));
    final parsed = GameLaunchLink.fromDiscordJoinSecret(secret!);
    expect(parsed?.gameId, link.gameId);
    expect(parsed?.serverId, link.serverId);
    expect(parsed?.gameServerId, '12');
    expect(GameLaunchLink.parse(parsed!.toJoinUri())?.gameServerId, '12');
    expect(GameLaunchLink.fromDiscordJoinSecret('v1|game|bad|12'), isNull);
    expect(
      GameLaunchLink.fromDiscordJoinSecret('v1|game|bad|12|extra'),
      isNull,
    );
    expect(GameLaunchLink.fromDiscordJoinSecret('2${'a' * 32}99'), isNull);
    expect(
      GameLaunchLink(
        'a' * 100,
        link.serverId,
        gameServerId: '12',
      ).toDiscordJoinSecret(),
      isNull,
    );
  });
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
