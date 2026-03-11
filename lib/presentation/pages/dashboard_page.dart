import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import '../../domain/entities/game.dart';
import '../bloc/game/game_bloc.dart';
import '../bloc/game/game_event.dart';
import '../bloc/game/game_state.dart';
import '../widgets/game_card.dart';
import '../widgets/server_booting_dialog.dart';

class DashboardPage extends StatefulWidget {
  const DashboardPage({super.key});

  @override
  State<DashboardPage> createState() => _DashboardPageState();
}

class _DashboardPageState extends State<DashboardPage> {
  final GlobalKey<AnimatedGridState> _gridKey = GlobalKey<AnimatedGridState>();
  List<Game> _games = [];
  Timer? _sessionCheckTimer;
  final Set<String> _launchingGames = {};

  @override
  void initState() {
    super.initState();
    // Trigger load games when dashboard is opened
    WidgetsBinding.instance.addPostFrameCallback((_) {
      context.read<GameBloc>().add(LoadGames(context: context));
    });

    // Start periodic check for session changes (every 2 seconds)
    _sessionCheckTimer = Timer.periodic(const Duration(seconds: 2), (_) {
      if (mounted) {
        setState(() {
          // This will rebuild the GameCards with updated isRunning state
        });
      }
    });
  }

  @override
  void dispose() {
    _sessionCheckTimer?.cancel();
    super.dispose();
  }

  void _onPlayGame(BuildContext context, Game game) {
    // Prevent launching if already in progress
    if (_launchingGames.contains(game.id)) return;

    setState(() {
      _launchingGames.add(game.id);
    });

    // If the play script calls getOrStartServer(), register the booting dialog
    // before dispatching so the launcher can show it when the handler fires.
    if (game.playScript?.contains('getOrStartServer') == true) {
      final launcher = context.read<GameBloc>().launcherService;
      launcher?.setBootingDialogCallback((future, gameName) {
        if (!mounted) return Future.value(null);
        return ServerBootingDialog.show(context, serverFuture: future, gameName: gameName);
      });
    }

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

    // Clear launching state after 3 seconds
    Future.delayed(const Duration(seconds: 3), () {
      if (mounted) {
        setState(() {
          _launchingGames.remove(game.id);
        });
      }
    });
  }

  Future<void> _onStopGame(BuildContext context, Game game) async {
    // Show confirmation dialog
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Row(
          children: [
            Icon(Icons.warning_amber_rounded, color: Theme.of(dialogContext).colorScheme.error),
            const SizedBox(width: 16),
            const Text('Stop Game?'),
          ],
        ),
        content: Text('Are you sure you want to stop ${game.name}?\n\nAny unsaved progress may be lost.'),
        actions: [
          TextButton(onPressed: () => Navigator.of(dialogContext).pop(false), child: const Text('Cancel')),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            style: FilledButton.styleFrom(backgroundColor: Theme.of(dialogContext).colorScheme.error),
            child: const Text('Stop Game'),
          ),
        ],
      ),
    );

    // Only stop if user confirmed
    if (confirmed == true && context.mounted) {
      // Show stopping message
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Stopping ${game.name}...'),
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 2),
        ),
      );

      // Dispatch stop event
      context.read<GameBloc>().add(StopGame(game.id));
    }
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
    final gameBloc = context.read<GameBloc>();
    final isRunning = gameBloc.launcherService?.sessionTracker?.isTracking(game.id) ?? false;
    final isLaunching = _launchingGames.contains(game.id);

    // Clear launching state if game is now running
    if (isRunning && isLaunching) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          setState(() {
            _launchingGames.remove(game.id);
          });
        }
      });
    }

    return ScaleTransition(
      scale: CurvedAnimation(parent: animation, curve: Curves.easeOutBack, reverseCurve: Curves.easeInBack),
      child: FadeTransition(
        opacity: animation,
        child: GameCard(
          game: game,
          onTap: () => context.push('/game/${game.id}', extra: game),
          onPlay: () => _onPlayGame(context, game),
          onStop: () => _onStopGame(context, game),
          isRunning: isRunning,
          isLaunching: isLaunching,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return BlocListener<GameBloc, GameState>(
      listenWhen: (previous, current) {
        // Always listen to GameError states, even if previous was also GameError
        // This ensures snackbar shows every time a launch fails
        return current is GameError && current.message.contains('Failed to launch');
      },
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
            return Container(
              color: Theme.of(context).colorScheme.surface,
              child: const Center(child: CircularProgressIndicator()),
            );
          } else if (state is GameError) {
            // Don't show full-screen error for launch failures (already shown in snackbar)
            if (state.message.contains('Failed to launch')) {
              // Keep showing the current games - don't reload the entire page
              if (_games.isNotEmpty) {
                return Padding(
                  padding: const EdgeInsets.all(16),
                  child: AnimatedGrid(
                    key: _gridKey,
                    initialItemCount: _games.length,
                    gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                      maxCrossAxisExtent: 180,
                      childAspectRatio: 0.667,
                      crossAxisSpacing: 16,
                      mainAxisSpacing: 16,
                    ),
                    itemBuilder: (context, index, animation) {
                      if (index >= _games.length) {
                        return const SizedBox.shrink();
                      }
                      final game = _games[index];
                      return _buildAnimatedGameCard(context, game, animation);
                    },
                  ),
                );
              }
              return const SizedBox.shrink();
            }

            // Show full-screen error for other types of errors (like loading failures)
            return Container(
              color: Theme.of(context).colorScheme.surface,
              child: Center(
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
              ),
            );
          } else if (state is GameLoaded) {
            if (state.games.isEmpty) {
              return Container(
                color: Theme.of(context).colorScheme.surface,
                child: Center(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(Icons.sports_esports_outlined, size: 64, color: colorScheme.onSurfaceVariant),
                      const SizedBox(height: 16),
                      if (state.hiddenGamesCount > 0) ...[
                        Text(
                          '${state.hiddenGamesCount} ${state.hiddenGamesCount == 1 ? 'game is' : 'games are'} hidden',
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                        const SizedBox(height: 8),
                        Text(
                          'Only installed games are shown.',
                          style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: colorScheme.onSurfaceVariant),
                        ),
                        const SizedBox(height: 16),
                        FilledButton.icon(
                          onPressed: () => context.read<GameBloc>().add(ShowAllGames(context: context)),
                          icon: const Icon(Icons.visibility),
                          label: const Text('Show all games'),
                        ),
                      ] else ...[
                        Text('No games found', style: Theme.of(context).textTheme.titleLarge),
                        const SizedBox(height: 8),
                        Text(
                          'Add some games to get started',
                          style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: colorScheme.onSurfaceVariant),
                        ),
                      ],
                    ],
                  ),
                ),
              );
            }
            // Update the game list and trigger animations
            WidgetsBinding.instance.addPostFrameCallback((_) {
              _updateGameList(state.games);
            });

            return Container(
              color: Theme.of(context).colorScheme.surface,
              child: Padding(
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
              ),
            );
          }
          return const SizedBox.shrink();
        },
      ),
    );
  }
}
