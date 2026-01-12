import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../widgets/custom_title_bar.dart';
import '../../domain/entities/game.dart';
import '../providers/server_provider.dart';
import '../bloc/game/game_bloc.dart';
import '../bloc/game/game_event.dart';

/// Shell layout that wraps all pages with a persistent custom title bar
class ShellLayout extends StatelessWidget {
  final Widget child;
  final GoRouterState state;

  const ShellLayout({super.key, required this.child, required this.state});

  String _getTitleForRoute(String location) {
    if (location == '/') {
      return 'LAN Nexus - Server Discovery';
    } else if (location == '/dashboard') {
      return 'LAN Nexus - Game Library';
    } else if (location == '/settings') {
      return 'LAN Nexus - Settings';
    } else if (location.startsWith('/game/')) {
      // Try to get game from extra
      final game = state.extra as Game?;
      if (game != null) {
        return 'LAN Nexus - ${game.name}';
      }
      return 'LAN Nexus - Game Details';
    }
    return 'LAN Nexus';
  }

  Widget? _getLeadingForRoute(BuildContext context, String location) {
    if (location == '/') {
      return Builder(
        builder: (context) =>
            IconButton(icon: const Icon(Icons.menu), onPressed: () => Scaffold.of(context).openDrawer()),
      );
    } else if (location == '/dashboard') {
      return Builder(
        builder: (context) =>
            IconButton(icon: const Icon(Icons.menu), onPressed: () => Scaffold.of(context).openDrawer()),
      );
    } else if (location == '/settings' || location.startsWith('/game/')) {
      return IconButton(icon: const Icon(Icons.arrow_back), onPressed: () => context.pop());
    }
    return null;
  }

  Widget? _getDrawerForRoute(BuildContext context, String location) {
    if (location == '/' || location == '/dashboard') {
      final colorScheme = Theme.of(context).colorScheme;
      final isOnDiscovery = location == '/';
      final isOnDashboard = location == '/dashboard';
      final hasSelectedServer = SelectedServer.server != null;

      return Drawer(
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
              leading: const Icon(Icons.router),
              title: const Text('Server Discovery'),
              selected: isOnDiscovery,
              onTap: () {
                Navigator.pop(context);
                if (!isOnDiscovery) {
                  // Clear selected server and game data when going to discovery
                  SelectedServer.server = null;
                  context.read<GameBloc>().add(const ClearGames());
                  context.go('/');
                }
              },
            ),
            if (hasSelectedServer)
              ListTile(
                leading: const Icon(Icons.dashboard),
                title: const Text('Game Library'),
                selected: isOnDashboard,
                onTap: () {
                  Navigator.pop(context);
                  if (!isOnDashboard) {
                    context.push('/dashboard');
                  }
                },
              ),
            ListTile(
              leading: const Icon(Icons.settings),
              title: const Text('Settings'),
              onTap: () {
                Navigator.pop(context);
                context.push('/settings');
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
      );
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final location = state.uri.toString();

    return Scaffold(
      drawer: _getDrawerForRoute(context, location),
      body: Column(
        children: [
          CustomTitleBar(title: _getTitleForRoute(location), leading: _getLeadingForRoute(context, location)),
          Expanded(child: child),
        ],
      ),
    );
  }
}
