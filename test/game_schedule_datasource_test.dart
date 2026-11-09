import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lannexus/data/datasources/game_schedule_datasource.dart';
import 'package:lannexus/data/services/auth_service.dart';
import 'package:lannexus/data/services/credential_vault.dart';

class _Vault implements CredentialVault {
  @override
  Future<String?> read(String scope) async => null;

  @override
  Future<void> write(String scope, String value) async {}

  @override
  Future<void> delete(String scope) async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final originalHttpOverrides = HttpOverrides.current;
  setUp(() {
    HttpOverrides.global = null;
  });
  tearDown(() {
    HttpOverrides.global = originalHttpOverrides;
  });

  test('fetches paginated events from the selected server API', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final requestUri = Completer<Uri>();
    final subscription = server.listen((request) async {
      requestUri.complete(request.uri);
      request.response.headers.contentType = ContentType.json;
      request.response.write(
        jsonEncode({
          'items': [
            {
              'id': 'e96ced55-219c-42d7-a187-5e268e4d7f0b',
              'name': 'Community night',
              'description': 'Play together',
              'startDate': '2026-11-10T18:00:00.000Z',
              'endDate': '2026-11-10T21:00:00.000Z',
              'activityCount': 2,
              'createdAt': '2026-11-01T12:00:00.000Z',
              'updatedAt': '2026-11-02T12:00:00.000Z',
            },
          ],
          'meta': {'page': 2, 'perPage': 25, 'total': 26, 'totalPages': 2},
        }),
      );
      await request.response.close();
    });
    final baseUrl = 'http://${server.address.address}:${server.port}';
    final dataSource = GameScheduleDataSource(
      baseUrl: baseUrl,
      authService: AuthService.testing(dio: Dio(), vault: _Vault()),
    );

    try {
      final response = await dataSource.fetchGameSchedules(page: 2, perPage: 25);
      final uri = await requestUri.future;

      expect(uri.path, '/api/v1/events');
      expect(uri.queryParameters, {'page': '2', 'perPage': '25'});
      expect(response.data, hasLength(1));
      expect(response.data.single.id, 'e96ced55-219c-42d7-a187-5e268e4d7f0b');
      expect(response.data.single.name, 'Community night');
      expect(response.data.single.activityCount, 2);
      expect(response.data.single.durationMinutes, 180);
      expect(response.meta.currentPage, 2);
      expect(response.meta.lastPage, 2);
      expect(response.meta.perPage, 25);
      expect(response.meta.total, 26);
    } finally {
      dataSource.dispose();
      await subscription.cancel();
      await server.close(force: true);
    }
  });
}
