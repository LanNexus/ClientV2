import 'dart:async';
import 'package:flutter/material.dart';
import '../../domain/entities/game.dart';
import '../providers/game_operations_provider.dart';
import '../providers/install_directories_provider.dart';
import '../widgets/install_location_picker_dialog.dart';
import '../widgets/install_progress_dialog.dart';

/// Example widget demonstrating game install with location selection and progress
class GameInstallExample extends StatefulWidget {
  final Game game;
  final GameOperationsProvider opsProvider;
  final InstallDirectoriesProvider dirProvider;

  const GameInstallExample({super.key, required this.game, required this.opsProvider, required this.dirProvider});

  @override
  State<GameInstallExample> createState() => _GameInstallExampleState();
}

class _GameInstallExampleState extends State<GameInstallExample> {
  bool _isInstalled = false;

  @override
  void initState() {
    super.initState();
    _checkInstallStatus();
  }

  void _checkInstallStatus() {
    _isInstalled = widget.dirProvider.isGameInstalled(widget.game.installPath);
  }

  Future<void> _handleInstall() async {
    // Step 1: Ask user to select install location
    final selectedPath = await InstallLocationPickerDialog.show(context, widget.dirProvider, widget.game.name);

    if (selectedPath == null || !mounted) {
      return; // User cancelled
    }

    // Step 2: Show progress dialog
    final progressController = StreamController<InstallProgress>.broadcast();

    // Start the installation in the background
    final installFuture = widget.opsProvider.installGameWithProgress(widget.game, selectedPath, progressController);

    // Show progress dialog
    final success = await InstallProgressDialog.show(context, widget.game.name, progressController.stream);

    // Wait for installation to complete
    final result = await installFuture;

    if (mounted) {
      if (result.success) {
        // Update game with install path if needed
        // You might want to save this to your game repository
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('${widget.game.name} installed successfully!'), backgroundColor: Colors.green),
        );

        setState(() {
          _isInstalled = true;
        });
      } else if (success == false) {
        // Error was already shown in dialog, but we can show a snackbar too
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Failed to install ${widget.game.name}'), backgroundColor: Colors.red));
      }
    }
  }

  Future<void> _handlePlay() async {
    final result = await widget.opsProvider.playGame(widget.game, widget.game.installPath);

    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(result.message), backgroundColor: result.success ? Colors.green : Colors.red),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final isInstalling = widget.opsProvider.isInstalling(widget.game.id);
    final isRunning = widget.opsProvider.isRunning(widget.game.id);

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(widget.game.name, style: Theme.of(context).textTheme.headlineSmall),
            const SizedBox(height: 8),
            if (widget.game.type != null)
              Chip(label: Text(widget.game.type!.toUpperCase()), backgroundColor: colorScheme.secondaryContainer),
            const SizedBox(height: 16),
            Row(
              children: [
                // Install button
                if (!_isInstalled && !isInstalling)
                  FilledButton.icon(
                    onPressed: _handleInstall,
                    icon: const Icon(Icons.download),
                    label: const Text('Install'),
                  ),

                // Installing indicator
                if (isInstalling) ...[
                  const SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2)),
                  const SizedBox(width: 8),
                  Text('Installing...', style: TextStyle(color: colorScheme.primary)),
                ],

                // Play button
                if (_isInstalled && !isInstalling) ...[
                  FilledButton.icon(
                    onPressed: isRunning ? null : _handlePlay,
                    icon: Icon(isRunning ? Icons.sports_esports : Icons.play_arrow),
                    label: Text(isRunning ? 'Running' : 'Play'),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }
}
