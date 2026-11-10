import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lannexus/data/datasources/server_discovery_datasource.dart';

void main() {
  test('discovers a server replying to an OS-assigned client port', () async {
    final responder = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
    final probe = Completer<Datagram>();
    final subscription = responder.listen((event) {
      if (event != RawSocketEvent.read) return;
      final datagram = responder.receive();
      if (datagram == null || utf8.decode(datagram.data) != 'lannexus://get_ip') {
        return;
      }
      if (!probe.isCompleted) probe.complete(datagram);
      responder.send(
        utf8.encode(
          jsonEncode({
            'protocol': 'http',
            'port': 3123,
            'serverName': 'Discovery Test Server',
            'version': '0.1.0',
            'maintenance': false,
          }),
        ),
        datagram.address,
        datagram.port,
      );
    });
    final source = ServerDiscoveryDataSource(broadcastPort: responder.port);
    final servers = StreamIterator(source.discoveredServers);
    try {
      expect(source.listenPort, 0);
      final discovered = servers.moveNext().timeout(const Duration(seconds: 8));
      await source.startDiscovery();
      final request = await probe.future.timeout(const Duration(seconds: 8));
      expect(request.port, greaterThan(0));
      expect(await discovered, isTrue);
      final server = servers.current;
      expect(server.protocol, 'http');
      expect(server.port, 3123);
      expect(server.serverName, 'Discovery Test Server');
      expect(server.version, '0.1.0');
      expect(server.maintenance, isFalse);
      expect(server.ipAddress, isNotEmpty);
    } finally {
      await source.stopDiscovery();
      await servers.cancel();
      source.dispose();
      await subscription.cancel();
      responder.close();
    }
  });
}
