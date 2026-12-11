import 'package:flutter_test/flutter_test.dart';
import 'package:lannexus/core/utils/verified_game_server.dart';

void main() {
  Map<String, dynamic> response() => {
    'verified': true,
    'gameId': 'game',
    'serverId': 12,
    'ipAddress': '192.168.1.4',
    'serverPort': 2302,
  };

  test('accepts verified IPv4 and IPv6 endpoints without a join link', () {
    final server = parseVerifiedGameServer(response(), 'game', '12');
    expect(server.ipAddress, '192.168.1.4');
    expect(server.serverPort, 2302);
    final ipv6 = response()..['ipAddress'] = '2001:db8::1';
    expect(
      parseVerifiedGameServer(ipv6, 'game', '12').ipAddress,
      '2001:db8::1',
    );
  });

  test('rejects unverified, mismatched and malformed endpoints', () {
    for (final change in [
      {'verified': false},
      {'gameId': 'other'},
      {'serverId': 13},
      {'ipAddress': 'example.com'},
      {'ipAddress': '1.2.3.4:80'},
      {'serverPort': 0},
      {'serverPort': 65536},
      {'serverPort': '2302'},
      {'joinLink': ''},
    ]) {
      expect(
        () => parseVerifiedGameServer(response()..addAll(change), 'game', '12'),
        throwsFormatException,
      );
    }
  });
}
