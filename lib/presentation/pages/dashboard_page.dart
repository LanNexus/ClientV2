import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:animations/animations.dart';
import 'package:go_router/go_router.dart';
import '../../domain/entities/game.dart';
import '../bloc/game/game_bloc.dart';
import '../bloc/game/game_event.dart';
import '../bloc/game/game_state.dart';
import '../widgets/game_card.dart';
import 'game_detail_page.dart';

class DashboardPage extends StatefulWidget {
  const DashboardPage({super.key});

  @override
  State<DashboardPage> createState() => _DashboardPageState();
}

class _DashboardPageState extends State<DashboardPage> {
  final GlobalKey<AnimatedGridState> _gridKey = GlobalKey<AnimatedGridState>();
  List<Game> _games = [];

  @override
  void initState() {
    super.initState();
    // Trigger load games when dashboard is opened
    WidgetsBinding.instance.addPostFrameCallback((_) {
      context.read<GameBloc>().add(LoadGames(context: context));
    });
  }

  void _onPlayGame(BuildContext context, Game game) {
    // Show launching message
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Launching ${game.name}...'),
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 2),
      ),
    );

    // Dispatch launch event
    context.read<GameBloc>().add(LaunchGame(game.id));
  }

  void _updateGameList(List<Game> newGames) {
    if (!mounted) return;

    final oldGames = List<Game>.from(_games);
    final oldIds = oldGames.map((g) => g.id).toSet();
    final newIds = newGames.map((g) => g.id).toSet();

    // Find removed games
    final removedIds = oldIds.difference(newIds);
    for (final id in removedIds) {
      final index = _games.indexWhere((g) => g.id == id);
      if (index != -1) {
        final removedGame = _games[index];
        _games.removeAt(index);
        _gridKey.currentState?.removeItem(
          index,
          (context, animation) => _buildAnimatedGameCard(context, removedGame, animation),
          duration: const Duration(milliseconds: 300),
        );
      }
    }

    // Find added games
    final addedIds = newIds.difference(oldIds);
    for (final id in addedIds) {
      final game = newGames.firstWhere((g) => g.id == id);
      final newIndex = newGames.indexOf(game);
      _games.insert(newIndex, game);
      _gridKey.currentState?.insertItem(newIndex, duration: const Duration(milliseconds: 400));
    }

    // Update the list to match the new order
    _games = List<Game>.from(newGames);
  }

  Widget _buildAnimatedGameCard(BuildContext context, Game game, Animation<double> animation) {
    final colorScheme = Theme.of(context).colorScheme;

    return ScaleTransition(
      scale: CurvedAnimation(parent: animation, curve: Curves.easeOutBack, reverseCurve: Curves.easeInBack),
      child: FadeTransition(
        opacity: animation,
        child: GameCard(
          game: game,
          onTap: () => context.push('/game/${game.id}', extra: game),
          onPlay: () => _onPlayGame(context, game),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return BlocListener<GameBloc, GameState>(
      listener: (context, state) {
        // Show error snackbar when game launch fails
        if (state is GameError && state.message.contains('Failed to launch')) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(state.message),
              backgroundColor: Theme.of(context).colorScheme.error,
              behavior: SnackBarBehavior.floating,
              action: SnackBarAction(
                label: 'Dismiss',
                textColor: Theme.of(context).colorScheme.onError,
                onPressed: () {},
              ),
            ),
          );
        }
      },
      child: BlocBuilder<GameBloc, GameState>(
        builder: (context, state) {
          if (state is GameLoading) {
            return const Center(child: CircularProgressIndicator());
          } else if (state is GameError) {
            return Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.error_outline, size: 64, color: colorScheme.error),
                  const SizedBox(height: 16),
                  Text('Error: ${state.message}', style: Theme.of(context).textTheme.titleLarge),
                  const SizedBox(height: 16),
                  FilledButton(
                    onPressed: () => context.read<GameBloc>().add(LoadGames(context: context)),
                    child: const Text('Retry'),
                  ),
                ],
              ),
            );
          } else if (state is GameLoaded) {
            if (state.games.isEmpty) {
              return Center(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(Icons.sports_esports_outlined, size: 64, color: colorScheme.onSurfaceVariant),
                    const SizedBox(height: 16),
                    Text('No games found', style: Theme.of(context).textTheme.titleLarge),
                    const SizedBox(height: 8),
                    Text(
                      'Add some games to get started',
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: colorScheme.onSurfaceVariant),
                    ),
                  ],
                ),
              );
            }
            // Update the game list and trigger animations
            WidgetsBinding.instance.addPostFrameCallback((_) {
              _updateGameList(state.games);
            });

            return Padding(
              padding: const EdgeInsets.all(16),
              child: AnimatedGrid(
                key: _gridKey,
                initialItemCount: state.games.length,
                gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                  maxCrossAxisExtent: 180,
                  childAspectRatio: 0.667, // 300x450 aspect ratio (2:3)
                  crossAxisSpacing: 16,
                  mainAxisSpacing: 16,
                ),
                itemBuilder: (context, index, animation) {
                  if (index >= state.games.length) {
                    return const SizedBox.shrink();
                  }
                  final game = state.games[index];
                  return _buildAnimatedGameCard(context, game, animation);
                },
              ),
            );
          }
          return const SizedBox.shrink();
        },
      ),
    );
  }
}
