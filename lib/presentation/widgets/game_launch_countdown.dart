import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../domain/entities/game.dart';
import '../providers/game_launch_popup.dart';
import 'cached_network_image.dart';

class GameLaunchPopupLayer extends StatelessWidget {
  const GameLaunchPopupLayer({super.key});

  @override
  Widget build(BuildContext context) {
    return Positioned.fill(
      child: ValueListenableBuilder<Game?>(
        valueListenable: GameLaunchPopup.instance,
        builder: (context, game, _) {
          if (game == null) return const SizedBox.shrink();
          return Stack(
            children: [
              const Positioned.fill(
                child: ModalBarrier(color: Colors.black54, dismissible: false),
              ),
              Positioned.fill(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: GameLaunchCountdown(
                    game: game,
                    onLaunch: GameLaunchPopup.instance.launch,
                    onCancel: GameLaunchPopup.instance.cancel,
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class GameLaunchCountdown extends StatefulWidget {
  final Game game;
  final VoidCallback onLaunch;
  final VoidCallback onCancel;

  const GameLaunchCountdown({
    super.key,
    required this.game,
    required this.onLaunch,
    required this.onCancel,
  });

  @override
  State<GameLaunchCountdown> createState() => _GameLaunchCountdownState();
}

class _GameLaunchCountdownState extends State<GameLaunchCountdown> {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer(const Duration(seconds: 2), widget.onLaunch);
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Material(
          color: colors.surfaceContainerHigh,
          elevation: 8,
          borderRadius: BorderRadius.circular(8),
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Row(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: SizedBox(
                    width: 52,
                    height: 52,
                    child: CachedNetworkImage(
                      networkUrl: widget.game.icon,
                      cachedPath: widget.game.cachedIconPath,
                      width: 52,
                      height: 52,
                      fit: BoxFit.cover,
                      errorWidget: Icon(
                        Icons.sports_esports_rounded,
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Text(
                    'Launching ${widget.game.name}',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                const SizedBox(width: 12),
                TextButton(
                  onPressed: () {
                    _timer?.cancel();
                    widget.onCancel();
                  },
                  child: const Text('Cancel'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
