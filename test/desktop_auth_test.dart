import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:lannexus/data/datasources/api_game_datasource.dart';
import 'package:lannexus/data/services/auth_service.dart';
import 'package:lannexus/data/services/credential_vault.dart';
import 'package:lannexus/domain/entities/user.dart';

const serverId = 'c92b6d84-4b6a-4e31-b6c1-8c19bedebf12';
const otherId = 'b92b6d84-4b6a-4e31-b6c1-8c19bedebf12';
const origin = 'https://games.example';

Map<String, dynamic> policy({String id = serverId, String mode = 'basic'}) => {
  'serverId': id,
  'serverName': 'Games',
  'mode': mode,
  'protocolVersion': 1,
};
Map<String, dynamic> player() => {
  'id': 42,
  'displayName': 'Player',
  'email': null,
  'avatarOptions': {'eyes': 'happy'},
  'role': 'user',
  'themeMode': 'dark',
};
Map<String, dynamic> session([String token = 'session-token']) => {
  'token': token,
  'user': player(),
};

class MemoryVault implements CredentialVault {
  final values = <String, String>{};
  bool failWrites = false;
  @override
  Future<String?> read(String scope) async => values[scope];
  @override
  Future<void> write(String scope, String value) async {
    if (failWrites) throw StateError('Vault unavailable');
    values[scope] = value;
  }

  @override
  Future<void> delete(String scope) async => values.remove(scope);
}

class MockAdapter implements HttpClientAdapter {
  final FutureOr<ResponseBody> Function(RequestOptions) handler;
  final requests = <RequestOptions>[];
  MockAdapter(this.handler);
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    return handler(options);
  }

  @override
  void close({bool force = false}) {}
}

ResponseBody reply(Object data, [int status = 200]) => ResponseBody.fromString(
  jsonEncode(data),
  status,
  headers: {
    Headers.contentTypeHeader: ['application/json'],
  },
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late MemoryVault vault;
  late MockAdapter adapter;
  late AuthService auth;
  late Dio dio;

  void configure(
    FutureOr<ResponseBody> Function(RequestOptions) handler, {
    OpenAuthBrowser? browser,
  }) {
    adapter = MockAdapter(handler);
    dio = Dio()..httpClientAdapter = adapter;
    auth = AuthService.testing(
      dio: dio,
      vault: vault,
      openBrowser: browser ?? (_) async => true,
    );
  }

  setUp(() {
    vault = MemoryVault();
    SharedPreferences.setMockInitialValues({
      'user_name': 'Local player',
      'avatar_config': '{"eyes":"happy"}',
    });
  });

  test('camelCase user DTO does not require legacy machine ID', () {
    final user = User.fromJson(player());
    expect(user.name, 'Player');
    expect(user.email, '');
    expect(user.machineId, '');
    expect(user.avatarConfig, {'eyes': 'happy'});
    expect(user.role, 'user');
    expect(user.themeMode, 'dark');
    expect(user.isAdmin, false);
    expect(User.fromJson({...player(), 'role': 'admin'}).isAdmin, true);
    expect(
      User.fromJson({'id': 1, 'name': 'Old', 'machine_id': 'legacy'}).name,
      'Old',
    );
  });

  test('policy and canonical origin validation fail closed', () {
    expect(AuthService.canonicalOrigin('HTTPS://Games.Example:443/'), origin);
    expect(
      AuthService.canonicalOrigin('http://[::1]:3000/'),
      'http://[::1]:3000',
    );
    for (final url in [
      'https://user:pass@games.example',
      '$origin/path',
      '$origin?secret=x',
      'file:///file',
    ]) {
      expect(
        () => AuthService.canonicalOrigin(url),
        throwsA(isA<DesktopAuthException>()),
      );
    }
    for (final json in [
      {...policy(), 'protocolVersion': 2},
      {...policy(), 'mode': 'machine'},
      {...policy(), 'serverId': ''},
    ]) {
      expect(
        () => ServerAuthConfig.fromJson(json),
        throwsA(isA<DesktopAuthException>()),
      );
    }
  });

  test('basic secret is persisted before request; resume uses /me; disconnect preserves vault', () async {
    String? reconnect;
    configure((request) {
      expect(request.followRedirects, false);
      if (request.path.endsWith('/config')) return reply(policy());
      if (request.path.endsWith('/basic')) {
        reconnect = request.data['reconnectToken'] as String;
        expect(reconnect, matches(RegExp(r'^[0-9a-f]{64}$')));
        expect(
          jsonDecode(vault.values['$origin\n$serverId']!)['reconnectToken'],
          reconnect,
        );
        expect(request.data['displayName'], 'Local player');
        expect(request.data['avatarOptions'], {'eyes': 'happy'});
        return reply(session());
      }
      if (request.path.endsWith('/me')) {
        expect(request.headers['Authorization'], 'Bearer session-token');
        return reply(player());
      }
      throw StateError('Unexpected endpoint');
    });
    await auth.connect('$origin:443/');
    expect(await auth.getToken(baseUrl: origin), 'session-token');
    expect(await auth.getToken(baseUrl: 'https://other.example'), isNull);
    expect(await auth.tokenForUrl('https://cdn.example/archive.zip'), isNull);
    await auth.disconnect();
    expect(await auth.getToken(), isNull);
    expect(vault.values, isNotEmpty);
    await auth.connect(origin);
    expect(adapter.requests.where((r) => r.path.endsWith('/basic')).length, 1);
    expect(jsonDecode(vault.values.values.single)['reconnectToken'], reconnect);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('desktop.server.$origin'), serverId);
    expect(prefs.getStringList('desktop.bookmarks'), [origin]);
    expect(prefs.getString('auth_token'), isNull);
  });

  test('lost basic response retries with same secret; network errors never recreate in a loop', () async {
    final secrets = <String>[];
    var fail = true;
    configure((request) {
      if (request.path.endsWith('/config')) return reply(policy());
      if (request.path.endsWith('/basic')) {
        secrets.add(request.data['reconnectToken'] as String);
        if (fail) {
          throw DioException(
            requestOptions: request,
            type: DioExceptionType.connectionError,
          );
        }
        return reply(session());
      }
      throw StateError('Unexpected endpoint');
    });
    await expectLater(
      auth.connect(origin),
      throwsA(isA<DesktopAuthException>()),
    );
    expect(secrets, hasLength(1));
    fail = false;
    await auth.connect(origin);
    expect(secrets, [secrets.first, secrets.first]);
  });

  test('vault failure prevents first credential request', () async {
    vault.failWrites = true;
    configure((request) => reply(policy()));
    await expectLater(auth.connect(origin), throwsStateError);
    expect(adapter.requests.every((r) => r.path.endsWith('/config')), true);
  });

  test(
    'expired saved session reconnects once using its existing basic credential',
    () async {
      vault.values['$origin\n$serverId'] = jsonEncode({
        'token': 'expired',
        'reconnectToken': 'b' * 64,
      });
      configure((request) {
        if (request.path.endsWith('/config')) return reply(policy());
        if (request.path.endsWith('/me')) return reply({}, 401);
        expect(request.path.endsWith('/basic'), true);
        expect(request.data['reconnectToken'], 'b' * 64);
        return reply(session('renewed'));
      });
      await auth.connect(origin);
      expect(await auth.getToken(), 'renewed');
      expect(
        adapter.requests.where((r) => r.path.endsWith('/basic')),
        hasLength(1),
      );
    },
  );

  test('policy change detects Discord; rejected old reconnect proof requires explicit forget', () async {
    vault.values['$origin\n$serverId'] = jsonEncode({
      'token': 'old-basic-session',
      'reconnectToken': 'b' * 64,
    });
    configure((request) {
      if (request.path.endsWith('/config')) {
        return reply(policy(mode: 'discord'));
      }
      if (request.path.endsWith('/me')) return reply({}, 401);
      if (request.path.endsWith('/start')) {
        expect(request.data['reconnectToken'], 'b' * 64);
        return reply({}, 401);
      }
      if (request.path.endsWith('/forget')) return reply({}, 401);
      throw StateError('Unexpected endpoint');
    });
    await expectLater(
      auth.connect(origin),
      throwsA(isA<DesktopAuthException>()),
    );
    expect(
      adapter.requests.where((r) => r.path.endsWith('/start')),
      hasLength(1),
    );
    expect(adapter.requests.where((r) => r.path.endsWith('/basic')), isEmpty);
    expect(jsonDecode(vault.values.values.single)['reconnectToken'], 'b' * 64);
    await expectLater(
      auth.forget(baseUrl: origin),
      throwsA(isA<DesktopAuthException>()),
    );
    expect(vault.values, isEmpty);
  });

  test('revoked basic credential 403 is not silently replaced', () async {
    vault.values['$origin\n$serverId'] = jsonEncode({
      'reconnectToken': 'a' * 64,
    });
    configure(
      (request) =>
          request.path.endsWith('/config') ? reply(policy()) : reply({}, 403),
    );
    await expectLater(
      auth.connect(origin),
      throwsA(isA<DesktopAuthException>()),
    );
    expect(jsonDecode(vault.values.values.single)['reconnectToken'], 'a' * 64);
    expect(
      adapter.requests.where((r) => r.path.endsWith('/basic')),
      hasLength(1),
    );
  });

  test(
    'switching origins never sends the active token to another server',
    () async {
      configure((request) {
        if (request.path.endsWith('/config')) return reply(policy());
        expect(request.headers['Authorization'], isNull);
        return reply(session(request.uri.host));
      });
      await auth.connect(origin);
      await auth.connect('https://other.example');
      expect(await auth.getToken(baseUrl: origin), isNull);
      expect(
        vault.values.keys,
        containsAll(['$origin\n$serverId', 'https://other.example\n$serverId']),
      );
    },
  );

  test('changed identity requires explicit confirmation before accessing saved credentials', () async {
    var id = serverId;
    configure(
      (request) => request.path.endsWith('/config')
          ? reply(policy(id: id))
          : reply(session()),
    );
    await auth.connect(origin);
    id = otherId;
    await expectLater(
      auth.connect(origin),
      throwsA(isA<DesktopAuthException>()),
    );
    expect(await auth.getToken(), isNull);
    expect(
      adapter.requests.where((r) => r.path.endsWith('/basic')),
      hasLength(1),
    );
    await auth.connect(
      origin,
      confirm: (warning, url, name) async {
        expect(warning, ServerSecurityWarning.identityChanged);
        return true;
      },
    );
    expect(vault.values, hasLength(2));
  });

  test(
    'identity change between config and credential request fails closed',
    () async {
      var reads = 0;
      configure(
        (request) => reply(policy(id: ++reads == 1 ? serverId : otherId)),
      );
      await expectLater(
        auth.connect(origin),
        throwsA(isA<DesktopAuthException>()),
      );
      expect(adapter.requests.every((r) => r.path.endsWith('/config')), true);
    },
  );

  test('HTTP warning is mandatory and accepted once per origin', () async {
    configure((request) {
      if (request.path.endsWith('/config')) return reply(policy());
      if (request.path.endsWith('/me')) return reply(player());
      return reply(session());
    });
    await expectLater(
      auth.connect('http://games.example'),
      throwsA(isA<DesktopAuthException>()),
    );
    var confirmations = 0;
    await auth.connect(
      'http://games.example',
      confirm: (warning, url, name) async {
        confirmations++;
        expect(warning, ServerSecurityWarning.insecureHttp);
        return true;
      },
    );
    await auth.disconnect();
    await auth.connect('http://games.example');
    expect(confirmations, 1);
  });

  test('redirects are rejected and never followed with credentials', () async {
    configure((request) {
      if (request.path.endsWith('/config')) return reply(policy());
      expect(request.followRedirects, false);
      return ResponseBody.fromString(
        '',
        302,
        headers: {
          'location': ['https://other.example/'],
        },
      );
    });
    await expectLater(
      auth.connect(origin),
      throwsA(isA<DesktopAuthException>()),
    );
    expect(adapter.requests.any((r) => r.uri.host == 'other.example'), false);
  });

  test('Discord policy opens same-origin system browser, polls, and removes merged basic secret', () async {
    vault.values['$origin\n$serverId'] = jsonEncode({
      'reconnectToken': 'a' * 64,
    });
    Uri? opened;
    var polls = 0;
    configure(
      (request) {
        if (request.path.endsWith('/config')) {
          return reply(policy(mode: 'discord'));
        }
        if (request.path.endsWith('/start')) {
          expect(request.data['reconnectToken'], 'a' * 64);
          return reply({
            'requestId': 'request',
            'pollSecret': 'poll-proof',
            'verificationUrl': '/api/v1/auth/desktop/verify/request',
            'expiresAt': DateTime.now()
                .add(const Duration(minutes: 1))
                .toIso8601String(),
            'pollIntervalMs': 500,
          });
        }
        if (request.path.endsWith('/poll')) {
          expect(request.uri.query, isEmpty);
          expect(request.headers['Authorization'], isNull);
          expect(request.data, {
            'requestId': 'request',
            'pollSecret': 'poll-proof',
          });
          return reply(
            ++polls == 1
                ? {'status': 'pending'}
                : {'status': 'approved', ...session()},
          );
        }
        throw StateError('Unexpected endpoint');
      },
      browser: (uri) async {
        opened = uri;
        return true;
      },
    );
    await auth.connect(origin);
    expect(opened.toString(), '$origin/api/v1/auth/desktop/verify/request');
    expect(polls, 2);
    expect(
      jsonDecode(vault.values.values.single).containsKey('reconnectToken'),
      false,
    );
    expect(adapter.requests.where((r) => r.path.endsWith('/cancel')), isEmpty);
  });

  test('LAN account sign-in replaces a legacy session and can reconnect', () async {
    vault.values['$origin\n$serverId'] = jsonEncode({'token': 'legacy'});
    Uri? opened;
    var starts = 0;
    configure(
      (request) {
        if (request.path.endsWith('/config')) {
          return reply({...policy(mode: 'discord'), 'desktopBrowserSignIn': true});
        }
        if (request.path.endsWith('/browser')) {
          starts++;
          return reply({
            'requestId': 'request',
            'pollSecret': 'poll-proof',
            'verificationUrl': '/api/v1/auth/desktop/browser/request',
            'expiresAt': DateTime.now()
                .add(const Duration(minutes: 1))
                .toIso8601String(),
            'pollIntervalMs': 500,
          });
        }
        if (request.path.endsWith('/poll')) {
          return reply({'status': 'approved', ...session('lan-session')});
        }
        if (request.path.endsWith('/me')) {
          expect(request.headers['Authorization'], 'Bearer lan-session');
          return reply(session('lan-session')['user']);
        }
        throw StateError('Unexpected endpoint: ${request.path}');
      },
      browser: (uri) async {
        opened = uri;
        return true;
      },
    );
    expect(await auth.connect(origin), 'lan-session');
    expect(opened.toString(), '$origin/api/v1/auth/desktop/browser/request');
    expect(await auth.reconnect(origin), 'lan-session');
    expect(starts, 1);
  });

  test('cancel wakes polling and sends cancel proof only in body', () async {
    final opened = Completer<void>();
    configure(
      (request) {
        if (request.path.endsWith('/config')) {
          return reply(policy(mode: 'discord'));
        }
        if (request.path.endsWith('/start')) {
          return reply({
            'requestId': 'request',
            'pollSecret': 'proof',
            'verificationUrl': '$origin/verify',
            'expiresAt': DateTime.now()
                .add(const Duration(minutes: 1))
                .toIso8601String(),
            'pollIntervalMs': 10000,
          });
        }
        if (request.path.endsWith('/cancel')) {
          expect(request.data['pollSecret'], 'proof');
          expect(request.uri.query, isEmpty);
          return reply({}, 204);
        }
        throw StateError('Should not poll after cancelling');
      },
      browser: (_) async {
        opened.complete();
        return true;
      },
    );
    final connection = auth.connect(origin);
    final expectation = expectLater(connection, throwsA(isA<AuthCancelled>()));
    await opened.future;
    await auth.cancelPendingLogin();
    await expectation;
    expect(await auth.getToken(), isNull);
    expect(vault.values, isEmpty);
    expect(
      adapter.requests.where((r) => r.path.endsWith('/cancel')),
      hasLength(1),
    );
  });

  for (final status in ['denied', 'expired']) {
    test('Discord $status is terminal and can be retried explicitly', () async {
      configure((request) {
        if (request.path.endsWith('/config')) {
          return reply(policy(mode: 'discord'));
        }
        if (request.path.endsWith('/start')) {
          return reply({
            'requestId': 'request',
            'pollSecret': 'proof',
            'verificationUrl': '$origin/verify',
            'expiresAt': DateTime.now()
                .add(const Duration(minutes: 1))
                .toIso8601String(),
            'pollIntervalMs': 500,
          });
        }
        if (request.path.endsWith('/cancel')) return reply({}, 204);
        return reply({'status': status});
      });
      await expectLater(
        auth.connect(origin),
        throwsA(isA<DesktopAuthException>()),
      );
      expect(await auth.getToken(), isNull);
      expect(
        adapter.requests.where((r) => r.path.endsWith('/poll')),
        hasLength(1),
      );
    });
  }

  test('unsafe browser URL never opens', () async {
    var opened = false;
    configure(
      (request) {
        if (request.path.endsWith('/config')) {
          return reply(policy(mode: 'discord'));
        }
        if (request.path.endsWith('/cancel')) return reply({}, 204);
        return reply({
          'requestId': 'request',
          'pollSecret': 'proof',
          'verificationUrl': 'https://other.example/verify',
        });
      },
      browser: (_) async {
        opened = true;
        return true;
      },
    );
    await expectLater(
      auth.connect(origin),
      throwsA(isA<DesktopAuthException>()),
    );
    expect(opened, false);
  });

  test('profile sends only local name/avatar through PUT; forget clears vault even on revocation failure', () async {
    configure((request) {
      if (request.path.endsWith('/config')) return reply(policy());
      if (request.path.endsWith('/basic')) return reply(session());
      if (request.path.endsWith('/profile')) {
        expect(request.method, 'PUT');
        expect(request.data, {
          'displayName': 'Local player',
          'avatarOptions': {'eyes': 'happy'},
        });
        return reply({...player(), ...request.data as Map<String, dynamic>});
      }
      if (request.path.endsWith('/forget')) return reply({}, 401);
      throw StateError('Unexpected endpoint');
    });
    await auth.connect(origin);
    await auth.syncLocalProfile();
    expect(auth.currentUser?.name, 'Local player');
    await expectLater(auth.forget(), throwsA(isA<DesktopAuthException>()));
    expect(vault.values, isEmpty);
    expect(await auth.getToken(), isNull);
    expect(
      (await SharedPreferences.getInstance()).getString('user_name'),
      'Local player',
    );
  });

  test('game browsing fetches all pages, current and legacy fields, and retries 401 once', () async {
    var gameCalls = 0;
    configure((request) {
      if (request.path.endsWith('/config')) return reply(policy());
      if (request.path.endsWith('/basic')) return reply(session());
      if (request.path.endsWith('/me')) return reply(player());
      if (request.path.endsWith('/games')) {
        if (++gameCalls == 1) return reply({}, 401);
        final page = request.queryParameters['page'] as int;
        return reply({
          'items': [
            page == 1
                ? {
                    'id': 'uuid',
                    'name': 'New',
                    'archive': '/archive.zip',
                    'needsKey': true,
                  }
                : {
                    'id': 2,
                    'name': 'Legacy',
                    'archives': '/old.zip',
                    'needs_key': 1,
                  },
          ],
          'meta': {'totalPages': 2},
        });
      }
      throw StateError('Unexpected endpoint');
    });
    await auth.connect(origin);
    final source = ApiGameDataSource(
      baseUrl: origin,
      dio: dio,
      authService: auth,
    );
    final games = await source.fetchGames();
    expect(games.map((g) => g.name), ['New', 'Legacy']);
    expect(games.first.archives, '$origin/archive.zip');
    expect(games.every((g) => g.needKeys == true), true);
    expect(gameCalls, 3);
    source.dispose();
  });

  test('second game 401 is terminal, no retry loop', () async {
    var gameCalls = 0;
    configure((request) {
      if (request.path.endsWith('/config')) return reply(policy());
      if (request.path.endsWith('/basic')) return reply(session());
      if (request.path.endsWith('/me')) return reply(player());
      gameCalls++;
      return reply({}, 401);
    });
    await auth.connect(origin);
    final source = ApiGameDataSource(
      baseUrl: origin,
      dio: dio,
      authService: auth,
    );
    await expectLater(source.fetchGames(), throwsA(isA<Exception>()));
    expect(gameCalls, 2);
    source.dispose();
  });

  test('Windows Credential Manager round trip and deletion', () async {
    final windowsVault = WindowsCredentialVault();
    final scope = 'LAN Nexus test ${DateTime.now().microsecondsSinceEpoch}';
    try {
      expect(await windowsVault.read(scope), isNull);
      await windowsVault.write(scope, '{"token":"test-only"}');
      expect(await windowsVault.read(scope), '{"token":"test-only"}');
      await windowsVault.delete(scope);
      expect(await windowsVault.read(scope), isNull);
    } finally {
      await windowsVault.delete(scope);
    }
  }, skip: !Platform.isWindows);

  test('Linux secure storage round trip and deletion', () async {
    final storage = MemorySecureStorage();
    final linuxVault = LinuxCredentialVault(storage: storage);
    final scope = 'LAN Nexus test ${DateTime.now().microsecondsSinceEpoch}';
    try {
      expect(await linuxVault.read(scope), isNull);
      await linuxVault.write(scope, '{"token":"test-only"}');
      expect(storage.values, hasLength(1));
      expect(storage.values.keys.single, startsWith('LAN Nexus:desktop:'));
      expect(storage.values.keys.single, isNot(contains(scope)));
      expect(await linuxVault.read(scope), '{"token":"test-only"}');
      await linuxVault.delete(scope);
      expect(await linuxVault.read(scope), isNull);
    } finally {
      await linuxVault.delete(scope);
    }
  }, skip: !Platform.isLinux);
}

class MemorySecureStorage extends FlutterSecureStorage {
  final values = <String, String>{};
  @override
  Future<String?> read({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async => values[key];

  @override
  Future<void> write({
    required String key,
    required String? value,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    if (value == null) {
      values.remove(key);
    } else {
      values[key] = value;
    }
  }

  @override
  Future<void> delete({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async => values.remove(key);
}
