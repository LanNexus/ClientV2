import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:dio/dio.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/utils/registry_utils.dart';
import '../../domain/entities/user.dart';
import 'credential_vault.dart';
import 'sip_backend_service.dart';

enum ServerSecurityWarning { insecureHttp, identityChanged }

typedef ConfirmServer = Future<bool> Function(
  ServerSecurityWarning warning,
  String origin,
  String serverName,
);
typedef OpenAuthBrowser = Future<bool> Function(Uri url);

class DesktopAuthException implements Exception {
  final String message;
  final int? statusCode;
  const DesktopAuthException(this.message, {this.statusCode});
  @override
  String toString() => message;
}

class AuthCancelled extends DesktopAuthException {
  const AuthCancelled() : super('Sign-in cancelled.');
}

class ServerAuthConfig {
  final String serverId;
  final String serverName;
  final String mode;
  final bool desktopBrowserSignIn;
  const ServerAuthConfig({
    required this.serverId,
    required this.serverName,
    required this.mode,
    this.desktopBrowserSignIn = false,
  });

  factory ServerAuthConfig.fromJson(Map<String, dynamic> json) {
    final id = json['serverId'];
    final name = json['serverName'];
    final mode = json['mode'];
    if (json['protocolVersion'] != 1 ||
        id is! String ||
        !RegExp(
          r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
        ).hasMatch(id) ||
        name is! String ||
        (mode != 'basic' && mode != 'discord')) {
      throw const DesktopAuthException(
        'Unsupported server authentication policy.',
      );
    }
    return ServerAuthConfig(
      serverId: id.toLowerCase(),
      serverName: name,
      mode: mode as String,
      desktopBrowserSignIn: json['desktopBrowserSignIn'] == true,
    );
  }
}

class _PendingLogin {
  final String origin;
  final String serverId;
  final Map<String, dynamic> proof;
  final Completer<void> cancelled = Completer<void>();
  _PendingLogin(this.origin, this.serverId, this.proof);
}

class AuthService {
  static final AuthService _instance = AuthService._(
    Dio(),
    createCredentialVault(),
  );
  factory AuthService({Dio? dio}) => _instance;
  AuthService._(this._dio, this._vault, {OpenAuthBrowser? openBrowser})
    : _openBrowser =
          openBrowser ??
          ((url) => launchUrl(url, mode: LaunchMode.externalApplication)) {
    _dio.options.connectTimeout = const Duration(seconds: 15);
  }

  /// Isolated dependencies for tests; production callers share the active session.
  AuthService.testing({
    required Dio dio,
    required CredentialVault vault,
    OpenAuthBrowser? openBrowser,
  }) : this._(dio, vault, openBrowser: openBrowser);

  final Dio _dio;
  final CredentialVault _vault;
  final OpenAuthBrowser _openBrowser;
  final StreamController<User?> _userController =
      StreamController<User?>.broadcast();
  User? _currentUser;
  String? _authToken;
  String? _origin;
  ServerAuthConfig? _config;
  int _generation = 0;
  _PendingLogin? _pending;
  bool _connecting = false;

  Stream<User?> get userStream => _userController.stream;
  User? get currentUser => _currentUser;
  String? get activeOrigin => _origin;
  String? get activeServerId => isDesktopSession ? _config?.serverId : null;
  bool get isDesktopSession => _config != null && _authToken != null;

  Future<String?> webSocketToken(String baseUrl) async {
    final origin = canonicalOrigin(baseUrl);
    final config = _config;
    if (origin != _origin || config == null || _authToken == null) return null;
    final generation = _generation;
    await _verifyIdentity(origin, config.serverId);
    _checkGeneration(generation);
    return getToken(baseUrl: origin);
  }

  static String canonicalOrigin(String value) {
    final uri = Uri.parse(value.trim());
    if ((uri.scheme != 'https' && uri.scheme != 'http') ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        uri.hasQuery ||
        uri.hasFragment ||
        (uri.path.isNotEmpty && uri.path != '/')) {
      throw const DesktopAuthException(
        'Enter an HTTP or HTTPS server origin, without credentials or a path.',
      );
    }
    return uri.origin.toLowerCase();
  }

  String _scope(String origin, String serverId) => '$origin\n$serverId';
  String _bindingKey(String origin) => 'desktop.server.$origin';
  String _httpKey(String origin) => 'desktop.httpAccepted.$origin';

  Future<String?> getToken({String? baseUrl}) async {
    if (baseUrl != null && canonicalOrigin(baseUrl) != _origin) return null;
    return _authToken;
  }

  /// Only attach server credentials to resources hosted by that same origin.
  Future<String?> tokenForUrl(String url) async {
    final uri = Uri.tryParse(url);
    if (uri == null || uri.userInfo.isNotEmpty || !uri.hasAuthority) {
      return null;
    }
    return getToken(baseUrl: uri.origin);
  }

  Future<void> clearToken() async => _authToken = null;
  void setUser(User user) {
    _currentUser = user;
    _userController.add(user);
  }

  void clearUser() {
    _currentUser = null;
    _userController.add(null);
  }

  Future<Map<String, dynamic>> _request(
    String origin,
    String path, {
    String method = 'GET',
    Map<String, dynamic>? data,
    String? token,
  }) async {
    try {
      final response = await _dio.request<dynamic>(
        '$origin/api/v1$path',
        data: data,
        options: Options(
          method: method,
          followRedirects: false,
          maxRedirects: 0,
          sendTimeout: const Duration(seconds: 15),
          receiveTimeout: const Duration(seconds: 15),
          headers: {
            'Accept': 'application/json',
            if (token != null) 'Authorization': 'Bearer $token',
          },
          validateStatus: (_) => true,
        ),
      );
      final status = response.statusCode ?? 0;
      if (status < 200 || status >= 300) {
        final body = response.data;
        final explanation =
            status == 400 && body is Map && body['message'] is String
            ? body['message'] as String
            : null;
        throw DesktopAuthException(
          status == 401 || status == 403
              ? 'Sign-in was rejected or revoked. Retry browser sign-in, or explicitly forget this server.'
              : explanation ??
                    'Server request failed (HTTP $status). Retry when the server is available.',
          statusCode: status,
        );
      }
      if (status == 204) return {};
      if (response.data is! Map<String, dynamic>) {
        throw const DesktopAuthException('Invalid server response.');
      }
      return response.data as Map<String, dynamic>;
    } on DioException {
      // Dio exceptions include request bodies and headers. Never propagate them to logging/crash reporting.
      throw const DesktopAuthException(
        'Cannot reach the server securely. Check the connection and certificate, then retry.',
      );
    }
  }

  Future<ServerAuthConfig> _readConfig(String origin) async =>
      ServerAuthConfig.fromJson(await _request(origin, '/auth/config'));

  Future<void> _verifyIdentity(String origin, String serverId) async {
    final config = await _readConfig(origin);
    if (config.serverId != serverId) {
      if (_origin == origin) {
        _authToken = null;
        clearUser();
      }
      throw const DesktopAuthException(
        'Server identity changed. Reconnect and confirm the new server before signing in.',
      );
    }
  }

  void _checkGeneration(int generation) {
    if (_generation != generation) throw const AuthCancelled();
  }

  Future<Map<String, dynamic>> _saved(String origin, String id) async {
    final raw = await _vault.read(_scope(origin, id));
    if (raw == null) return {};
    return jsonDecode(raw) as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>> _localProfile() async {
    final prefs = await SharedPreferences.getInstance();
    final rawName = (prefs.getString('user_name') ?? Platform.localHostname)
        .trim();
    final name = rawName.isEmpty
        ? 'Player'
        : String.fromCharCodes(rawName.runes.take(100));
    final avatar = prefs.getString('avatar_config');
    return {
      'displayName': name,
      if (avatar != null) 'avatarOptions': jsonDecode(avatar),
    };
  }

  Future<String> getUserName() async =>
      (await _localProfile())['displayName'] as String;
  String getDeviceName() => Platform.localHostname;
  Future<String> getMachineId() async {
    final prefs = await SharedPreferences.getInstance();
    final existing = prefs.getString('machine_id');
    if (existing != null) return existing;
    final id = await getPlatformMachineId() ?? Platform.localHostname;
    await prefs.setString('machine_id', id);
    return id;
  }

  Future<String> connect(
    String baseUrl, {
    ConfirmServer? confirm,
    void Function(String message)? onStatus,
    bool allowBrowser = true,
  }) async {
    if (_connecting) {
      throw const DesktopAuthException('A sign-in is already in progress.');
    }
    _connecting = true;
    final generation = ++_generation;
    _authToken = null;
    _origin = null;
    _config = null;
    clearUser();
    try {
      final origin = canonicalOrigin(baseUrl);
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove('auth_token');
      final config = await _readConfig(origin);
      _checkGeneration(generation);
      final oldId = prefs.getString(_bindingKey(origin));
      if (oldId != null && oldId != config.serverId) {
        if (confirm == null ||
            !await confirm(
              ServerSecurityWarning.identityChanged,
              origin,
              config.serverName,
            )) {
          throw const DesktopAuthException(
            'New server identity was not accepted.',
          );
        }
      }
      if (Uri.parse(origin).scheme == 'http' &&
          prefs.getBool(_httpKey(origin)) != true) {
        if (confirm == null ||
            !await confirm(
              ServerSecurityWarning.insecureHttp,
              origin,
              config.serverName,
            )) {
          throw const DesktopAuthException(
            'Unencrypted connection was not accepted. Use HTTPS if available.',
          );
        }
        await prefs.setBool(_httpKey(origin), true);
      }
      _checkGeneration(generation);
      await prefs.setString(_bindingKey(origin), config.serverId);
      // Only public bookmarks and identity bindings belong in normal preferences.
      final bookmarks = prefs.getStringList('desktop.bookmarks') ?? [];
      if (!bookmarks.contains(origin)) {
        await prefs.setStringList('desktop.bookmarks', [...bookmarks, origin]);
      }
      final saved = await _saved(origin, config.serverId);
      _checkGeneration(generation);
      final token = saved['token'] as String?;
      if (token != null &&
          (!config.desktopBrowserSignIn || saved['browserSignIn'] == true)) {
        await _verifyIdentity(origin, config.serverId);
        _checkGeneration(generation);
        try {
          final user = await _request(origin, '/auth/me', token: token);
          await _activate(origin, config, saved, token, user, generation);
          return token;
        } on DesktopAuthException catch (error) {
          if (error.statusCode != 401 &&
              !(error.statusCode == 403 &&
                  (config.desktopBrowserSignIn || config.mode == 'discord'))) {
            rethrow;
          }
          saved.remove('token');
          await _vault.write(
            _scope(origin, config.serverId),
            jsonEncode(saved),
          );
        }
      }
      final profile = await _localProfile();
      if (!config.desktopBrowserSignIn && config.mode == 'basic') {
        if (saved['reconnectToken'] == null) {
          final random = Random.secure();
          saved['reconnectToken'] = List.generate(
            32,
            (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
          ).join();
          // Persist before sending: retrying a lost response must not create another account.
          await _vault.write(
            _scope(origin, config.serverId),
            jsonEncode(saved),
          );
        }
        _checkGeneration(generation);
        await _verifyIdentity(origin, config.serverId);
        _checkGeneration(generation);
        final response = await _request(
          origin,
          '/auth/desktop/basic',
          method: 'POST',
          data: {...profile, 'reconnectToken': saved['reconnectToken']},
        );
        return await _accept(origin, config, saved, response, generation);
      }
      if (!allowBrowser) {
        throw const DesktopAuthException(
          'Browser sign-in required. Reconnect from Discover.',
        );
      }
      await _verifyIdentity(origin, config.serverId);
      _checkGeneration(generation);
      final start = await _request(
        origin,
        config.desktopBrowserSignIn
            ? '/auth/desktop/browser'
            : '/auth/desktop/start',
        method: 'POST',
        data: {
          ...profile,
          if (saved['reconnectToken'] != null)
            'reconnectToken': saved['reconnectToken'],
        },
      );
      final proof = {
        'requestId': start['requestId'] as String,
        'pollSecret': start['pollSecret'] as String,
      };
      final pending = _PendingLogin(origin, config.serverId, proof);
      _pending = pending;
      _checkGeneration(generation);
      final url = Uri.parse('$origin/')
          .resolve(start['verificationUrl'] as String);
      if (url.userInfo.isNotEmpty ||
          url.origin.toLowerCase() != origin ||
          url.hasFragment) {
        throw const DesktopAuthException(
          'Server returned an unsafe browser sign-in URL.',
        );
      }
      final expires = DateTime.parse(start['expiresAt'] as String);
      final interval = Duration(
        milliseconds: (start['pollIntervalMs'] as num).toInt().clamp(
          500,
          10000,
        ),
      );
      onStatus?.call('Finish signing in and approve the app in your browser...');
      if (!await _openBrowser(url)) {
        throw const DesktopAuthException(
          'Could not open the system browser. Cancel and retry.',
        );
      }
      while (DateTime.now().isBefore(expires)) {
        await Future.any([
          Future<void>.delayed(interval),
          pending.cancelled.future,
        ]);
        _checkGeneration(generation);
        await _verifyIdentity(origin, config.serverId);
        _checkGeneration(generation);
        final poll = await _request(
          origin,
          '/auth/desktop/poll',
          method: 'POST',
          data: proof,
        );
        _checkGeneration(generation);
        switch (poll['status']) {
          case 'pending':
            continue;
          case 'approved':
            return await _accept(origin, config, saved, poll, generation);
          case 'denied':
            throw const DesktopAuthException(
              'Browser sign-in was denied. Retry to start again.',
            );
          case 'expired':
            throw const DesktopAuthException(
              'Browser sign-in expired. Retry to start again.',
            );
          default:
            throw const DesktopAuthException('Invalid browser sign-in status.');
        }
      }
      throw const DesktopAuthException(
        'Browser sign-in expired. Retry to start again.',
      );
    } finally {
      final pending = _pending;
      _pending = null;
      if (pending != null) {
        try {
          await _verifyIdentity(pending.origin, pending.serverId);
          await _request(
            pending.origin,
            '/auth/desktop/cancel',
            method: 'POST',
            data: pending.proof,
          );
        } catch (_) {
          // Cancellation is best effort; server-side expiry remains the upper bound.
        }
      }
      _connecting = false;
    }
  }

  Future<String> _accept(
    String origin,
    ServerAuthConfig config,
    Map<String, dynamic> saved,
    Map<String, dynamic> response,
    int generation,
  ) async {
    final token = response['token'] as String;
    if (token.isEmpty) {
      throw const DesktopAuthException('Invalid server session.');
    }
    if (config.desktopBrowserSignIn) saved['browserSignIn'] = true;
    if (config.desktopBrowserSignIn || config.mode == 'discord') {
      saved.remove('reconnectToken');
    }
    await _activate(
      origin,
      config,
      saved,
      token,
      response['user'] as Map<String, dynamic>,
      generation,
    );
    _pending = null;
    return token;
  }

  Future<void> _activate(
    String origin,
    ServerAuthConfig config,
    Map<String, dynamic> saved,
    String token,
    Map<String, dynamic> user,
    int generation,
  ) async {
    _checkGeneration(generation);
    final parsed = User.fromJson(user);
    await _vault.write(
      _scope(origin, config.serverId),
      jsonEncode({...saved, 'token': token}),
    );
    _checkGeneration(generation);
    _origin = origin;
    _config = config;
    _authToken = token;
    setUser(parsed);
  }

  Future<String> reconnect(String baseUrl) async {
    final origin = canonicalOrigin(baseUrl);
    if (origin != _origin) {
      throw const DesktopAuthException(
        'Server changed. Connect from Discover first.',
      );
    }
    return connect(origin, allowBrowser: false);
  }

  Future<void> cancelPendingLogin() async {
    ++_generation;
    final pending = _pending;
    if (pending != null && !pending.cancelled.isCompleted) {
      pending.cancelled.complete();
    }
    await disconnect();
  }

  Future<void> updateProfile({
    String? displayName,
    Map<String, dynamic>? avatarOptions,
  }) async {
    final origin = _origin;
    final config = _config;
    final token = _authToken;
    if (origin == null || config == null || token == null) {
      throw const DesktopAuthException(
        'Connect to a server before syncing your profile.',
      );
    }
    final generation = _generation;
    await _verifyIdentity(origin, config.serverId);
    _checkGeneration(generation);
    final user = await _request(
      origin,
      '/auth/profile',
      method: 'PUT',
      token: token,
      data: {'displayName': ?displayName, 'avatarOptions': ?avatarOptions},
    );
    _checkGeneration(generation);
    setUser(User.fromJson(user));
  }

  Future<void> syncLocalProfile() async {
    final profile = await _localProfile();
    await updateProfile(
      displayName: profile['displayName'] as String,
      avatarOptions: profile['avatarOptions'] as Map<String, dynamic>?,
    );
  }

  /// Local forgetting always succeeds independently of remote revocation.
  /// A revocation failure is surfaced, not silently reported as server sign-out.
  Future<void> forget({String? baseUrl}) async {
    final origin = baseUrl == null ? _origin : canonicalOrigin(baseUrl);
    if (origin == null) {
      throw const DesktopAuthException('Choose a server to forget.');
    }
    final prefs = await SharedPreferences.getInstance();
    final id = prefs.getString(_bindingKey(origin));
    if (id == null) return;
    final saved = await _saved(origin, id);
    try {
      await _verifyIdentity(origin, id);
      final token =
          (origin == _origin ? _authToken : null) ?? saved['token'] as String?;
      if (token == null) {
        throw const DesktopAuthException(
          'No valid session is available for server-side revocation.',
        );
      }
      await _request(
        origin,
        '/auth/desktop/forget',
        method: 'POST',
        token: token,
        data: {
          if (saved['reconnectToken'] != null)
            'reconnectToken': saved['reconnectToken'],
        },
      );
    } catch (_) {
      throw const DesktopAuthException(
        'Saved sign-in removed locally, but server-side revocation failed. Ask the server administrator to revoke it.',
      );
    } finally {
      await _vault.delete(_scope(origin, id));
      if (origin == _origin) await disconnect();
    }
  }

  Future<void> disconnect() async {
    ++_generation;
    _authToken = null;
    _origin = null;
    _config = null;
    clearUser();
  }

  Future<void> dispose(SipBackendService sipBackend) async {
    try {
      if (_currentUser?.hasSipCredentials == true) {
        await sipBackend.unregister();
      }
    } finally {
      await disconnect();
    }
  }
}
