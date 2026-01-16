/// EXAMPLE: How to integrate game operations in your UI
///
/// This file shows example code for using the new game API features.
/// Copy relevant sections into your actual widgets.
library;

import 'package:flutter/material.dart';
import 'package:lan_nexus/domain/entities/game.dart';
import 'package:lan_nexus/presentation/providers/game_operations_provider.dart';

// EXAMPLE 1: Using GameOperationsProvider in a widget
class GameActionsWidget extends StatefulWidget {
  final Game game;
  final String installDirectory;

  const GameActionsWidget({
    super.key,
    required this.game,
    required this.installDirectory,
  });

  @override
  State<GameActionsWidget> createState() => _GameActionsWidgetState();
}

class _GameActionsWidgetState extends State<GameActionsWidget> {
  late GameOperationsProvider _opsProvider;

  @override
  void initState() {
    super.initState();
    _opsProvider = GameOperationsProvider.create();
  }

  @override
  void dispose() {
    _opsProvider.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _opsProvider,
      builder: (context, child) {
        final isInstalling = _opsProvider.isInstalling(widget.game.id);
        final isUninstalling = _opsProvider.isUninstalling(widget.game.id);
        final isRunning = _opsProvider.isRunning(widget.game.id);

        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Install button
            if (!isInstalling && widget.game.installPath == null)
              ElevatedButton.icon(
                onPressed: () => _handleInstall(),
                icon: const Icon(Icons.download),
                label: const Text('Install'),
              ),

            // Installing indicator
            if (isInstalling)
              const Row(
                children: [
                  SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                  SizedBox(width: 8),
                  Text('Installing...'),
                ],
              ),

            const SizedBox(width: 8),

            // Play button
            if (widget.game.installPath != null && !isRunning)
              ElevatedButton.icon(
                onPressed: () => _handlePlay(),
                icon: const Icon(Icons.play_arrow),
                label: const Text('Play'),
              ),

            // Running indicator
            if (isRunning)
              ElevatedButton.icon(
                onPressed: null,
                icon: const Icon(Icons.circle, size: 12, color: Colors.green),
                label: const Text('Running'),
              ),

            const SizedBox(width: 8),

            // Uninstall button
            if (widget.game.installPath != null && !isUninstalling)
              IconButton(
                onPressed: () => _handleUninstall(),
                icon: const Icon(Icons.delete),
                tooltip: 'Uninstall',
              ),

            // Uninstalling indicator
            if (isUninstalling)
              const Row(
                children: [
                  SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                  SizedBox(width: 8),
                  Text('Uninstalling...'),
                ],
              ),
          ],
        );
      },
    );
  }

  Future<void> _handleInstall() async {
    final result = await _opsProvider.installGame(
      widget.game,
      widget.installDirectory,
    );

    if (mounted) {
      _showResultSnackBar(result);
    }
  }

  Future<void> _handlePlay() async {
    if (widget.game.installPath == null) {
      _showError('Game is not installed');
      return;
    }

    final result = await _opsProvider.playGame(
      widget.game,
      widget.game.installPath!,
    );

    if (mounted) {
      _showResultSnackBar(result);
    }
  }

  Future<void> _handleUninstall() async {
    if (widget.game.installPath == null) {
      _showError('Game is not installed');
      return;
    }

    // Show confirmation dialog
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Confirm Uninstall'),
        content: Text(
          'Are you sure you want to uninstall ${widget.game.name}?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Uninstall'),
          ),
        ],
      ),
    );

    if (confirmed != true) return;

    final result = await _opsProvider.uninstallGame(
      widget.game,
      widget.game.installPath!,
    );

    if (mounted) {
      _showResultSnackBar(result);
    }
  }

  void _showResultSnackBar(dynamic result) {
    final message = result.success
        ? result.message
        : 'Error: ${result.message}';
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: result.success ? Colors.green : Colors.red,
      ),
    );
  }

  void _showError(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), backgroundColor: Colors.red),
    );
  }
}

// EXAMPLE 2: Direct usage without provider
class DirectGameOperationsExample extends StatelessWidget {
  final Game game;
  final String installDirectory;

  const DirectGameOperationsExample({
    super.key,
    required this.game,
    required this.installDirectory,
  });

  @override
  Widget build(BuildContext context) {
    return ElevatedButton(
      onPressed: () => _installGame(context),
      child: const Text('Install Game'),
    );
  }

  Future<void> _installGame(BuildContext context) async {
    // Create services
    final opsProvider = GameOperationsProvider.create();

    try {
      // Show loading dialog
      showDialog(
        context: context,
        barrierDismissible: false,
        builder: (context) => const Center(child: CircularProgressIndicator()),
      );

      // Install the game
      final result = await opsProvider.installGame(game, installDirectory);

      // Close loading dialog
      if (context.mounted) {
        Navigator.pop(context);

        // Show result
        showDialog(
          context: context,
          builder: (context) => AlertDialog(
            title: Text(result.success ? 'Success' : 'Error'),
            content: Text(result.message),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('OK'),
              ),
            ],
          ),
        );
      }
    } finally {
      opsProvider.dispose();
    }
  }
}

// EXAMPLE 3: Checking game status
class GameStatusExample extends StatefulWidget {
  final Game game;

  const GameStatusExample({super.key, required this.game});

  @override
  State<GameStatusExample> createState() => _GameStatusExampleState();
}

class _GameStatusExampleState extends State<GameStatusExample> {
  late GameOperationsProvider _opsProvider;
  bool _isChecking = false;

  @override
  void initState() {
    super.initState();
    _opsProvider = GameOperationsProvider.create();
    _checkStatus();
  }

  @override
  void dispose() {
    _opsProvider.dispose();
    super.dispose();
  }

  Future<void> _checkStatus() async {
    setState(() => _isChecking = true);
    await _opsProvider.refreshGameState(widget.game);
    setState(() => _isChecking = false);
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _opsProvider,
      builder: (context, child) {
        final isRunning = _opsProvider.isRunning(widget.game.id);

        return Card(
          child: ListTile(
            leading: Icon(
              isRunning ? Icons.play_circle : Icons.stop_circle,
              color: isRunning ? Colors.green : Colors.grey,
            ),
            title: Text(widget.game.name),
            subtitle: Text(isRunning ? 'Running' : 'Not running'),
            trailing: _isChecking
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : IconButton(
                    icon: const Icon(Icons.refresh),
                    onPressed: _checkStatus,
                  ),
          ),
        );
      },
    );
  }
}
