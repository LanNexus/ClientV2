import 'package:material_ui/material_ui.dart';

import '../../domain/entities/game.dart';

class GameDetailDetailsSection extends StatelessWidget {
  const GameDetailDetailsSection({
    super.key,
    required this.game,
    required this.isInstalled,
    this.currentInstallPath,
  });

  final Game game;
  final bool isInstalled;
  final String? currentInstallPath;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Details',
            style: textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 16),
          if (game.playersOnline.isNotEmpty) ...[
            _PlayersOnlineCard(game: game),
            const SizedBox(height: 12),
          ],
          if (game.type?.toLowerCase() == 'custom') ...[
            _DetailRow(
              icon: Icons.folder_open_rounded,
              label: 'Installation Status',
              value: isInstalled ? 'Installed' : 'Not Installed',
              valueColor: isInstalled ? Colors.green : colorScheme.error,
            ),
            const SizedBox(height: 12),
          ],
          if (currentInstallPath != null || game.installPath != null) ...[
            _DetailRow(
              icon: Icons.folder_rounded,
              label: 'Install Path',
              value: currentInstallPath ?? game.installPath!,
            ),
            const SizedBox(height: 12),
          ],
          _DetailRow(
            icon: Icons.schedule_rounded,
            label: 'Last Played',
            value: _formatLastPlayed(game.lastPlayed),
          ),
          const SizedBox(height: 12),
          _DetailRow(icon: Icons.tag_rounded, label: 'Game ID', value: game.id),
        ],
      ),
    );
  }
}

class _PlayersOnlineCard extends StatelessWidget {
  const _PlayersOnlineCard({required this.game});

  final Game game;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.people_rounded, color: colorScheme.primary, size: 24),
              const SizedBox(width: 16),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Players Online',
                    style: textTheme.labelMedium?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${game.playersOnline.length} ${game.playersOnline.length == 1 ? 'player' : 'players'}',
                    style: textTheme.bodyLarge?.copyWith(
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 12),
          Divider(color: colorScheme.outlineVariant.withValues(alpha: 0.5)),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: game.playersOnline.map((player) {
              return Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: colorScheme.primaryContainer.withValues(alpha: 0.5),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: colorScheme.primary.withValues(alpha: 0.3),
                  ),
                ),
                child: Text(
                  player,
                  style: textTheme.bodySmall?.copyWith(
                    fontWeight: FontWeight.w500,
                  ),
                ),
              );
            }).toList(),
          ),
        ],
      ),
    );
  }
}

class _DetailRow extends StatelessWidget {
  const _DetailRow({
    required this.icon,
    required this.label,
    required this.value,
    this.valueColor,
  });

  final IconData icon;
  final String label;
  final String value;
  final Color? valueColor;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Icon(icon, color: colorScheme.primary, size: 24),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: textTheme.labelMedium?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  value,
                  style: textTheme.bodyLarge?.copyWith(
                    fontWeight: FontWeight.w500,
                    color: valueColor,
                  ),
                  overflow: TextOverflow.ellipsis,
                  maxLines: 2,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

String _formatLastPlayed(DateTime? lastPlayed) {
  if (lastPlayed == null) return 'Never played';
  final diff = DateTime.now().difference(lastPlayed);
  if (diff.inSeconds < 60) return 'Just now';
  if (diff.inMinutes < 60) {
    final minutes = diff.inMinutes;
    return '$minutes ${minutes == 1 ? 'minute' : 'minutes'} ago';
  }
  if (diff.inHours < 24) {
    final hours = diff.inHours;
    return '$hours ${hours == 1 ? 'hour' : 'hours'} ago';
  }
  if (diff.inDays < 7) {
    final days = diff.inDays;
    return '$days ${days == 1 ? 'day' : 'days'} ago';
  }
  final weeks = (diff.inDays / 7).floor();
  return '$weeks ${weeks == 1 ? 'week' : 'weeks'} ago';
}
