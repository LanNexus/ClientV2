import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'dart:typed_data';
import '../providers/avatar_config_provider.dart';
import '../../data/services/auth_service.dart';
import '../../data/services/dicebear_avatar_service.dart';

enum _HeroAvatarPosition { local, server }

/// Page to resolve avatar sync conflicts between local and server
class AvatarSyncPage extends StatefulWidget {
  final String? localAvatarUrl;
  final String? serverAvatarUrl;

  const AvatarSyncPage({super.key, this.localAvatarUrl, this.serverAvatarUrl});

  @override
  State<AvatarSyncPage> createState() => _AvatarSyncPageState();
}

class _AvatarSyncPageState extends State<AvatarSyncPage> {
  _HeroAvatarPosition _heroPosition = _HeroAvatarPosition.local;
  String? _authToken;

  @override
  void initState() {
    super.initState();
    _loadAuthToken();
  }

  Future<void> _loadAuthToken() async {
    final token = await AuthService().getToken();
    if (!mounted) return;
    setState(() {
      _authToken = token;
    });
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final avatarProvider = AvatarConfigProvider();
    final localAvatarUrl = widget.localAvatarUrl ?? avatarProvider.getLocalAvatarUrl();
    final localAvatar = avatarProvider.generateAvatarWithFeatures(backgroundColor: colorScheme.primaryContainer);

    return Scaffold(
      backgroundColor: colorScheme.surface,
      body: SafeArea(
        child: SingleChildScrollView(
          child: Center(
            child: Container(
              constraints: const BoxConstraints(maxWidth: 800),
              padding: const EdgeInsets.all(32),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Title
                  Icon(Icons.sync_problem, size: 48, color: colorScheme.primary),
                  const SizedBox(height: 16),
                  Text(
                    'Avatar Sync Conflict',
                    style: textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.bold, color: colorScheme.onSurface),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'Your local avatar is different from the server. Which one would you like to keep?',
                    style: textTheme.bodyMedium?.copyWith(color: colorScheme.onSurfaceVariant),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 32),

                  // Avatar comparison
                  Row(
                    children: [
                      // Local avatar
                      Expanded(
                        child: _AvatarOption(
                          title: 'Local Avatar',
                          subtitle: 'From this device',
                          avatarUrl: localAvatarUrl,
                          avatar: localAvatar,
                          authToken: _authToken,
                          colorScheme: colorScheme,
                          textTheme: textTheme,
                          hasHero: _heroPosition == _HeroAvatarPosition.local,
                          onSelect: () async {
                            // Push local to server
                            final success = await avatarProvider.pushAvatarToServer();
                            if (success && context.mounted) {
                              context.go('/dashboard?transition=slow');
                            } else if (context.mounted) {
                              ScaffoldMessenger.of(
                                context,
                              ).showSnackBar(const SnackBar(content: Text('Failed to sync avatar to server')));
                            }
                          },
                        ),
                      ),
                      const SizedBox(width: 24),

                      // Server avatar
                      Expanded(
                        child: _AvatarOption(
                          title: 'Server Avatar',
                          subtitle: 'From the server',
                          avatarUrl: widget.serverAvatarUrl,
                          authToken: _authToken,
                          colorScheme: colorScheme,
                          textTheme: textTheme,
                          hasHero: _heroPosition == _HeroAvatarPosition.server,
                          onSelect: () async {
                            // Move hero to server avatar before navigating
                            setState(() {
                              _heroPosition = _HeroAvatarPosition.server;
                            });

                            // Wait for hero animation to complete
                            await Future.delayed(const Duration(milliseconds: 50));

                            if (context.mounted) {
                              // Apply server config locally (if full config is available)
                              if (widget.serverAvatarUrl != null && widget.serverAvatarUrl!.isNotEmpty) {
                                await avatarProvider.applyServerConfig(widget.serverAvatarUrl!);
                                await avatarProvider.pushAvatarToServer();
                              }
                              context.go('/dashboard?transition=slow');
                            }
                          },
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 24),

                  // Skip button
                  TextButton(
                    onPressed: () {
                      // Keep local, don't sync
                      context.go('/dashboard?transition=slow');
                    },
                    child: Text('Skip for now', style: TextStyle(color: colorScheme.onSurfaceVariant)),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _AvatarOption extends StatefulWidget {
  final String title;
  final String subtitle;
  final Avataaars? avatar;
  final String? avatarUrl;
  final String? authToken;
  final ColorScheme colorScheme;
  final TextTheme textTheme;
  final VoidCallback onSelect;
  final bool hasHero;

  const _AvatarOption({
    required this.title,
    required this.subtitle,
    this.avatar,
    this.avatarUrl,
    this.authToken,
    required this.colorScheme,
    required this.textTheme,
    required this.onSelect,
    required this.hasHero,
  });

  @override
  State<_AvatarOption> createState() => _AvatarOptionState();
}

class _AvatarOptionState extends State<_AvatarOption> {
  bool _isHovered = false;
  Future<Uint8List?>? _avatarBytesFuture;

  @override
  void initState() {
    super.initState();
    _avatarBytesFuture = _loadAvatarBytes();
  }

  @override
  void didUpdateWidget(covariant _AvatarOption oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.avatarUrl != widget.avatarUrl ||
        oldWidget.authToken != widget.authToken ||
        oldWidget.avatar != widget.avatar) {
      _avatarBytesFuture = _loadAvatarBytes();
    }
  }

  Future<Uint8List?> _loadAvatarBytes() async {
    final url = widget.avatarUrl;
    if (url == null || url.trim().isEmpty) return null;

    final uri = Uri.tryParse(url);
    if (uri == null) {
      debugPrint('Avatar URL parse failed: $url');
      return null;
    }

    try {
      if (widget.authToken != null && widget.authToken!.isNotEmpty) {
        final withAuth = await http.get(uri, headers: {'Authorization': 'Bearer ${widget.authToken!}'});
        if (withAuth.statusCode >= 200 && withAuth.statusCode < 300) {
          return withAuth.bodyBytes;
        }
        debugPrint('Avatar fetch with auth failed: ${withAuth.statusCode} $url');
      }

      final withoutAuth = await http.get(uri);
      if (withoutAuth.statusCode >= 200 && withoutAuth.statusCode < 300) {
        return withoutAuth.bodyBytes;
      }
      debugPrint('Avatar fetch without auth failed: ${withoutAuth.statusCode} $url');
    } catch (_) {}

    return null;
  }

  @override
  Widget build(BuildContext context) {
    final hasAvatarObject = widget.avatar != null;
    final hasUrlAvatar = widget.avatarUrl != null && widget.avatarUrl!.trim().isNotEmpty;
    final placeholderAvatar = CircleAvatar(
      radius: 70,
      backgroundColor: widget.colorScheme.surfaceContainerHighest,
      child: Icon(Icons.person, size: 56, color: widget.colorScheme.onSurfaceVariant),
    );
    final avatarWidget = hasUrlAvatar
        ? FutureBuilder<Uint8List?>(
            future: _avatarBytesFuture,
            builder: (context, snapshot) {
              if (snapshot.connectionState == ConnectionState.waiting) {
                return SizedBox(
                  width: 140,
                  height: 140,
                  child: Center(
                    child: SizedBox(
                      width: 24,
                      height: 24,
                      child: CircularProgressIndicator(strokeWidth: 2, color: widget.colorScheme.primary),
                    ),
                  ),
                );
              }

              final bytes = snapshot.data;
              if (bytes == null || bytes.isEmpty) {
                if (hasAvatarObject) {
                  return DiceBearAvatarService.toCircularAvatar(widget.avatar!, radius: 70);
                }
                return placeholderAvatar;
              }

              return ClipOval(child: Image.memory(bytes, width: 140, height: 140, fit: BoxFit.cover));
            },
          )
        : hasAvatarObject
        ? DiceBearAvatarService.toCircularAvatar(widget.avatar!, radius: 70)
        : placeholderAvatar;

    return MouseRegion(
      onEnter: (_) => setState(() => _isHovered = true),
      onExit: (_) => setState(() => _isHovered = false),
      child: GestureDetector(
        onTap: widget.onSelect,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: _isHovered ? widget.colorScheme.surfaceContainerHighest : widget.colorScheme.surfaceContainerLow,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: _isHovered ? widget.colorScheme.primary : widget.colorScheme.outline.withOpacity(0.2),
              width: _isHovered ? 2 : 1,
            ),
            boxShadow: _isHovered
                ? [
                    BoxShadow(
                      color: widget.colorScheme.primary.withOpacity(0.2),
                      blurRadius: 12,
                      offset: const Offset(0, 4),
                    ),
                  ]
                : [],
          ),
          child: Column(
            children: [
              // Avatar preview
              widget.hasHero ? Hero(tag: 'avatar-hero', child: avatarWidget) : avatarWidget,

              const SizedBox(height: 12),

              // Title
              Text(
                widget.title,
                style: widget.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.bold,
                  color: widget.colorScheme.onSurface,
                ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 4),

              // Subtitle
              Text(
                widget.subtitle,
                style: widget.textTheme.bodySmall?.copyWith(color: widget.colorScheme.onSurfaceVariant),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 12),

              // Select button
              FilledButton.icon(
                onPressed: widget.onSelect,
                icon: const Icon(Icons.check_circle),
                label: const Text('Use This'),
                style: FilledButton.styleFrom(
                  backgroundColor: _isHovered ? widget.colorScheme.primary : widget.colorScheme.primaryContainer,
                  foregroundColor: _isHovered ? widget.colorScheme.onPrimary : widget.colorScheme.onPrimaryContainer,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
