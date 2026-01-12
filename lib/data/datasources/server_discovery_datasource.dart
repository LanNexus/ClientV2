import 'dart:async';
import 'dart:convert';
import 'package:udp/udp.dart';

class DiscoveredServer {
  final String protocol;
  final int port;
  final String serverName;
  final String version;
  final DateTime lastSeen;
  final String ipAddress;
  final bool isLan;

  DiscoveredServer({
    required this.protocol,
    required this.port,
    required this.serverName,
    required this.version,
    required this.lastSeen,
    required this.ipAddress,
    this.isLan = true,
  });

  factory DiscoveredServer.fromJson(
    Map<String, dynamic> json,
    String ipAddress,
  ) {
    return DiscoveredServer(
      protocol: json['protocol'] as String,
      port: json['port'] as int,
      serverName: json['serverName'] as String,
      version: json['version'] as String,
      lastSeen: DateTime.now(),
      ipAddress: ipAddress,
      isLan: true,
    );
  }

  DiscoveredServer copyWith({DateTime? lastSeen}) {
    return DiscoveredServer(
      protocol: protocol,
      port: port,
      serverName: serverName,
      version: version,
      lastSeen: lastSeen ?? this.lastSeen,
      ipAddress: ipAddress,
      isLan: isLan,
    );
  }
}

class ServerDiscoveryDataSource {
  final int listenPort;
  final int broadcastPort;
  final StreamController<DiscoveredServer> _controller =
      StreamController.broadcast();
  UDP? _udp;
  Timer? _pingTimer;
  bool _running = false;

  ServerDiscoveryDataSource({
    this.listenPort = 50001,
    this.broadcastPort = 50000,
  });

  Stream<DiscoveredServer> get discoveredServers => _controller.stream;

  Future<void> startDiscovery() async {
    if (_running) return;
    _running = true;
    _udp = await UDP.bind(Endpoint.any(port: Port(listenPort)));
    _udp!.asStream().listen((datagram) {
      if (datagram == null) return;
      try {
        final str = String.fromCharCodes(datagram.data);
        final jsonData = json.decode(str);
        final ip = datagram.address.address;
        if (jsonData is Map<String, dynamic>) {
          final server = DiscoveredServer.fromJson(jsonData, ip);
          _controller.add(server);
        }
      } catch (_) {}
    });
    _pingTimer = Timer.periodic(const Duration(seconds: 2), (_) => _sendPing());
  }

  void _sendPing() {
    _udp?.send(
      'lanlauncher://get_ip'.codeUnits,
      Endpoint.broadcast(port: Port(broadcastPort)),
    );
  }

  Future<void> stopDiscovery() async {
    _pingTimer?.cancel();
    _udp?.close();
    _running = false;
  }

  void dispose() {
    _controller.close();
    _pingTimer?.cancel();
    _udp?.close();
  }
}
