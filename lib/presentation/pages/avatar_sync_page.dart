import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../providers/avatar_config_provider.dart';
import '../../data/services/dicebear_avatar_service.dart';

enum _HeroAvatarPosition { local, server }

/// Page to resolve avatar sync conflicts between local and server
class AvatarSyncPage extends StatefulWidget {
  final Map<String, dynamic> serverConfig;
  final Map<String, dynamic> localConfig;

  const AvatarSyncPage({super.key, required this.serverConfig, required this.localConfig});

  @override
  State<AvatarSyncPage> createState() => _AvatarSyncPageState();
}

class _AvatarSyncPageState extends State<AvatarSyncPage> {
  _HeroAvatarPosition _heroPosition = _HeroAvatarPosition.local;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final avatarProvider = AvatarConfigProvider();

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
                          config: widget.localConfig,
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
                          config: widget.serverConfig,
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
                              // Apply server config locally
                              avatarProvider.applyServerConfig(widget.serverConfig);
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
  final Map<String, dynamic> config;
  final ColorScheme colorScheme;
  final TextTheme textTheme;
  final VoidCallback onSelect;
  final bool hasHero;

  const _AvatarOption({
    required this.title,
    required this.subtitle,
    required this.config,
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

  Color _hexToColor(String hex) {
    // Remove # if present
    final cleanHex = hex.replaceAll('#', '');
    return Color(int.parse(cleanHex, radix: 16) + 0xFF000000);
  }

  Avataaars _buildAvatarFromConfig() {
    return Avataaars(
      seed: widget.config['seed'] ?? '',
      size: 140,
      radius: 0,
      eyebrows: widget.config['eyebrows'] != null
          ? AvataaarsEyebrows.values.firstWhere(
              (e) => e.value == widget.config['eyebrows'],
              orElse: () => AvataaarsEyebrows.defaultNatural,
            )
          : null,
      accessories: widget.config['accessories'] != null
          ? AvataaarsAccessories.values.firstWhere(
              (e) => e.value == widget.config['accessories'],
              orElse: () => AvataaarsAccessories.prescription02,
            )
          : null,
      accessoriesColor: widget.config['accessoriesColor'] != null
          ? _hexToColor(widget.config['accessoriesColor'])
          : null,
      top: widget.config['top'] != null
          ? AvataaarsTop.values.firstWhere((e) => e.value == widget.config['top'], orElse: () => AvataaarsTop.shortFlat)
          : null,
      skinColor: widget.config['skinColor'] != null ? _hexToColor(widget.config['skinColor']) : null,
      mouth: widget.config['mouth'] != null
          ? AvataaarsMouth.values.firstWhere(
              (e) => e.value == widget.config['mouth'],
              orElse: () => AvataaarsMouth.twinkle,
            )
          : null,
      facialHair: widget.config['facialHair'] != null
          ? AvataarasFacialHair.values.firstWhere(
              (e) => e.value == widget.config['facialHair'],
              orElse: () => AvataarasFacialHair.beardLight,
            )
          : null,
      facialHairColor: widget.config['facialHairColor'] != null ? _hexToColor(widget.config['facialHairColor']) : null,
      hairColor: widget.config['hairColor'] != null ? _hexToColor(widget.config['hairColor']) : null,
      clothing: widget.config['clothing'] != null
          ? AvataaarsClothing.values.firstWhere(
              (e) => e.value == widget.config['clothing'],
              orElse: () => AvataaarsClothing.hoodie,
            )
          : null,
      clothingGraphic: widget.config['clothingGraphic'] != null
          ? AvataaarsClothingGraphic.values.firstWhere(
              (e) => e.value == widget.config['clothingGraphic'],
              orElse: () => AvataaarsClothingGraphic.skull,
            )
          : null,
      clothesColor: widget.config['clothesColor'] != null ? _hexToColor(widget.config['clothesColor']) : null,
      backgroundColor: widget.colorScheme.primary,
      eyes: widget.config['eyes'] != null
          ? AvataaarsEyes.values.firstWhere(
              (e) => e.value == widget.config['eyes'],
              orElse: () => AvataaarsEyes.defaultStyle,
            )
          : null,
    );
  }

  @override
  Widget build(BuildContext context) {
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
              widget.hasHero
                  ? Hero(
                      tag: 'avatar-hero',
                      child: DiceBearAvatarService.toCircularAvatar(_buildAvatarFromConfig(), radius: 70),
                    )
                  : DiceBearAvatarService.toCircularAvatar(_buildAvatarFromConfig(), radius: 70),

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
