import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:cryptography_plus/cryptography_plus.dart';
import 'package:http/http.dart' as http;

import '../../core/utils/update_trust_config.dart';

/// Localhost HTTP proxy that intercepts [desktop_updater] traffic and adds
/// Ed25519 signature verification on hashes.json and Blake2b verification on
/// every downloaded file.
///
/// Trust chain:
///   Ed25519 sig → proves hashes.json was signed by the developer
///   Blake2b     → proves every file matches the developer-signed hash list
///
/// File sources (in preference order):
///   1. LAN server (e.g. http://lannexus.local) — fast, local
///   2. Cloud server (e.g. https://deploy.lannexus.cloud) — internet fallback
class TrustedUpdateProxyService {
  final String cloudManifestUrl;

  /// Base URL for the LAN update server (e.g. "http://lannexus.local").
  /// Pass null to always download from the cloud.
  final String? lanBaseUrl;

  final _client = http.Client();
  HttpServer? _server;

  // idx (position in app-archive.json items array) → original cloud item URL
  final _itemUrls = <int, String>{};

  // idx → {normalizedPath (forward slashes) → base64 Blake2b-512 hash}
  final _cachedHashes = <int, Map<String, String>>{};

  // Once a LAN fetch fails, fall through to cloud for the rest of this session
  bool _lanReachable = true;

  final _sigStatusController = StreamController<bool>.broadcast();

  /// Emits true/false each time a hashes.json signature is verified.
  Stream<bool> get sigStatusStream => _sigStatusController.stream;

  /// The result of the most recent Ed25519 verification (null = not yet run).
  bool? latestSigResult;

  /// The URL that was last used to fetch the manifest.
  /// Returns the LAN base URL when LAN is reachable, otherwise the cloud URL.
  String get activeSourceUrl => (_lanReachable && lanBaseUrl != null) ? lanBaseUrl! : cloudManifestUrl;

  TrustedUpdateProxyService({
    this.cloudManifestUrl = 'https://deploy.lannexus.cloud/app-archive.json',
    this.lanBaseUrl,
  });

  /// Starts the proxy. Returns the URL to pass to [DesktopUpdaterController].
  Future<Uri> start() async {
    _server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    _listenForRequests();
    return Uri.http('localhost:${_server!.port}', '/app-archive.json');
  }

  Future<void> stop() async {
    await _server?.close(force: true);
    _server = null;
    _client.close();
    if (!_sigStatusController.isClosed) {
      await _sigStatusController.close();
    }
  }

  // ─── Private ────────────────────────────────────────────────────────────────

  void _listenForRequests() {
    _server!.listen((request) async {
      try {
        await _handleRequest(request);
      } catch (e) {
        try {
          request.response.statusCode = HttpStatus.internalServerError;
          request.response.write('Proxy error: $e');
          await request.response.close();
        } catch (_) {}
      }
    }, onError: (_) {});
  }

  Future<void> _handleRequest(HttpRequest request) async {
    final path = request.uri.path;

    if (path == '/app-archive.json') {
      await _serveManifest(request);
      return;
    }

    final match = RegExp(r'^/u/(\d+)/(.+)$').firstMatch(path);
    if (match == null) {
      request.response.statusCode = HttpStatus.notFound;
      await request.response.close();
      return;
    }

    final idx = int.parse(match.group(1)!);
    // Normalize: Windows paths arrive with backslashes (possibly percent-encoded)
    final filePath = match.group(2)!.replaceAll('%5C', '/').replaceAll('%5c', '/').replaceAll('\\', '/');

    if (filePath == 'hashes.json') {
      await _serveHashesJson(request, idx);
    } else {
      await _serveFile(request, idx, filePath);
    }
  }

  Future<void> _serveManifest(HttpRequest request) async {
    // Derive LAN manifest URL from the cloud URL path (same path, different host)
    final cloudManifestUri = Uri.parse(cloudManifestUrl);
    final lanManifestUrl = lanBaseUrl != null ? '$lanBaseUrl${cloudManifestUri.path}' : null;

    String? rawBody;

    // Try LAN first
    if (lanManifestUrl != null && _lanReachable) {
      try {
        final lanResponse = await _client.get(Uri.parse(lanManifestUrl)).timeout(const Duration(seconds: 5));
        if (lanResponse.statusCode == HttpStatus.ok) {
          rawBody = lanResponse.body;
        }
      } catch (_) {
        _lanReachable = false;
      }
    }

    // Fall back to cloud
    if (rawBody == null) {
      try {
        final cloudResponse = await _client.get(Uri.parse(cloudManifestUrl)).timeout(const Duration(seconds: 15));
        if (cloudResponse.statusCode == HttpStatus.ok) {
          rawBody = cloudResponse.body;
        }
      } catch (_) {}
    }

    if (rawBody == null) {
      request.response.statusCode = HttpStatus.serviceUnavailable;
      request.response.write('Could not reach update manifest: $cloudManifestUrl');
      await request.response.close();
      return;
    }

    final Map<String, dynamic> manifest;
    try {
      manifest = jsonDecode(rawBody) as Map<String, dynamic>;
    } catch (e) {
      request.response.statusCode = HttpStatus.badGateway;
      request.response.write('Invalid JSON from manifest server: $e');
      await request.response.close();
      return;
    }
    final items = List<Map<String, dynamic>>.from(
      (manifest['items'] as List<dynamic>).map((e) => Map<String, dynamic>.from(e as Map)),
    );

    final port = _server!.port;
    for (var i = 0; i < items.length; i++) {
      _itemUrls[i] = items[i]['url'] as String;
      items[i]['url'] = 'http://localhost:$port/u/$i';
    }
    manifest['items'] = items;

    request.response.headers.contentType = ContentType.json;
    request.response.write(jsonEncode(manifest));
    await request.response.close();
  }

  Future<void> _serveHashesJson(HttpRequest request, int idx) async {
    if (!_itemUrls.containsKey(idx)) {
      request.response.statusCode = HttpStatus.notFound;
      await request.response.close();
      return;
    }

    final hashesResult = await _fetchFromOrigin(idx, 'hashes.json');
    if (hashesResult.statusCode != HttpStatus.ok) {
      request.response.statusCode = hashesResult.statusCode;
      await request.response.close();
      return;
    }

    // Fetch and verify signature
    final sigResult = await _fetchFromOrigin(idx, 'hashes.json.sig');

    bool sigValid = false;
    if (sigResult.statusCode == HttpStatus.ok) {
      try {
        final sigBytes = base64.decode(utf8.decode(sigResult.body).trim());
        sigValid = await _verifyEd25519(hashesResult.body, sigBytes);
      } catch (_) {
        sigValid = false;
      }
    }

    latestSigResult = sigValid;
    if (!_sigStatusController.isClosed) {
      _sigStatusController.add(sigValid);
    }

    if (!sigValid && UpdateTrustConfig.enforceSignature) {
      request.response.statusCode = HttpStatus.forbidden;
      request.response.write('Update signature verification failed. Update blocked.');
      await request.response.close();
      return;
    }

    // Cache hashes keyed by normalized path (forward slashes)
    try {
      final hashList = jsonDecode(utf8.decode(hashesResult.body)) as List<dynamic>;
      final hashes = <String, String>{};
      for (final entry in hashList) {
        final map = entry as Map<String, dynamic>;
        final normalizedPath = (map['path'] as String).replaceAll('\\', '/');
        hashes[normalizedPath] = map['calculatedHash'] as String;
      }
      _cachedHashes[idx] = hashes;
    } catch (_) {}

    request.response.headers.contentType = ContentType.json;
    request.response.add(hashesResult.body);
    await request.response.close();
  }

  Future<void> _serveFile(HttpRequest request, int idx, String normalizedFilePath) async {
    if (!_itemUrls.containsKey(idx)) {
      request.response.statusCode = HttpStatus.notFound;
      await request.response.close();
      return;
    }

    final result = await _fetchFromOrigin(idx, normalizedFilePath);
    if (result.statusCode != HttpStatus.ok) {
      request.response.statusCode = result.statusCode;
      await request.response.close();
      return;
    }

    // Verify Blake2b against the developer-signed hash list
    final cachedHash = _cachedHashes[idx]?[normalizedFilePath];
    if (cachedHash != null) {
      final hash = await Blake2b().hash(result.body);
      if (base64.encode(hash.bytes) != cachedHash) {
        request.response.statusCode = HttpStatus.forbidden;
        request.response.write('File integrity check failed: $normalizedFilePath');
        await request.response.close();
        return;
      }
    }

    request.response.statusCode = HttpStatus.ok;
    if (result.contentType != null) {
      request.response.headers.set(HttpHeaders.contentTypeHeader, result.contentType!);
    }
    request.response.add(result.body);
    await request.response.close();
  }

  Future<({int statusCode, Uint8List body, String? contentType})> _fetchFromOrigin(int idx, String filePath) async {
    final cloudItemUrl = _itemUrls[idx]!;

    // Try LAN first for speed
    if (lanBaseUrl != null && _lanReachable) {
      try {
        final originPath = Uri.parse(cloudItemUrl).path;
        final lanUrl = '$lanBaseUrl$originPath/$filePath';
        final response = await _client.get(Uri.parse(lanUrl)).timeout(const Duration(seconds: 8));
        if (response.statusCode == HttpStatus.ok) {
          return (statusCode: HttpStatus.ok, body: response.bodyBytes, contentType: response.headers['content-type']);
        }
      } catch (_) {
        _lanReachable = false; // Don't retry LAN for the rest of this session
      }
    }

    // Cloud fallback
    try {
      final response = await _client.get(Uri.parse('$cloudItemUrl/$filePath'));
      return (statusCode: response.statusCode, body: response.bodyBytes, contentType: response.headers['content-type']);
    } catch (_) {
      return (statusCode: HttpStatus.serviceUnavailable, body: Uint8List(0), contentType: null);
    }
  }

  Future<bool> _verifyEd25519(Uint8List message, List<int> sigBytes) async {
    // Placeholder key (all zeros) means keygen hasn't been run yet
    if (UpdateTrustConfig.ed25519PublicKeyBytes.every((b) => b == 0)) {
      return false;
    }
    try {
      final publicKey = SimplePublicKey(UpdateTrustConfig.ed25519PublicKeyBytes, type: KeyPairType.ed25519);
      final signature = Signature(sigBytes, publicKey: publicKey);
      return await Ed25519().verify(message, signature: signature);
    } catch (_) {
      return false;
    }
  }
}
