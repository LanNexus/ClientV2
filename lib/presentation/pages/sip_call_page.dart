import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';
import 'package:sip_ua/sip_ua.dart';
import '../../data/services/dicebear_avatar_service.dart';
import '../../data/services/sip_backend_service.dart';
import '../providers/avatar_config_provider.dart';

class SipCallPage extends StatefulWidget {
  const SipCallPage({super.key});

  @override
  State<SipCallPage> createState() => _SipCallPageState();
}

class _SipCallPageState extends State<SipCallPage> {
  final SipBackendService _sipBackend = SipBackendService.instance;
  final AvatarConfigProvider _avatarProvider = AvatarConfigProvider();
  bool _isNavigatingAway = false;

  @override
  void initState() {
    super.initState();
    _sipBackend.addListener(_onSipBackendChanged);
  }

  @override
  void dispose() {
    _sipBackend.removeListener(_onSipBackendChanged);
    super.dispose();
  }

  void _onSipBackendChanged() {
    if (!mounted) return;

    if (_sipBackend.isInGroupRoom && _sipBackend.activeGroupRoomId != null) {
      final roomId = Uri.encodeQueryComponent(_sipBackend.activeGroupRoomId!);
      context.go('/sip-rooms?room=$roomId');
      return;
    }

    final activeCall = _sipBackend.activeCall;
    final incomingCall = _sipBackend.incomingCall;
    final hasCall = activeCall != null || incomingCall != null;

    if (!hasCall) {
      if (_isNavigatingAway) {
        return;
      }
      _isNavigatingAway = true;
      Future<void>.microtask(() {
        if (!mounted) return;
        context.go('/dashboard');
      });
      return;
    }

    _isNavigatingAway = false;

    setState(() {});
  }

  Future<void> _toggleMute() async {
    await _sipBackend.toggleMute();
  }

  Future<void> _hangUp() async {
    await _sipBackend.hangUp();
    if (!mounted) return;
    context.go('/dashboard');
  }

  void _minimizeCallWindow() {
    _sipBackend.minimizeCallUi();
    context.go('/dashboard');
  }

  String _resolveCallStatus(Call? call) {
    final callState = call?.state;
    if (callState == null) {
      return 'Connecting...';
    }

    switch (callState) {
      case CallStateEnum.ACCEPTED:
      case CallStateEnum.CONFIRMED:
      case CallStateEnum.UNHOLD:
      case CallStateEnum.STREAM:
        return _sipBackend.isMuted ? 'Connected • Muted' : 'Connected';
      case CallStateEnum.HOLD:
        return 'On Hold';
      case CallStateEnum.PROGRESS:
      case CallStateEnum.CONNECTING:
        return 'Connecting...';
      default:
        return 'In Call';
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    final call = _sipBackend.activeCall ?? _sipBackend.incomingCall;
    final isOutgoing = call?.direction == Direction.outgoing;
    final phonebookContact = _sipBackend.resolvePhonebookContact(call);
    final callerName = _sipBackend.resolveCallerName(call);
    final remoteAvatarUrl = _sipBackend.resolveRemoteAvatarUrl(call);
    final callStatus = _resolveCallStatus(call);

    final shouldShowAvatar = !isOutgoing || phonebookContact != null || remoteAvatarUrl != null;

    return Scaffold(
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: Padding(
            padding: const EdgeInsets.all(32),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (shouldShowAvatar)
                  if (remoteAvatarUrl != null)
                    SizedBox(
                      width: 144,
                      height: 144,
                      child: ClipOval(
                        child: Image.network(
                          remoteAvatarUrl,
                          fit: BoxFit.cover,
                          errorBuilder: (context, error, stackTrace) {
                            return DiceBearAvatarService.toCircularAvatar(
                              _avatarProvider.generateAvatar(
                                seed: callerName,
                                size: 300,
                                backgroundColor: colorScheme.primary,
                              ),
                              radius: 72,
                            );
                          },
                          loadingBuilder: (context, child, loadingProgress) {
                            if (loadingProgress == null) return child;
                            return Center(
                              child: SizedBox(
                                width: 28,
                                height: 28,
                                child: CircularProgressIndicator(color: colorScheme.primary),
                              ),
                            );
                          },
                        ),
                      ),
                    )
                  else
                    DiceBearAvatarService.toCircularAvatar(
                      _avatarProvider.generateAvatar(seed: callerName, size: 300, backgroundColor: colorScheme.primary),
                      radius: 72,
                    ),
                if (shouldShowAvatar) const SizedBox(height: 24),
                Text(
                  callerName,
                  style: textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.bold),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 8),
                Text(callStatus, style: textTheme.titleMedium?.copyWith(color: colorScheme.onSurfaceVariant)),
                const SizedBox(height: 20),
                OutlinedButton.icon(
                  onPressed: _minimizeCallWindow,
                  icon: const Icon(Icons.open_in_new),
                  label: const Text('Minimize to Hover Window'),
                ),
                const SizedBox(height: 40),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    FilledButton.tonalIcon(
                      onPressed: _toggleMute,
                      icon: Icon(_sipBackend.isMuted ? Icons.mic_off : Icons.mic),
                      label: Text(_sipBackend.isMuted ? 'Unmute' : 'Mute'),
                    ),
                    const SizedBox(width: 16),
                    FilledButton.icon(
                      onPressed: _hangUp,
                      style: FilledButton.styleFrom(
                        backgroundColor: colorScheme.error,
                        foregroundColor: colorScheme.onError,
                      ),
                      icon: const Icon(Icons.call_end),
                      label: const Text('Hang Up'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
