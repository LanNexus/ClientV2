import 'dart:async';
import '../../data/datasources/server_discovery_datasource.dart';
import '../../domain/repositories/server_repository.dart';

class ServerProvider {
  final ServerRepository repository;
  final Duration serverTimeout;
  final Map<String, DiscoveredServer> _servers = {};
  final StreamController<List<DiscoveredServer>> _serversController = StreamController.broadcast();
  Timer? _cleanupTimer;
  StreamSubscription? _subscription;
  bool _isRunning = false;
  List<String> _lastEmittedServerKeys = const [];

  // Cloud server that's always available
  static final DiscoveredServer cloudServer = DiscoveredServer(
    protocol: 'https',
    port: 443,
    serverName: 'LAN Nexus Cloud',
    version: '2.0',
    lastSeen: DateTime.now(),
    ipAddress: 'lannexus.cloud',
    isLan: false,
  );

  // static final DiscoveredServer cloudServerLan = DiscoveredServer(
  //   protocol: 'http',
  //   port: 80,
  //   serverName: 'LAN Nexus Cloud',
  //   version: '1.0',
  //   lastSeen: DateTime.now(),
  //   ipAddress: 'localhost',
  //   isLan: false,
  // );

  ServerProvider(this.repository, {this.serverTimeout = const Duration(seconds: 5)});

  Stream<List<DiscoveredServer>> get servers => _serversController.stream;

  Future<void> start() async {
    if (_isRunning) {
      return;
    }
    _isRunning = true;
    await repository.startDiscovery();
    _subscription = repository.discoveredServers.listen(_onServerDiscovered);
    _cleanupTimer = Timer.periodic(const Duration(seconds: 2), (_) => _cleanupServers());
  }

  void _onServerDiscovered(DiscoveredServer server) {
    final key = _serverKey(server);
    _servers[key] = server.copyWith(lastSeen: DateTime.now());
    _emitServersIfChanged();
  }

  /// Remove duplicate servers that have the same resolved IP
  /// If UDP and mDNS discover the same server, only show one
  List<DiscoveredServer> _deduplicateByIp(List<DiscoveredServer> servers) {
    final Map<String, DiscoveredServer> ipMap = {};

    for (final server in servers) {
      final ip = server.resolvedIp ?? server.ipAddress;

      // If we haven't seen this IP, add it
      if (!ipMap.containsKey(ip)) {
        ipMap[ip] = server;
      } else {
        // If we've seen this IP, keep the one with the most recent lastSeen
        final existing = ipMap[ip]!;
        if (server.lastSeen.isAfter(existing.lastSeen)) {
          ipMap[ip] = server;
        }
      }
    }

    return ipMap.values.toList();
  }

  void _cleanupServers() {
    final now = DateTime.now();
    _servers.removeWhere((_, server) => now.difference(server.lastSeen) > serverTimeout);

    _emitServersIfChanged();
  }

  void _emitServersIfChanged() {
    final deduplicated = _deduplicateByIp(_servers.values.toList());
    final emittedList = [cloudServer, ...deduplicated];
    final nextKeys = emittedList.map(_serverEmissionKey).toList(growable: false);

    if (_listEquals(_lastEmittedServerKeys, nextKeys)) {
      return;
    }

    _lastEmittedServerKeys = nextKeys;
    _serversController.add(emittedList);
  }

  String _serverEmissionKey(DiscoveredServer server) {
    final resolvedIp = server.resolvedIp ?? server.ipAddress;
    return '${server.protocol}|${server.port}|$resolvedIp|${server.serverName}|${server.version}';
  }

  bool _listEquals(List<String> a, List<String> b) {
    if (identical(a, b)) return true;
    if (a.length != b.length) return false;
    for (int i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  Future<void> stop() async {
    await repository.stopDiscovery();
    await _subscription?.cancel();
    _cleanupTimer?.cancel();
    _subscription = null;
    _cleanupTimer = null;
    _isRunning = false;
    _lastEmittedServerKeys = const [];
  }

  void dispose() {
    _serversController.close();
    _cleanupTimer?.cancel();
    _subscription?.cancel();
    _cleanupTimer = null;
    _subscription = null;
    _isRunning = false;
    _lastEmittedServerKeys = const [];
    repository.dispose();
  }

  static String _serverKey(DiscoveredServer server) =>
      '${server.protocol}:${server.port}:${server.serverName}:${server.version}';
}

class SelectedServer {
  static DiscoveredServer? server;
  static String? get ipAddress => server?.ipAddress;
}
