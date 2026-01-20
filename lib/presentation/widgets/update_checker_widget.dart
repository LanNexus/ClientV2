import 'package:desktop_updater/updater_controller.dart';
import 'package:flutter/material.dart';
import 'package:desktop_updater/desktop_updater.dart';
import '../../data/services/app_update_service.dart';

/// Widget that displays update status and allows checking for updates
///
/// To use this widget, you need to:
/// 1. Host an app-archive.json file at a public URL
/// 2. Pass the URL to this widget
///
/// Example:
/// ```dart
/// UpdateCheckerWidget(
///   appArchiveUrl: 'https://yoursite.com/app-archive.json',
/// )
/// ```
class UpdateCheckerWidget extends StatefulWidget {
  /// URL to the app-archive.json file containing update information
  /// If not provided, will try to use a default from environment or config
  final String? appArchiveUrl;

  const UpdateCheckerWidget({super.key, this.appArchiveUrl});

  @override
  State<UpdateCheckerWidget> createState() => _UpdateCheckerWidgetState();
}

class _UpdateCheckerWidgetState extends State<UpdateCheckerWidget> {
  DesktopUpdaterController? _controller;
  String? _errorMessage;
  bool _isManuallyChecking = false;
  int _controllerKey = 0;

  @override
  void initState() {
    super.initState();
    _initializeController();
  }

  DesktopUpdaterController _createController() {
    // Use provided URL or a default placeholder
    final url = widget.appArchiveUrl ?? 'http://localhost:8080/test.json'; // TODO: Replace with your actual URL

    return DesktopUpdaterController(
      appArchiveUrl: Uri.parse(url),
      localization: const DesktopUpdateLocalization(
        updateAvailableText: "Update Available",
        newVersionAvailableText: "{} {} is available",
        newVersionLongText:
            "New version is ready to download. Click the button below to start downloading. This will download {} MB of data.",
        restartText: "Restart to Update",
        warningTitleText: "Restart Required",
        restartWarningText:
            "A restart is required to complete the update installation.\nAny unsaved changes will be lost. Would you like to restart now?",
        warningCancelText: "Not Now",
        warningConfirmText: "Restart",
      ),
    );
  }

  void _initializeController() {
    try {
      _controller = _createController();
    } catch (e) {
      setState(() {
        _errorMessage = 'Failed to initialize updater: $e';
      });
    }
  }

  Future<void> _manuallyCheckForUpdates() async {
    setState(() {
      _isManuallyChecking = true;
    });

    try {
      // Create a completely new controller to force a fresh check
      _controller = _createController();
      _controllerKey++; // Force widget rebuild with new controller

      // Wait a bit to allow the new controller to initialize and check
      await Future.delayed(const Duration(milliseconds: 800));
    } catch (e) {
      debugPrint('Error during manual update check: $e');
    }

    if (mounted) {
      setState(() {
        _isManuallyChecking = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    if (_errorMessage != null) {
      return Container(
        padding: const EdgeInsets.all(24),
        decoration: BoxDecoration(color: colorScheme.surfaceContainerLow, borderRadius: BorderRadius.circular(12)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.system_update_alt_outlined, color: colorScheme.primary),
                const SizedBox(width: 12),
                Text('Software Updates', style: textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600)),
              ],
            ),
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(color: colorScheme.errorContainer, borderRadius: BorderRadius.circular(8)),
              child: Row(
                children: [
                  Icon(Icons.error_outline, color: colorScheme.onErrorContainer),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Configuration Required',
                          style: textTheme.titleSmall?.copyWith(
                            color: colorScheme.onErrorContainer,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(_errorMessage!, style: textTheme.bodySmall?.copyWith(color: colorScheme.onErrorContainer)),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            Text(
              'To enable updates, configure the app-archive.json URL.\nSee UPDATER_SETUP.md for details.',
              style: textTheme.bodySmall?.copyWith(color: colorScheme.onSurfaceVariant),
            ),
          ],
        ),
      );
    }

    // Use the built-in DesktopUpdateDirectCard widget from the package
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Manual check button
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(color: colorScheme.surfaceContainerLow, borderRadius: BorderRadius.circular(12)),
          child: Row(
            children: [
              Icon(Icons.system_update_alt_outlined, color: colorScheme.primary),
              const SizedBox(width: 12),
              Expanded(
                child: Text('Software Updates', style: textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600)),
              ),
              FilledButton.tonal(
                onPressed: _isManuallyChecking ? null : _manuallyCheckForUpdates,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (_isManuallyChecking)
                      const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                    else
                      const Icon(Icons.refresh, size: 18),
                    const SizedBox(width: 8),
                    Text(_isManuallyChecking ? 'Checking...' : 'Check for Updates'),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        // Update card with refresh capability
        if (_controller != null)
          Theme(
            data: Theme.of(context).copyWith(
              colorScheme: colorScheme.copyWith(
                surfaceContainerLowest: colorScheme.surfaceContainerLow,
                surfaceContainerLow: colorScheme.surfaceContainerLow,
                surfaceContainerHighest: colorScheme.surfaceContainerHighest,
              ),
            ),
            child: DesktopUpdateDirectCard(
              key: ValueKey(_controllerKey), // Force rebuild with new controller
              controller: _controller!,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Row(
                  children: [
                    Icon(Icons.info_outline, color: colorScheme.onSurfaceVariant, size: 20),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Updates are checked automatically on app launch. Click "Check for Updates" above to check again.',
                        style: textTheme.bodySmall?.copyWith(color: colorScheme.onSurfaceVariant),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }
}
