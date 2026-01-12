import 'dart:async';
import '../../data/datasources/server_discovery_datasource.dart';
import '../../domain/repositories/server_repository.dart';

class ServerProvider {
  final ServerRepository repository;
  final Duration serverTimeout;
  final Map<String, DiscoveredServer> _servers = {};
  final StreamController<List<DiscoveredServer>> _serversController =
      StreamController.broadcast();
  Timer? _cleanupTimer;
  StreamSubscription? _subscription;

  // Cloud server that's always available
  static final DiscoveredServer cloudServer = DiscoveredServer(
    protocol: 'https',
    port: 443,
    serverName: 'LAN Nexus Cloud',
    version: '1.0',
    lastSeen: DateTime.now(),
    ipAddress: 'cloud.lan-nexus.online',
    isLan: false,
  );

  ServerProvider(
    this.repository, {
    this.serverTimeout = const Duration(seconds: 5),
  });

  Stream<List<DiscoveredServer>> get servers => _serversController.stream;

  Future<void> start() async {
    await repository.startDiscovery();
    _subscription = repository.discoveredServers.listen(_onServerDiscovered);
    _cleanupTimer = Timer.periodic(
      const Duration(seconds: 2),
      (_) => _cleanupServers(),
    );
  }

  void _onServerDiscovered(DiscoveredServer server) {
    final key = _serverKey(server);
    _servers[key] = server.copyWith(lastSeen: DateTime.now());
    _serversController.add([cloudServer, ..._servers.values.toList()]);
  }

  void _cleanupServers() {
    final now = DateTime.now();
    _servers.removeWhere(
      (_, server) => now.difference(server.lastSeen) > serverTimeout,
    );
    _serversController.add([cloudServer, ..._servers.values.toList()]);
  }

  Future<void> stop() async {
    await repository.stopDiscovery();
    await _subscription?.cancel();
    _cleanupTimer?.cancel();
  }

  void dispose() {
    _serversController.close();
    _cleanupTimer?.cancel();
    _subscription?.cancel();
    repository.dispose();
  }

  static String _serverKey(DiscoveredServer server) =>
      '${server.protocol}:${server.port}:${server.serverName}:${server.version}';
}

class SelectedServer {
  static DiscoveredServer? server;
  static String? get ipAddress => server?.ipAddress;
}
