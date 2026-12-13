import 'package:material_ui/material_ui.dart';
import 'package:desktop_updater/desktop_updater.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../data/services/app_update_service.dart';
import '../../presentation/providers/server_provider.dart';
import 'appimage_update_control.dart';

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
  /// URL to the app-archive.json manifest on the cloud server.
  final String cloudManifestUrl;

  const UpdateCheckerWidget({
    super.key,
    this.cloudManifestUrl = AppUpdateService.defaultCloudManifestUrl,
  });

  @override
  State<UpdateCheckerWidget> createState() => _UpdateCheckerWidgetState();
}

class _UpdateCheckerWidgetState extends State<UpdateCheckerWidget> {
  static const _skippedVersionKey = 'update_skipped_version';

  DesktopUpdaterController? _controller;
  String? _errorMessage;
  bool _isManuallyChecking = false;
  bool _isCheckingVersion = false;
  int _controllerKey = 0;
  String? _activeSourceUrl;
  VoidCallback? _skipWatcher;

  bool _hasPendingUpdate(DesktopUpdaterController controller) {
    final state = controller.state;
    return state is UpdateAvailable ||
        state is UpdateFreshInstallRequired ||
        state is UpdateBlockedBySupportPolicy ||
        state is UpdateDownloading ||
        state is UpdateReadyToInstall ||
        state is UpdateInstalling;
  }

  @override
  void initState() {
    super.initState();
    _initializeController();
  }

  @override
  void dispose() {
    if (_skipWatcher != null) _controller?.removeListener(_skipWatcher!);
    AppUpdateService().dispose();
    super.dispose();
  }

  void _initializeController() {
    setState(() => _isCheckingVersion = true);
    Future.microtask(() async {
      try {
        final lanBase = SelectedServer.ipAddress != null
            ? 'http://${SelectedServer.ipAddress}'
            : 'http://lannexus.local';
        final service = AppUpdateService();
        final controller = await service.getTrustedController(
          lanBaseUrl: lanBase,
          cloudManifestUrl: widget.cloudManifestUrl,
        );
        if (mounted) {
          setState(() {
            _controller = controller;
            _activeSourceUrl = AppUpdateService().activeSourceUrl;
          });
          _attachSkipWatcher(controller);
          _restoreSkipFromPrefs(controller);
          _waitForVersionCheck(controller);
        }
      } catch (e) {
        if (mounted) {
          setState(() {
            _errorMessage = 'Failed to initialize updater: $e';
            _isCheckingVersion = false;
          });
        }
      }
    });
  }

  /// Clears the checking indicator once the controller notifies (update found)
  /// or after a 12-second timeout (no-update path never notifies).
  void _waitForVersionCheck(DesktopUpdaterController controller) {
    bool done = false;
    void finish() {
      if (!done && mounted) {
        done = true;
        setState(() => _isCheckingVersion = false);
      }
    }

    late VoidCallback once;
    once = () {
      finish();
      controller.removeListener(once);
    };
    controller.addListener(once);
    Future.delayed(const Duration(seconds: 12), finish);
  }

  /// Watches the controller for skip changes and persists to prefs.
  void _attachSkipWatcher(DesktopUpdaterController controller) {
    if (_skipWatcher != null) _controller?.removeListener(_skipWatcher!);
    _skipWatcher = () async {
      if (controller.skipUpdate && controller.appVersion != null) {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString(_skippedVersionKey, controller.appVersion!);
      }
    };
    controller.addListener(_skipWatcher!);
  }

  /// Restores a persisted skip if the available version matches the stored one.
  void _restoreSkipFromPrefs(DesktopUpdaterController controller) {
    void tryRestore() {
      if (!_hasPendingUpdate(controller)) return;
      SharedPreferences.getInstance().then((prefs) {
        final skipped = prefs.getString(_skippedVersionKey);
        if (skipped != null &&
            skipped == controller.appVersion &&
            !controller.skipUpdate) {
          controller.makeSkipUpdate();
        }
      });
    }

    // If version check already completed, restore immediately.
    if (_hasPendingUpdate(controller) || controller.appVersion != null) {
      tryRestore();
    } else {
      // Otherwise wait for the first notification from checkVersion.
      late VoidCallback once;
      once = () {
        tryRestore();
        controller.removeListener(once);
      };
      controller.addListener(once);
    }
  }

  Future<void> _manuallyCheckForUpdates() async {
    setState(() {
      _isManuallyChecking = true;
      _isCheckingVersion = true;
    });

    try {
      final lanBase = SelectedServer.ipAddress != null
          ? 'http://${SelectedServer.ipAddress}'
          : 'http://lannexus.local';
      final service = AppUpdateService();
      final controller = await service.getTrustedController(
        lanBaseUrl: lanBase,
        cloudManifestUrl: widget.cloudManifestUrl,
      );
      if (mounted) {
        setState(() {
          _controller = controller;
          _activeSourceUrl = AppUpdateService().activeSourceUrl;
          _controllerKey++;
        });
        _attachSkipWatcher(controller);
        _restoreSkipFromPrefs(controller);
        _waitForVersionCheck(controller);
      }
    } catch (e) {
      debugPrint('Error during manual update check: $e');
    }

    if (mounted) setState(() => _isManuallyChecking = false);
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    if (_errorMessage != null) {
      return Container(
        padding: const EdgeInsets.all(24),
        decoration: BoxDecoration(
          color: colorScheme.surfaceContainerLow,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  Icons.system_update_alt_outlined,
                  color: colorScheme.primary,
                ),
                const SizedBox(width: 12),
                Text(
                  'Software Updates',
                  style: textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: colorScheme.errorContainer,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Row(
                children: [
                  Icon(
                    Icons.error_outline,
                    color: colorScheme.onErrorContainer,
                  ),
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
                        Text(
                          _errorMessage!,
                          style: textTheme.bodySmall?.copyWith(
                            color: colorScheme.onErrorContainer,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            Text(
              'To enable updates, configure the app-archive.json URL.\nSee UPDATER_SETUP.md for details.',
              style: textTheme.bodySmall?.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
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
          decoration: BoxDecoration(
            color: colorScheme.surfaceContainerLow,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Row(
            children: [
              Icon(
                Icons.system_update_alt_outlined,
                color: colorScheme.primary,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Software Updates',
                      style: textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    if (_activeSourceUrl != null) ...[
                      const SizedBox(height: 2),
                      Row(
                        children: [
                          Icon(
                            Icons.dns_outlined,
                            size: 12,
                            color: colorScheme.onSurfaceVariant,
                          ),
                          const SizedBox(width: 4),
                          Flexible(
                            child: Text(
                              _activeSourceUrl!,
                              style: textTheme.labelSmall?.copyWith(
                                color: colorScheme.onSurfaceVariant,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
              FilledButton.tonal(
                onPressed: _isManuallyChecking
                    ? null
                    : _manuallyCheckForUpdates,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (_isManuallyChecking)
                      const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    else
                      const Icon(Icons.refresh, size: 18),
                    const SizedBox(width: 8),
                    Text(
                      _isManuallyChecking ? 'Checking...' : 'Check for Updates',
                    ),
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
            child: ListenableBuilder(
              listenable: _controller!,
              builder: (context, _) {
                final needUpdate = _hasPendingUpdate(_controller!);
                final skipped = _controller!.skipUpdate;
                final state = _controller!.state;

                // Checking in progress
                if (_isCheckingVersion) {
                  return Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: colorScheme.surfaceContainerLow,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Row(
                      children: [
                        SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: colorScheme.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Text(
                          'Checking for updates…',
                          style: textTheme.bodySmall?.copyWith(
                            color: colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  );
                }

                // Update available but skipped
                if (skipped) {
                  return Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 12,
                    ),
                    decoration: BoxDecoration(
                      color: colorScheme.surfaceContainerLow,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          Icons.update_disabled_outlined,
                          color: colorScheme.onSurfaceVariant,
                          size: 20,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Update skipped',
                            style: textTheme.bodySmall?.copyWith(
                              color: colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                        TextButton(
                          onPressed: () async {
                            // Clear persisted skip so the update card shows again
                            final prefs = await SharedPreferences.getInstance();
                            await prefs.remove(_skippedVersionKey);
                            _manuallyCheckForUpdates();
                          },
                          child: const Text('View update'),
                        ),
                      ],
                    ),
                  );
                }

                if (state is UpdateFailed) {
                  return Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: colorScheme.errorContainer,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(
                          Icons.error_outline,
                          color: colorScheme.onErrorContainer,
                          size: 20,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Update check failed',
                                style: textTheme.bodySmall?.copyWith(
                                  color: colorScheme.onErrorContainer,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                '${state.error}',
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: textTheme.bodySmall?.copyWith(
                                  color: colorScheme.onErrorContainer,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  );
                }

                // No update available
                if (!needUpdate) {
                  return Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: colorScheme.surfaceContainerLow,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          Icons.check_circle_outline,
                          color: colorScheme.primary,
                          size: 20,
                        ),
                        const SizedBox(width: 8),
                        Text(
                          "You're up to date!",
                          style: textTheme.bodySmall?.copyWith(
                            color: colorScheme.primary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  );
                }

                if (AppImageUpdateControl.canHandle(_controller!)) {
                  return Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: colorScheme.surfaceContainerLow,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: AppImageUpdateControl(
                      key: ValueKey(_controllerKey),
                      controller: _controller!,
                      mandatory:
                          state is UpdateBlockedBySupportPolicy ||
                          (state is UpdateFreshInstallRequired &&
                              state.mandatory),
                    ),
                  );
                }

                // Update available and not skipped – show the package card
                return DesktopUpdateDirectCard(
                  key: ValueKey(_controllerKey),
                  controller: _controller!,
                  child: const SizedBox.shrink(),
                );
              },
            ),
          ),
      ],
    );
  }
}
