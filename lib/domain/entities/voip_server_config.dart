/// Configuration for VoIP server connection details
class VoipServerConfig {
  final String host;
  final String sipPort;
  final bool wssEnabled;
  final WebSocketConfig? websocket;
  final WebSocketConfig? websocketFallback;

  const VoipServerConfig({
    required this.host,
    required this.sipPort,
    required this.wssEnabled,
    this.websocket,
    this.websocketFallback,
  });

  factory VoipServerConfig.fromJson(Map<String, dynamic> json) {
    final data = json['data'] as Map<String, dynamic>?;
    if (data == null) {
      throw FormatException('Missing "data" field in VoIP server config response');
    }

    return VoipServerConfig(
      host: data['host'] as String? ?? '',
      sipPort: data['sipPort'] as String? ?? '',
      wssEnabled: data['wssEnabled'] as bool? ?? false,
      websocket: data['websocket'] != null ? WebSocketConfig.fromJson(data['websocket'] as Map<String, dynamic>) : null,
      websocketFallback: data['websocketFallback'] != null
          ? WebSocketConfig.fromJson(data['websocketFallback'] as Map<String, dynamic>)
          : null,
    );
  }

  Map<String, dynamic> toJson() => {
    'host': host,
    'sipPort': sipPort,
    'wssEnabled': wssEnabled,
    'websocket': websocket?.toJson(),
    'websocketFallback': websocketFallback?.toJson(),
  };

  /// Get the primary WebSocket URL, or fallback if primary is null
  String? get websocketUrl => websocket?.url ?? websocketFallback?.url;

  /// Get the SIP domain (host)
  String get sipDomain => host;
}

class WebSocketConfig {
  final String type;
  final String port;
  final String url;

  const WebSocketConfig({required this.type, required this.port, required this.url});

  factory WebSocketConfig.fromJson(Map<String, dynamic> json) {
    return WebSocketConfig(
      type: json['type'] as String? ?? 'ws',
      port: json['port'] as String? ?? '',
      url: json['url'] as String? ?? '',
    );
  }

  Map<String, dynamic> toJson() => {'type': type, 'port': port, 'url': url};

  /// Check if this is a secure websocket connection
  bool get isSecure => type == 'wss';
}
