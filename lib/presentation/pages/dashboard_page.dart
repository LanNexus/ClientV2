import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:animations/animations.dart';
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
        child: OpenContainer(
          transitionDuration: const Duration(milliseconds: 500),
          transitionType: ContainerTransitionType.fadeThrough,
          openColor: colorScheme.surface,
          middleColor: colorScheme.surface,
          openBuilder: (context, closeContainer) {
            return GameDetailPage(game: game, onPlay: () => _onPlayGame(context, game));
          },
          closedElevation: 0,
          closedShape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          closedColor: Colors.transparent,
          closedBuilder: (context, openContainer) {
            return GameCard(game: game, onTap: openContainer, onPlay: () => _onPlayGame(context, game));
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Scaffold(
      drawer: Drawer(
        child: ListView(
          padding: EdgeInsets.zero,
          children: [
            DrawerHeader(
              decoration: BoxDecoration(color: colorScheme.primaryContainer),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  Image.asset(
                    Theme.of(context).brightness == Brightness.dark ? 'assets/logo-white.png' : 'assets/logo.png',
                    width: 150,
                    fit: BoxFit.contain,
                  ),
                ],
              ),
            ),
            ListTile(
              leading: const Icon(Icons.dashboard),
              title: const Text('Game Library'),
              selected: true,
              onTap: () {
                Navigator.pop(context);
              },
            ),
            ListTile(
              leading: const Icon(Icons.settings),
              title: const Text('Settings'),
              onTap: () {
                Navigator.pop(context);
                Navigator.pushNamed(context, '/settings');
              },
            ),
            const Divider(),
            ListTile(
              leading: const Icon(Icons.info_outline),
              title: const Text('About'),
              onTap: () {
                Navigator.pop(context);
                showAboutDialog(
                  context: context,
                  applicationName: 'LAN Nexus',
                  applicationVersion: '1.0.0',
                  applicationIcon: Image.asset('assets/icons/48x48.png', height: 48, width: 48, fit: BoxFit.contain),
                  children: [const Text('A local area network game launcher and discovery application.')],
                );
              },
            ),
          ],
        ),
      ),
      appBar: AppBar(
        title: const Text('Game Library'),
        actions: [
          IconButton(
            isSelected: true,
            icon: const Icon(Icons.dashboard_outlined),
            selectedIcon: const Icon(Icons.dashboard),
            onPressed: () {},
          ),
          IconButton(
            icon: const Icon(Icons.settings_outlined),
            selectedIcon: const Icon(Icons.settings),
            onPressed: () {
              Navigator.pushNamed(context, '/settings');
            },
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: CircleAvatar(
              backgroundColor: colorScheme.primary,
              child: Text('A', style: TextStyle(color: colorScheme.onPrimary)),
            ),
          ),
        ],
      ),
      body: BlocListener<GameBloc, GameState>(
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
      ),
    );
  }
}
