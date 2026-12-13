import 'package:desktop_updater/desktop_updater.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/services/appimage_update_service.dart';

class AppImageUpdateControl extends StatefulWidget {
  const AppImageUpdateControl({
    super.key,
    required this.controller,
    this.mandatory = false,
  });

  final DesktopUpdaterController controller;
  final bool mandatory;

  static bool canHandle(DesktopUpdaterController controller) =>
      AppImageUpdateService.runningAppImage != null &&
      (controller.state is UpdateFreshInstallRequired ||
          controller.state is UpdateBlockedBySupportPolicy) &&
      controller.activeDescriptor?.platform == 'linux';

  @override
  State<AppImageUpdateControl> createState() => _AppImageUpdateControlState();
}

class _AppImageUpdateControlState extends State<AppImageUpdateControl> {
  bool _working = false;
  bool _installed = false;
  double? _progress;
  String? _error;

  Future<void> _install() async {
    final descriptor = widget.controller.activeDescriptor;
    final appImagePath = AppImageUpdateService.runningAppImage;
    if (descriptor == null || appImagePath == null) return;
    setState(() {
      _working = true;
      _error = null;
      _progress = null;
    });
    try {
      await AppImageUpdateService.downloadAndInstall(
        descriptor: descriptor,
        appImagePath: appImagePath,
        onProgress: (received, total) {
          if (mounted)
            setState(
              () => _progress = received == total ? null : received / total,
            );
        },
      );
      if (mounted) setState(() => _installed = true);
    } catch (error) {
      if (mounted) setState(() => _error = 'Update failed: $error');
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  Future<void> _restart() async {
    final appImagePath = AppImageUpdateService.runningAppImage;
    if (appImagePath == null) return;
    setState(() {
      _working = true;
      _error = null;
    });
    try {
      await AppImageUpdateService.restart(appImagePath);
    } catch (error) {
      if (mounted) setState(() => _error = 'Restart failed: $error');
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          _installed
              ? 'Update installed. Restart to apply.'
              : 'Version ${widget.controller.appVersion} is available.',
        ),
        if (_working) ...[
          const SizedBox(height: 12),
          LinearProgressIndicator(value: _progress),
        ],
        if (_error != null) ...[
          const SizedBox(height: 12),
          Text(_error!, style: TextStyle(color: colorScheme.error)),
        ],
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            FilledButton.icon(
              onPressed: _working ? null : (_installed ? _restart : _install),
              icon: Icon(
                _installed ? Icons.restart_alt_rounded : Icons.download_rounded,
              ),
              label: Text(_installed ? 'Restart Now' : 'Install Update'),
            ),
            if (!_installed && widget.controller.activeFreshInstall != null)
              TextButton.icon(
                onPressed: _working
                    ? null
                    : widget.controller.openFreshInstallDownload,
                icon: const Icon(Icons.open_in_new_rounded),
                label: const Text('Download Manually'),
              ),
            if (!widget.mandatory && !_installed)
              TextButton(
                onPressed: _working ? null : widget.controller.makeSkipUpdate,
                child: const Text('Skip'),
              ),
          ],
        ),
      ],
    );
  }
}
