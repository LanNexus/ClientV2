import 'dart:async';
import 'package:dio/dio.dart';
import 'package:material_ui/material_ui.dart';
import '../../data/services/reverb_websocket_service.dart';

/// Animated overlay shown while waiting for a game server to boot.
///
/// Usage:
/// ```dart
/// final future = apiDataSource.getOrStartServer(gameServerId);
/// final info = await ServerBootingDialog.show(context, serverFuture: future, gameName: game.name);
/// if (info != null) { /* connect to server */ }
/// ```
///
/// - If the future resolves immediately (200 already-running), the dialog
///   flashes "Server Ready" for ~700 ms and dismisses itself.
/// - If the future requires waiting (202 starting), the pulsing animation
///   plays until the `game.server.ready` WebSocket event arrives.
/// - If the user taps Cancel or the future errors, the dialog dismisses and
///   returns `null`.
class ServerBootingDialog extends StatefulWidget {
  final Future<GameServerInfo> serverFuture;
  final String gameName;

  const ServerBootingDialog({super.key, required this.serverFuture, required this.gameName});

  /// Show the dialog and await the result.
  ///
  /// Returns [GameServerInfo] on success, or `null` when cancelled / errored.
  static Future<GameServerInfo?> show(
    BuildContext context, {
    required Future<GameServerInfo> serverFuture,
    required String gameName,
  }) {
    return showDialog<GameServerInfo>(
      context: context,
      barrierDismissible: false,
      builder: (_) => ServerBootingDialog(serverFuture: serverFuture, gameName: gameName),
    );
  }

  @override
  State<ServerBootingDialog> createState() => _ServerBootingDialogState();
}

class _ServerBootingDialogState extends State<ServerBootingDialog> with TickerProviderStateMixin {
  late final AnimationController _iconPulse;
  late final AnimationController _ring1;
  late final AnimationController _ring2;
  late final AnimationController _ring3;

  String _statusText = 'Waiting for server to start…';
  bool _isReady = false;
  bool _hasError = false;

  @override
  void initState() {
    super.initState();

    // Gentle icon scale pulse
    _iconPulse = AnimationController(vsync: this, duration: const Duration(milliseconds: 1200))..repeat(reverse: true);

    // Three sonar rings, each offset by ~667 ms
    _ring1 = AnimationController(vsync: this, duration: const Duration(milliseconds: 2000))..repeat();
    _ring2 = AnimationController(vsync: this, duration: const Duration(milliseconds: 2000));
    _ring3 = AnimationController(vsync: this, duration: const Duration(milliseconds: 2000));

    Future.delayed(const Duration(milliseconds: 667), () {
      if (mounted) _ring2.repeat();
    });
    Future.delayed(const Duration(milliseconds: 1333), () {
      if (mounted) _ring3.repeat();
    });

    // Wire the future
    widget.serverFuture
        .then((info) {
          if (!mounted) return;
          setState(() {
            _isReady = true;
            _statusText = '${widget.gameName} server is ready!';
          });
          Future.delayed(const Duration(milliseconds: 700), () {
            if (mounted) Navigator.of(context).pop(info);
          });
        })
        .catchError((Object e) {
          print('ServerBootingDialog error: $e');
          if (!mounted) return;
          final message = _friendlyError(e);
          setState(() {
            _hasError = true;
            _statusText = message;
          });
          Future.delayed(const Duration(seconds: 3), () {
            if (mounted) Navigator.of(context).pop(null);
          });
        });
  }

  @override
  void dispose() {
    _iconPulse.dispose();
    _ring1.dispose();
    _ring2.dispose();
    _ring3.dispose();
    super.dispose();
  }

  // ── Helpers ──────────────────────────────────────────────────────────────────

  String _friendlyError(Object e) {
    if (e is GameServerUnavailableException) return e.message;
    if (e is GameServerOfflineException) return e.message;
    if (e is DioException) {
      // Try to extract a server-provided message first
      final data = e.response?.data;
      if (data is Map) {
        final msg = (data['message'] ?? data['error'] ?? data['detail'])?.toString();
        if (msg != null && msg.isNotEmpty) return msg;
      }
      final status = e.response?.statusCode;
      switch (e.type) {
        case DioExceptionType.connectionTimeout:
        case DioExceptionType.sendTimeout:
        case DioExceptionType.receiveTimeout:
          return 'Server timed out. It may still be starting — please try again in a moment.';
        case DioExceptionType.connectionError:
          return 'Could not reach the server. Check that it is online and reachable.';
        case DioExceptionType.badResponse:
          return 'Server returned an error${status != null ? ' (HTTP $status)' : ''}.';
        default:
          return e.message ?? 'An unexpected network error occurred.';
      }
    }
    return e.toString();
  }

  Widget _buildRing(AnimationController controller, Color color) {
    final scale = Tween<double>(
      begin: 0.25,
      end: 1.0,
    ).animate(CurvedAnimation(parent: controller, curve: Curves.easeOut));
    final opacity = Tween<double>(
      begin: 0.7,
      end: 0.0,
    ).animate(CurvedAnimation(parent: controller, curve: Curves.easeIn));

    return AnimatedBuilder(
      animation: controller,
      builder: (_, _) => Opacity(
        opacity: opacity.value,
        child: Transform.scale(
          scale: scale.value,
          child: Container(
            width: 120,
            height: 120,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: color, width: 2.5),
            ),
          ),
        ),
      ),
    );
  }

  // ── Build ────────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    final Color ringColor;
    final Color iconBg;
    final Color iconFg;
    final IconData iconData;

    if (_hasError) {
      ringColor = colorScheme.error;
      iconBg = colorScheme.errorContainer;
      iconFg = colorScheme.onErrorContainer;
      iconData = Icons.error_outline_rounded;
    } else if (_isReady) {
      ringColor = colorScheme.tertiary;
      iconBg = colorScheme.tertiaryContainer;
      iconFg = colorScheme.onTertiaryContainer;
      iconData = Icons.check_rounded;
    } else {
      ringColor = colorScheme.primary;
      iconBg = colorScheme.primaryContainer;
      iconFg = colorScheme.onPrimaryContainer;
      iconData = Icons.dns_rounded;
    }

    return Dialog(
      backgroundColor: Colors.transparent,
      elevation: 0,
      child: Container(
        width: 340,
        padding: const EdgeInsets.only(left: 32, right: 32, top: 48, bottom: 32),
        decoration: BoxDecoration(color: colorScheme.surfaceContainerHigh, borderRadius: BorderRadius.circular(28)),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // ── Animated icon + sonar rings ────────────────────────────────
            SizedBox(
              width: 120,
              height: 120,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  _buildRing(_ring1, ringColor),
                  _buildRing(_ring2, ringColor),
                  _buildRing(_ring3, ringColor),
                  // Pulsing icon
                  AnimatedBuilder(
                    animation: _iconPulse,
                    builder: (_, _) => Transform.scale(
                      scale: 0.88 + 0.12 * _iconPulse.value,
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 400),
                        width: 72,
                        height: 72,
                        decoration: BoxDecoration(shape: BoxShape.circle, color: iconBg),
                        child: Icon(iconData, size: 36, color: iconFg),
                      ),
                    ),
                  ),
                ],
              ),
            ),

            const SizedBox(height: 28),

            // ── Title ──────────────────────────────────────────────────────
            AnimatedSwitcher(
              duration: const Duration(milliseconds: 300),
              child: Text(
                _hasError
                    ? 'Server Unavailable'
                    : _isReady
                    ? 'Server Ready'
                    : 'Starting Server',
                key: ValueKey('$_isReady$_hasError'),
                style: textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold),
                textAlign: TextAlign.center,
              ),
            ),

            const SizedBox(height: 8),

            // ── Status text ────────────────────────────────────────────────
            AnimatedSwitcher(
              duration: const Duration(milliseconds: 300),
              child: Text(
                _statusText,
                key: ValueKey(_statusText),
                style: textTheme.bodyMedium?.copyWith(color: colorScheme.onSurfaceVariant),
                textAlign: TextAlign.center,
              ),
            ),

            const SizedBox(height: 32),

            // ── Cancel button (hidden once ready / errored) ────────────────
            if (!_isReady && !_hasError)
              TextButton(onPressed: () => Navigator.of(context).pop(null), child: const Text('Cancel')),
          ],
        ),
      ),
    );
  }
}
