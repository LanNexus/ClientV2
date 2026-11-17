import 'dart:async';

import 'package:material_ui/material_ui.dart';

/// Dialog showing installation progress
class InstallProgressDialog extends StatefulWidget {
  final String gameName;
  final Stream<InstallProgress> progressStream;

  const InstallProgressDialog({super.key, required this.gameName, required this.progressStream});

  @override
  State<InstallProgressDialog> createState() => _InstallProgressDialogState();

  /// Shows the install progress dialog
  static Future<bool?> show(BuildContext context, String gameName, Stream<InstallProgress> progressStream) {
    return showDialog<bool>(
      context: context,
      useRootNavigator: false,
      barrierDismissible: false,
      builder: (context) => InstallProgressDialog(gameName: gameName, progressStream: progressStream),
    );
  }
}

class _InstallProgressDialogState extends State<InstallProgressDialog> {
  InstallProgress _progress = InstallProgress(status: 'Initializing...', downloadProgress: 0.0, isComplete: false);
  StreamSubscription<InstallProgress>? _progressSub;

  @override
  void initState() {
    super.initState();
    _progressSub = widget.progressStream.listen(
      (progress) {
        if (mounted) {
          setState(() {
            _progress = progress;
          });

          // Auto-close on completion after a delay
          if (progress.isComplete && !progress.hasError) {
            Future.delayed(const Duration(seconds: 1), () {
              if (mounted) {
                Navigator.of(context).pop(true);
              }
            });
          }
        }
      },
      onError: (error) {
        if (mounted) {
          setState(() {
            _progress = InstallProgress(
              status: 'Error: $error',
              downloadProgress: 0.0,
              isComplete: true,
              hasError: true,
            );
          });
        }
      },
    );
  }

  @override
  void dispose() {
    _progressSub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return PopScope(
      canPop: _progress.isComplete,
      child: AlertDialog(
        title: Row(
          children: [
            Icon(
              _progress.hasError
                  ? Icons.error_outline
                  : _progress.isComplete
                  ? Icons.check_circle_outline
                  : Icons.downloading,
              color: _progress.hasError
                  ? colorScheme.error
                  : _progress.isComplete
                  ? colorScheme.primary
                  : colorScheme.onSurfaceVariant,
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Text(
                _progress.isComplete
                    ? (_progress.hasError ? 'Installation Failed' : 'Installation Complete')
                    : 'Installing ${widget.gameName}',
                style: textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w600),
              ),
            ),
          ],
        ),
        content: SizedBox(
          width: 400,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Status text
              Text(
                _progress.status,
                style: textTheme.bodyMedium?.copyWith(
                  color: _progress.hasError ? colorScheme.error : colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 24),

              // Progress bar
              if (!_progress.isComplete || _progress.hasError) ...[
                ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: LinearProgressIndicator(
                    value: _progress.downloadProgress > 0 ? _progress.downloadProgress : null,
                    minHeight: 8,
                    backgroundColor: colorScheme.surfaceContainerHighest,
                    valueColor: AlwaysStoppedAnimation<Color>(
                      _progress.hasError ? colorScheme.error : colorScheme.primary,
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                if (_progress.downloadProgress > 0)
                  Text(
                    '${(_progress.downloadProgress * 100).toStringAsFixed(1)}%',
                    style: textTheme.labelSmall?.copyWith(color: colorScheme.onSurfaceVariant),
                  ),
              ],

              // Success icon
              if (_progress.isComplete && !_progress.hasError) ...[
                Center(child: Icon(Icons.check_circle, size: 64, color: colorScheme.primary)),
              ],
            ],
          ),
        ),
        actions: [
          if (_progress.isComplete)
            FilledButton(
              onPressed: () => Navigator.of(context).pop(!_progress.hasError),
              child: Text(_progress.hasError ? 'Close' : 'Done'),
            ),
        ],
      ),
    );
  }
}

/// Model for installation progress
class InstallProgress {
  final String status;
  final double downloadProgress; // 0.0 to 1.0
  final bool isComplete;
  final bool hasError;

  InstallProgress({
    required this.status,
    required this.downloadProgress,
    required this.isComplete,
    this.hasError = false,
  });
}
