import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';

import '../../data/services/sip_backend_service.dart';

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
    _errorSubscription = _sipBackend.microphoneErrors.listen(_onMicrophoneError);
  }

  @override
  void dispose() {
    _errorSubscription?.cancel();
    super.dispose();
  }

  void _onMicrophoneError(String errorMessage) {
    if (!mounted) return;

    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        icon: Icon(Icons.mic_off_rounded, size: 48, color: Theme.of(context).colorScheme.error),
        title: const Text('Microphone Not Available'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(errorMessage),
            const SizedBox(height: 16),
            Text('Please check:', style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.bold)),
            const SizedBox(height: 8),
            _buildCheckItem('A microphone is plugged in and connected'),
            if (Platform.isWindows) ...[
              _buildCheckItem('Microphone is enabled in Windows Settings'),
              _buildCheckItem('Privacy & Security > Microphone > Desktop apps'),
            ] else if (Platform.isMacOS) ...[
              _buildCheckItem('Microphone is enabled in System Preferences'),
              _buildCheckItem('Security & Privacy > Privacy > Microphone'),
            ] else ...[
              _buildCheckItem('Microphone is enabled in system settings'),
              _buildCheckItem('No other app is using the microphone'),
            ],
          ],
        ),
        actions: [FilledButton(onPressed: () => Navigator.of(context).pop(), child: const Text('OK'))],
      ),
    );
  }

  Widget _buildCheckItem(String text) {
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
