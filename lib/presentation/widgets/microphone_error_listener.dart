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
  String? _currentErrorMessage;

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
    
    if (!mounted) {
      debugPrint('🎤 MicrophoneErrorListener: Widget not mounted');
      return;
    }

    setState(() {
      _currentErrorMessage = errorMessage;
    });
    
    debugPrint('🎤 MicrophoneErrorListener: Error message set, will display overlay');
  }

  void _dismissError() {
    setState(() {
      _currentErrorMessage = null;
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
    return Stack(
      children: [
        widget.child,
        if (_currentErrorMessage != null)
          Positioned.fill(
            child: _buildErrorOverlay(context, _currentErrorMessage!),
          ),
      ],
    );
  }

  Widget _buildErrorOverlay(BuildContext context, String errorMessage) {
    final colorScheme = Theme.of(context).colorScheme;
    
    return Material(
      color: Colors.black54,
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 500),
          child: Card(
            elevation: 8,
            margin: const EdgeInsets.all(24),
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(Icons.mic_off_rounded, size: 48, color: colorScheme.error),
                      const SizedBox(width: 16),
                      Expanded(
                        child: Text(
                          'Microphone Not Available',
                          style: Theme.of(context).textTheme.headlineSmall,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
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
                  const SizedBox(height: 24),
                  Align(
                    alignment: Alignment.centerRight,
                    child: FilledButton(
                      onPressed: _dismissError,
                      child: const Text('OK'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
