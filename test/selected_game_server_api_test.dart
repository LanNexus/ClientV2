import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lannexus/data/datasources/api_game_datasource.dart';
import 'package:lannexus/data/services/auth_service.dart';
import 'package:lannexus/domain/entities/user.dart';

class _Auth implements AuthService {
  @override
  Future<String?> getToken({String? baseUrl}) async => 'test-token';
  @override
  Stream<User?> get userStream => const Stream.empty();
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Adapter implements HttpClientAdapter {
  final Map<String, dynamic> body;
  RequestOptions? request;
  _Adapter(this.body);
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    request = options;
    return ResponseBody.fromString(
      jsonEncode(body),
      200,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('verified lookup uses the selected game and server and accepts plain endpoints', () async {
    final adapter = _Adapter({
      'verified': true,
      'gameId': 'game',
      'serverId': 12,
      'ipAddress': '10.0.0.42',
      'serverPort': 2302,
    });
    final api = ApiGameDataSource(
      baseUrl: 'https://example.test',
      dio: Dio()..httpClientAdapter = adapter,
      authService: _Auth(),
    );
    addTearDown(api.dispose);
    final result = await api.fetchGameServerConnection(
      'game',
      '12',
      verifiedSelection: true,
    );
    expect(adapter.request?.path, '/api/v1/games/game/servers/12/connection');
    expect(adapter.request?.headers['Authorization'], 'Bearer test-token');
    expect(result.ipAddress, '10.0.0.42');
    expect(result.serverPort, 2302);
  });

  test('verified lookup rejects a different server', () async {
    final adapter = _Adapter({
      'verified': true,
      'gameId': 'game',
      'serverId': 13,
      'ipAddress': '10.0.0.42',
      'serverPort': 2302,
    });
    final api = ApiGameDataSource(
      baseUrl: 'https://example.test',
      dio: Dio()..httpClientAdapter = adapter,
      authService: _Auth(),
    );
    addTearDown(api.dispose);
    await expectLater(
      api.fetchGameServerConnection('game', '12', verifiedSelection: true),
      throwsFormatException,
    );
  });
}
