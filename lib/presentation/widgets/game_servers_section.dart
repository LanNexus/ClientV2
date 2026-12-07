import 'package:material_ui/material_ui.dart';

import '../../data/services/reverb_websocket_service.dart';

class GameServersSection extends StatelessWidget {
  const GameServersSection({
    super.key,
    required this.servers,
    required this.isLoading,
    required this.onRefresh,
    required this.onJoin,
    this.onCopyInvite,
    this.error,
    this.hasJoinScript = false,
    this.isInstalled = true,
  });

  final List<GameServerInfo> servers;
  final bool isLoading;
  final VoidCallback onRefresh;
  final ValueChanged<GameServerInfo> onJoin;
  final ValueChanged<GameServerInfo>? onCopyInvite;
  final String? error;
  final bool hasJoinScript;

  /// Whether the game is installed locally. External platform games (Steam,
  /// Epic, GOG) don't require a local install and should pass `true`.
  final bool isInstalled;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;

    return Container(
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: scheme.outlineVariant.withValues(alpha: 0.45),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(Icons.dns_rounded, color: scheme.primary),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Running servers',
                    style: text.titleLarge?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                IconButton(
                  onPressed: isLoading ? null : onRefresh,
                  tooltip: 'Refresh servers',
                  icon: isLoading
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.refresh_rounded),
                ),
              ],
            ),
            const SizedBox(height: 12),
            if (error != null)
              _ServerMessage(icon: Icons.cloud_off_rounded, message: error!)
            else if (!isLoading && servers.isEmpty)
              const _ServerMessage(
                icon: Icons.travel_explore_rounded,
                message: 'No running servers are available right now.',
              )
            else
              ...servers.map(
                (server) => Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: _ServerCard(
                    server: server,
                    isBusy: isLoading,
                    onJoin: hasJoinScript && isInstalled && !isLoading
                        ? () => onJoin(server)
                        : null,
                    onCopyInvite:
                        server.requiresJoinLink && onCopyInvite != null
                        ? () => onCopyInvite!(server)
                        : null,
                  ),
                ),
              ),
            if (!hasJoinScript && servers.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(
                'This game does not have a join script configured.',
                style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
              ),
            ] else if (!isInstalled && servers.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(
                'Install this game to join a server.',
                style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _ServerCard extends StatelessWidget {
  const _ServerCard({
    required this.server,
    required this.isBusy,
    this.onJoin,
    this.onCopyInvite,
  });

  final GameServerInfo server;
  final bool isBusy;
  final VoidCallback? onJoin;
  final VoidCallback? onCopyInvite;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final players = server.currentPlayers == null
        ? (server.maxPlayers == null
              ? null
              : 'Up to ${server.maxPlayers} players')
        : server.maxPlayers == null
        ? '${server.currentPlayers} players'
        : '${server.currentPlayers}/${server.maxPlayers} players';
    final address =
        server.address ?? '${server.ipAddress}:${server.serverPort}';

    return Card(
      margin: EdgeInsets.zero,
      color: scheme.surface,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 9,
                  height: 9,
                  decoration: BoxDecoration(
                    color: Colors.green,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    server.name?.trim().isNotEmpty == true
                        ? server.name!
                        : 'Game server',
                    style: text.titleMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Text(address, style: text.bodyMedium),
            if (players != null) ...[
              const SizedBox(height: 4),
              Text(
                players,
                style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
              ),
            ],
            const SizedBox(height: 14),
            Align(
              alignment: Alignment.centerRight,
              child: Wrap(
                alignment: WrapAlignment.end,
                spacing: 8,
                runSpacing: 8,
                children: [
                  if (onCopyInvite != null)
                    OutlinedButton.icon(
                      onPressed: isBusy ? null : onCopyInvite,
                      icon: const Icon(Icons.copy_rounded),
                      label: const Text('Copy Invite'),
                    ),
                  FilledButton.icon(
                    onPressed: onJoin,
                    icon: const Icon(Icons.login_rounded),
                    label: const Text('Join'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ServerMessage extends StatelessWidget {
  const _ServerMessage({required this.icon, required this.message});

  final IconData icon;
  final String message;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 24),
      child: Column(
        children: [
          Icon(icon, size: 36, color: scheme.onSurfaceVariant),
          const SizedBox(height: 12),
          Text(
            message,
            textAlign: TextAlign.center,
            style: TextStyle(color: scheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}
