import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:udp/udp.dart';
import 'package:dio/dio.dart';

class DiscoveredServer {
  final String protocol;
  final int port;
  final String serverName;
  final String version;
  final DateTime lastSeen;
  final String ipAddress;
  final bool isLan;
  final String? resolvedIp; // The actual IP if ipAddress is a hostname
  final bool maintenance;

  DiscoveredServer({
    required this.protocol,
    required this.port,
    required this.serverName,
    required this.version,
    required this.lastSeen,
    required this.ipAddress,
    this.isLan = true,
    this.resolvedIp,
    this.maintenance = false,
  });

  factory DiscoveredServer.fromJson(
    Map<String, dynamic> json,
    String ipAddress,
  ) {
    return DiscoveredServer(
      protocol: json['protocol'] as String? ?? 'http',
      port: json['port'] as int? ?? 80,
      serverName:
          (json['serverName'] ?? json['server_name']) as String? ??
          'LAN Nexus Server',
      version: json['version'] as String? ?? '0.0',
      lastSeen: DateTime.now(),
      ipAddress: ipAddress,
      isLan: true,
      resolvedIp:
          ipAddress, // For UDP discovery, ipAddress is already the resolved IP
      maintenance: json['maintenance'] as bool? ?? false,
    );
  }

  DiscoveredServer copyWith({DateTime? lastSeen, bool? maintenance}) {
    return DiscoveredServer(
      protocol: protocol,
      port: port,
      serverName: serverName,
      version: version,
      lastSeen: lastSeen ?? this.lastSeen,
      ipAddress: ipAddress,
      isLan: isLan,
      resolvedIp: resolvedIp,
      maintenance: maintenance ?? this.maintenance,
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
  Timer? _mdnsCheckTimer;
  bool _running = false;
  final Dio _dio = Dio();

  ServerDiscoveryDataSource({this.listenPort = 0, this.broadcastPort = 50000});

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

    // Check for lannexus.local mDNS address
    _checkMdnsServer();
    _mdnsCheckTimer = Timer.periodic(
      const Duration(seconds: 5),
      (_) => _checkMdnsServer(),
    );
  }

  void _sendPing() {
    _udp?.send(
      'lannexus://get_ip'.codeUnits,
      Endpoint.broadcast(port: Port(broadcastPort)),
    );
  }

  Future<void> stopDiscovery() async {
    _pingTimer?.cancel();
    _mdnsCheckTimer?.cancel();
    _udp?.close();
    _running = false;
  }

  void dispose() {
    _controller.close();
    _pingTimer?.cancel();
    _mdnsCheckTimer?.cancel();
    _udp?.close();
    _dio.close();
  }

  /// Check for lannexus.local mDNS server
  Future<void> _checkMdnsServer() async {
    String? resolvedIp;

    // Try to resolve lannexus.local to an IP address
    try {
      final addresses = await InternetAddress.lookup('lannexus.local');
      if (addresses.isNotEmpty) {
        resolvedIp = addresses.first.address;
      }
    } catch (_) {
      // DNS resolution failed, will use hostname as-is
    }

    try {
      // Try HTTP first (port 80)
      final httpResponse = await _dio
          .get(
            'http://lannexus.local/api/server-info',
            options: Options(
              receiveTimeout: const Duration(seconds: 3),
              sendTimeout: const Duration(seconds: 3),
            ),
          )
          .timeout(const Duration(seconds: 3));

      if (httpResponse.statusCode == 200 && httpResponse.data != null) {
        final data = httpResponse.data is String
            ? json.decode(httpResponse.data)
            : httpResponse.data;

        if (data is Map<String, dynamic>) {
          final server = DiscoveredServer(
            protocol: 'http',
            port: data['port'] as int? ?? 80,
            serverName:
                (data['serverName'] ?? data['server_name']) as String? ??
                'LAN Nexus Local',
            version: data['version'] as String? ?? '2.0',
            lastSeen: DateTime.now(),
            ipAddress: 'lannexus.local',
            isLan: true,
            resolvedIp: resolvedIp,
            maintenance: data['maintenance'] as bool? ?? false,
          );
          _controller.add(server);
          return;
        }
      }
    } catch (_) {
      // HTTP failed, try HTTPS
      try {
        final httpsResponse = await _dio
            .get(
              'https://lannexus.local/api/server-info',
              options: Options(
                receiveTimeout: const Duration(seconds: 3),
                sendTimeout: const Duration(seconds: 3),
              ),
            )
            .timeout(const Duration(seconds: 3));

        if (httpsResponse.statusCode == 200 && httpsResponse.data != null) {
          final data = httpsResponse.data is String
              ? json.decode(httpsResponse.data)
              : httpsResponse.data;

          if (data is Map<String, dynamic>) {
            final server = DiscoveredServer(
              protocol: 'https',
              port: data['port'] as int? ?? 443,
              serverName:
                  (data['serverName'] ?? data['server_name']) as String? ??
                  'LAN Nexus Local',
              version: data['version'] as String? ?? '2.0',
              lastSeen: DateTime.now(),
              ipAddress: 'lannexus.local',
              isLan: true,
              resolvedIp: resolvedIp,
              maintenance: data['maintenance'] as bool? ?? false,
            );
            _controller.add(server);
          }
        }
      } catch (_) {
        // mDNS server not available, that's fine
      }
    }
  }
}
