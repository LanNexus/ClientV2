import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';

import '../../data/services/sip_backend_service.dart';
import '../../main.dart';

class MicrophoneErrorListener extends StatefulWidget {
  const MicrophoneErrorListener({required this.child, super.key});

  final Widget child;

  @override
  State<MicrophoneErrorListener> createState() => _MicrophoneErrorListenerState();
}

class _MicrophoneErrorListenerState extends State<MicrophoneErrorListener> {
  final SipBackendService _sipBackend = SipBackendService.instance;
  StreamSubscription<String>? _errorSubscription;

  @override
  void initState() {
    super.initState();
    debugPrint('🎤 MicrophoneErrorListener: Subscribing to microphone errors stream');
    _errorSubscription = _sipBackend.microphoneErrors.listen(_onMicrophoneError);
    debugPrint('🎤 MicrophoneErrorListener: Subscription active');
  }

  @override
  void dispose() {
    _errorSubscription?.cancel();
    super.dispose();
  }

  void _onMicrophoneError(String errorMessage) {
    debugPrint('🎤 MicrophoneErrorListener: Error received: $errorMessage');

    // Use the global navigator key to get the context
    final navigatorContext = navigatorKey.currentContext;
    if (navigatorContext == null) {
      debugPrint('🎤 MicrophoneErrorListener: No navigator context available');
      return;
    }

    // Schedule the dialog to show after the current frame
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final currentContext = navigatorKey.currentContext;
      if (currentContext == null) {
        debugPrint('🎤 MicrophoneErrorListener: Navigator context no longer available after frame');
        return;
      }

      debugPrint('🎤 MicrophoneErrorListener: Showing error dialog');

      showDialog(
        context: currentContext,
        builder: (context) => AlertDialog(
          icon: Icon(Icons.mic_off_rounded, size: 48, color: Theme.of(context).colorScheme.error),
          title: const Text('Microphone Not Available'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(errorMessage),
              const SizedBox(height: 16),
              Text(
                'Please check:',
                style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 8),
              _buildCheckItem(context, 'A microphone is plugged in and connected'),
              if (Platform.isWindows) ...[
                _buildCheckItem(context, 'Microphone is enabled in Windows Settings'),
                _buildCheckItem(context, 'Privacy & Security > Microphone > Desktop apps'),
              ] else if (Platform.isMacOS) ...[
                _buildCheckItem(context, 'Microphone is enabled in System Preferences'),
                _buildCheckItem(context, 'Security & Privacy > Privacy > Microphone'),
              ] else ...[
                _buildCheckItem(context, 'Microphone is enabled in system settings'),
                _buildCheckItem(context, 'No other app is using the microphone'),
              ],
            ],
          ),
          actions: [FilledButton(onPressed: () => Navigator.of(context).pop(), child: const Text('OK'))],
        ),
      );
    });
  }

  Widget _buildCheckItem(BuildContext context, String text) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.check_circle_outline, size: 16, color: Theme.of(context).colorScheme.primary),
          const SizedBox(width: 8),
          Expanded(child: Text(text, style: Theme.of(context).textTheme.bodySmall)),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return widget.child;
  }
}
