import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

/// Loopback TCP server the injected overlay DLLs connect back to.
///
/// Protocol (newline-delimited UTF-8):
///   app -> overlay:  `STATE game=..|incall=0|muted=0|incoming=0|peer=..`
///   overlay -> app:  `ACTION join` | `ACTION end` | `ACTION mute`
///
/// The chosen port is written to `<temp>/lannexus_overlay.port` so the DLL can
/// discover it without any launch-time coordination.
class OverlayIpcServer {
  OverlayIpcServer({required this.onAction});

  /// Called with action tokens received from an overlay ("join"/"end"/"mute").
  final void Function(String action) onAction;

  ServerSocket? _server;
  final List<Socket> _clients = [];
  final Map<Socket, String> _buffers = {};
  String _lastState = '';

  bool get hasClients => _clients.isNotEmpty;

  Future<void> start() async {
    if (_server != null) return;
    _server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    await _writePortFile(_server!.port);
    _server!.listen(_handleClient, onError: (_) {}, cancelOnError: false);
  }

  Future<void> _writePortFile(int port) async {
    try {
      final file = File(
        p.join(Directory.systemTemp.path, 'lannexus_overlay.port'),
      );
      await file.writeAsString(port.toString(), flush: true);
    } catch (_) {
      // Non-fatal: overlays simply won't be able to find us.
    }
  }

  void _handleClient(Socket socket) {
    _clients.add(socket);
    _buffers[socket] = '';

    // Send the current state immediately so a freshly injected overlay is in sync.
    if (_lastState.isNotEmpty) {
      _safeWrite(socket, _lastState);
    }

    socket.listen(
      (data) => _onData(socket, data),
      onError: (_) => _removeClient(socket),
      onDone: () => _removeClient(socket),
      cancelOnError: false,
    );
  }

  void _onData(Socket socket, List<int> data) {
    var buffer =
        (_buffers[socket] ?? '') + utf8.decode(data, allowMalformed: true);
    int nl;
    while ((nl = buffer.indexOf('\n')) != -1) {
      final line = buffer.substring(0, nl).trim();
      buffer = buffer.substring(nl + 1);
      if (line.startsWith('ACTION ')) {
        final action = line.substring('ACTION '.length).trim();
        if (action.isNotEmpty) onAction(action);
      }
    }
    _buffers[socket] = buffer;
  }

  void _removeClient(Socket socket) {
    _clients.remove(socket);
    _buffers.remove(socket);
    try {
      socket.destroy();
    } catch (_) {}
  }

  /// Push state to every connected overlay. [fields] values are sanitised so
  /// they cannot break the `|`/newline framing.
  void pushState({
    required String game,
    required bool inCall,
    required bool muted,
    required bool incoming,
    required String peer,
  }) {
    final line =
        'STATE game=${_sanitize(game)}'
        '|incall=${inCall ? 1 : 0}'
        '|muted=${muted ? 1 : 0}'
        '|incoming=${incoming ? 1 : 0}'
        '|peer=${_sanitize(peer)}\n';
    _lastState = line;
    for (final socket in List<Socket>.from(_clients)) {
      _safeWrite(socket, line);
    }
  }

  String _sanitize(String value) => value
      .replaceAll('|', ' ')
      .replaceAll('\n', ' ')
      .replaceAll('\r', ' ')
      .trim();

  void _safeWrite(Socket socket, String line) {
    try {
      socket.write(line);
    } catch (_) {
      _removeClient(socket);
    }
  }

  Future<void> dispose() async {
    for (final socket in List<Socket>.from(_clients)) {
      _removeClient(socket);
    }
    await _server?.close();
    _server = null;
  }
}
