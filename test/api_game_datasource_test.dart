import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lannexus/data/datasources/api_game_datasource.dart';

void main() {
  test('fetches all pages and maps the new server game resource', () async {
    final requests = <Uri>[];
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      requests.add(request.uri);
      final page = int.parse(request.uri.queryParameters['page']!);
      final body = page == 1
          ? {
              'items': [
                {
                  'id': 'game-1',
                  'steamAppId': '123',
                  'name': 'First Game',
                  'icon': '/uploads/games/icon.png',
                  'archive': '/uploads/games/archives/game.zip',
                  'needsKey': false,
                  'install': 'install script',
                  'play': 'play script',
                },
              ],
              'meta': {'totalPages': 2},
            }
          : {
              'items': [
                {
                  'id': 'game-2',
                  'name': 'Second Game',
                  'headerImage': 'https://cdn.example.test/header.png',
                  'needsKey': true,
                },
              ],
              'meta': {'totalPages': 2},
            };
      request.response.headers.contentType = ContentType.json;
      request.response.write(jsonEncode(body));
      await request.response.close();
    });

    final baseUrl = 'http://127.0.0.1:${server.port}';
    final dataSource = ApiGameDataSource(baseUrl: baseUrl);
    try {
      final games = await dataSource.fetchGames();

      expect(games, hasLength(2));
      expect(games.first.id, 'game-1');
      expect(games.first.gameID, '123');
      expect(games.first.icon, '$baseUrl/uploads/games/icon.png');
      expect(games.first.archives, '$baseUrl/uploads/games/archives/game.zip');
      expect(games.first.installScript, 'install script');
      expect(games.first.playScript, 'play script');
      expect(games.last.id, 'game-2');
      expect(games.last.headerImage, 'https://cdn.example.test/header.png');
      expect(games.last.needKeys, isTrue);
      expect(requests, hasLength(2));
      expect(requests.map((uri) => uri.path), everyElement('/api/v1/games'));
      expect(
        requests.map((uri) => uri.queryParameters['perPage']),
        everyElement('100'),
      );
      expect(requests.map((uri) => uri.queryParameters['page']), ['1', '2']);
    } finally {
      dataSource.dispose();
      await server.close(force: true);
    }
  });
}
