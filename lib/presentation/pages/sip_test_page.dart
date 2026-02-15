import 'dart:async';

import 'package:flutter/material.dart';
import 'package:sip_ua/sip_ua.dart';

import '../../data/services/app_settings_service.dart';
import '../../data/services/sip_backend_service.dart';

class SipTestPage extends StatefulWidget {
  const SipTestPage({super.key});

  @override
  State<SipTestPage> createState() => _SipTestPageState();
}

class _SipTestPageState extends State<SipTestPage> {
  final SipBackendService _sipBackend = SipBackendService.instance;
  final AppSettingsService _settingsService = AppSettingsService();
  RegistrationState _registrationState = RegistrationState(state: RegistrationStateEnum.NONE);
  String? _statusMessage;

  // SIP configuration controllers
  final TextEditingController _displayNameController = TextEditingController(text: 'Test User');
  final TextEditingController _usernameController = TextEditingController(text: '1000');
  final TextEditingController _authUserController = TextEditingController(text: '1000');
  final TextEditingController _passwordController = TextEditingController(text: '1234');
  final TextEditingController _serverController = TextEditingController(text: 'sip.example.com');
  final TextEditingController _sipDomainController = TextEditingController(text: 'sip.example.com');
  final TextEditingController _portController = TextEditingController(text: '8089');
  bool _useSecureWebSocket = false;

  // Call controllers
  final TextEditingController _callDestinationController = TextEditingController();
  String? _activeCallId;
  String? _incomingCallId;
  int _trackedCallsCount = 0;
  int _callStackDepth = 0;
  bool _isCalling = false;
  bool _isSavingSipSettings = false;

  @override
  void initState() {
    super.initState();
    _sipBackend.addListener(_onSipBackendChanged);
    _attachSipSettingsListeners();
    unawaited(_sipBackend.initialize());
    _onSipBackendChanged();
    unawaited(_loadSipSettings());
  }

  void _onSipBackendChanged() {
    if (!mounted) return;
    setState(() {
      _registrationState = _sipBackend.registrationState;
      _statusMessage = _sipBackend.statusMessage;
      _activeCallId = _sipBackend.activeCallId;
      _incomingCallId = _sipBackend.incomingCallId;
      _isCalling = _sipBackend.isCalling;
      _trackedCallsCount = _sipBackend.trackedCallsCount;
      _callStackDepth = _sipBackend.callStackDepth;
    });
  }

  void _attachSipSettingsListeners() {
    _displayNameController.addListener(_onSipSettingsChanged);
    _usernameController.addListener(_onSipSettingsChanged);
    _authUserController.addListener(_onSipSettingsChanged);
    _passwordController.addListener(_onSipSettingsChanged);
    _serverController.addListener(_onSipSettingsChanged);
    _sipDomainController.addListener(_onSipSettingsChanged);
    _portController.addListener(_onSipSettingsChanged);
  }

  void _removeSipSettingsListeners() {
    _displayNameController.removeListener(_onSipSettingsChanged);
    _usernameController.removeListener(_onSipSettingsChanged);
    _authUserController.removeListener(_onSipSettingsChanged);
    _passwordController.removeListener(_onSipSettingsChanged);
    _serverController.removeListener(_onSipSettingsChanged);
    _sipDomainController.removeListener(_onSipSettingsChanged);
    _portController.removeListener(_onSipSettingsChanged);
  }

  void _onSipSettingsChanged() {
    unawaited(_saveSipSettings());
  }

  Future<void> _loadSipSettings() async {
    final settings = await _settingsService.getSipSettings();
    if (!mounted) return;

    setState(() {
      _displayNameController.text = settings.displayName;
      _usernameController.text = settings.username;
      _authUserController.text = settings.authUser;
      _passwordController.text = settings.password;
      _serverController.text = settings.server;
      _sipDomainController.text = settings.sipDomain;
      _portController.text = settings.port;
      _useSecureWebSocket = settings.useSecureWebSocket;
    });
  }

  Future<void> _saveSipSettings() async {
    if (_isSavingSipSettings) return;
    _isSavingSipSettings = true;
    try {
      final settings = SipSettings(
        displayName: _displayNameController.text,
        username: _usernameController.text,
        authUser: _authUserController.text,
        password: _passwordController.text,
        server: _serverController.text,
        sipDomain: _sipDomainController.text,
        port: _portController.text,
        useSecureWebSocket: _useSecureWebSocket,
      );
      await _settingsService.setSipSettings(settings);
    } finally {
      _isSavingSipSettings = false;
    }
  }

  Future<void> _register() async {
    await _saveSipSettings();
    await _sipBackend.register(
      SipRegisterConfig(
        displayName: _displayNameController.text,
        username: _usernameController.text,
        authUser: _authUserController.text,
        password: _passwordController.text,
        server: _serverController.text,
        sipDomain: _sipDomainController.text,
        port: _portController.text,
        useSecureWebSocket: _useSecureWebSocket,
      ),
    );
    _onSipBackendChanged();
  }

  Future<void> _unregister() async {
    await _sipBackend.unregister();
    _onSipBackendChanged();
  }

  Future<void> _makeCall() async {
    await _sipBackend.makeCall(_callDestinationController.text);
    _onSipBackendChanged();
  }

  Future<void> _hangUp() async {
    await _sipBackend.hangUp();
    _onSipBackendChanged();
  }

  @override
  void dispose() {
    _sipBackend.removeListener(_onSipBackendChanged);
    _removeSipSettingsListeners();
    unawaited(_saveSipSettings());
    _displayNameController.dispose();
    _usernameController.dispose();
    _authUserController.dispose();
    _passwordController.dispose();
    _serverController.dispose();
    _sipDomainController.dispose();
    _portController.dispose();
    _callDestinationController.dispose();
    super.dispose();
  }

  Color _getStatusColor() {
    switch (_registrationState.state) {
      case RegistrationStateEnum.REGISTERED:
        return Colors.green;
      case RegistrationStateEnum.REGISTRATION_FAILED:
        return Colors.red;
      default:
        return Colors.grey;
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Scaffold(
      body: CustomScrollView(
        slivers: [
          SliverAppBar.large(
            title: const Text('SIP UA Test'),
            actions: [
              Container(
                margin: const EdgeInsets.symmetric(horizontal: 16),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                decoration: BoxDecoration(
                  color: _getStatusColor().withOpacity(0.2),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: _getStatusColor(), width: 1),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.circle, size: 8, color: _getStatusColor()),
                    const SizedBox(width: 8),
                    Text(
                      _registrationState.state.toString().split('.').last,
                      style: textTheme.bodySmall?.copyWith(color: _getStatusColor(), fontWeight: FontWeight.w600),
                    ),
                  ],
                ),
              ),
            ],
          ),
          SliverPadding(
            padding: const EdgeInsets.all(24),
            sliver: SliverList(
              delegate: SliverChildListDelegate([
                // Status Card
                if (_statusMessage != null)
                  Card(
                    color: colorScheme.surfaceContainerLow,
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Row(
                        children: [
                          Icon(Icons.info_outline, color: colorScheme.primary),
                          const SizedBox(width: 16),
                          Expanded(child: Text(_statusMessage!, style: textTheme.bodyLarge)),
                        ],
                      ),
                    ),
                  ),
                const SizedBox(height: 24),

                // Connection Tips
                Card(
                  color: colorScheme.secondaryContainer,
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(Icons.tips_and_updates, color: colorScheme.onSecondaryContainer),
                            const SizedBox(width: 12),
                            Text(
                              'Connection Tips',
                              style: textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.bold,
                                color: colorScheme.onSecondaryContainer,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        Text(
                          '• WebSocket port is usually 8089 or 7443 (not standard SIP port 5060)\n'
                          '• If "Connection closed before header" error: server may not support WebSocket\n'
                          '• Try toggling WSS on/off if connection fails\n'
                          '• Check if server requires specific path (e.g., /ws)\n'
                          '• If REGISTER gets 403: verify SIP Domain/Realm and Auth User (often differs from extension)',
                          style: textTheme.bodySmall?.copyWith(color: colorScheme.onSecondaryContainer),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 24),

                // Registration Section
                Text('SIP Server Configuration', style: textTheme.headlineSmall),
                const SizedBox(height: 16),
                Card(
                  color: colorScheme.surfaceContainerHighest,
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      children: [
                        TextField(
                          controller: _displayNameController,
                          decoration: const InputDecoration(
                            labelText: 'Display Name',
                            border: OutlineInputBorder(),
                            prefixIcon: Icon(Icons.person),
                          ),
                        ),
                        const SizedBox(height: 12),
                        TextField(
                          controller: _usernameController,
                          decoration: const InputDecoration(
                            labelText: 'Username',
                            border: OutlineInputBorder(),
                            prefixIcon: Icon(Icons.account_circle),
                          ),
                        ),
                        const SizedBox(height: 12),
                        TextField(
                          controller: _authUserController,
                          decoration: const InputDecoration(
                            labelText: 'Auth Username (optional)',
                            hintText: 'Defaults to Username',
                            border: OutlineInputBorder(),
                            prefixIcon: Icon(Icons.verified_user),
                          ),
                        ),
                        const SizedBox(height: 12),
                        TextField(
                          controller: _passwordController,
                          obscureText: true,
                          decoration: const InputDecoration(
                            labelText: 'Password',
                            border: OutlineInputBorder(),
                            prefixIcon: Icon(Icons.lock),
                          ),
                        ),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            Expanded(
                              flex: 3,
                              child: TextField(
                                controller: _serverController,
                                decoration: const InputDecoration(
                                  labelText: 'SIP Server',
                                  border: OutlineInputBorder(),
                                  prefixIcon: Icon(Icons.dns),
                                ),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              flex: 1,
                              child: TextField(
                                controller: _portController,
                                decoration: const InputDecoration(labelText: 'Port', border: OutlineInputBorder()),
                                keyboardType: TextInputType.number,
                              ),
                            ),
                          ],
                        ),
                        SwitchListTile(
                          value: _useSecureWebSocket,
                          onChanged: (value) {
                            setState(() {
                              _useSecureWebSocket = value;
                            });
                            unawaited(_saveSipSettings());
                          },
                          title: const Text('Use Secure WebSocket (WSS)'),
                          subtitle: Text(
                            _useSecureWebSocket ? 'Using wss:// protocol (secure)' : 'Using ws:// protocol (unsecure)',

                            style: TextStyle(fontSize: 12),
                          ),
                          secondary: Icon(
                            _useSecureWebSocket ? Icons.lock : Icons.lock_open,
                            color: _useSecureWebSocket ? Colors.green : Colors.orange,
                          ),
                        ),
                        const SizedBox(height: 12),
                        TextField(
                          controller: _sipDomainController,
                          decoration: const InputDecoration(
                            labelText: 'SIP Domain / Realm',
                            hintText: 'e.g., pbx.local (defaults to SIP Server)',
                            border: OutlineInputBorder(),
                            prefixIcon: Icon(Icons.language),
                          ),
                        ),
                        const SizedBox(height: 16),
                        Row(
                          children: [
                            Expanded(
                              child: FilledButton.icon(
                                onPressed: _registrationState.state == RegistrationStateEnum.REGISTERED
                                    ? null
                                    : _register,
                                icon: const Icon(Icons.login),
                                label: const Text('Register'),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: FilledButton.tonalIcon(
                                onPressed: _registrationState.state == RegistrationStateEnum.REGISTERED
                                    ? _unregister
                                    : null,
                                icon: const Icon(Icons.logout),
                                label: const Text('Unregister'),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 24),

                // Call Controls Section
                Text('Call Controls', style: textTheme.headlineSmall),
                const SizedBox(height: 16),
                Card(
                  color: colorScheme.surfaceContainerHighest,
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      children: [
                        TextField(
                          controller: _callDestinationController,
                          decoration: const InputDecoration(
                            labelText: 'Destination (SIP URI or Number)',
                            hintText: 'sip:user@domain or 1234',
                            border: OutlineInputBorder(),
                            prefixIcon: Icon(Icons.phone),
                          ),
                          enabled: !_isCalling,
                        ),
                        const SizedBox(height: 16),
                        if (!_isCalling)
                          SizedBox(
                            width: double.infinity,
                            child: FilledButton.icon(
                              onPressed: _registrationState.state == RegistrationStateEnum.REGISTERED
                                  ? _makeCall
                                  : null,
                              icon: const Icon(Icons.call),
                              label: const Text('Make Call'),
                              style: FilledButton.styleFrom(
                                backgroundColor: Colors.green,
                                padding: const EdgeInsets.symmetric(vertical: 16),
                              ),
                            ),
                          )
                        else
                          Column(
                            children: [
                              SizedBox(
                                width: double.infinity,
                                child: FilledButton.icon(
                                  onPressed: _hangUp,
                                  icon: const Icon(Icons.call_end),
                                  label: const Text('Hang Up'),
                                  style: FilledButton.styleFrom(
                                    backgroundColor: Colors.red,
                                    padding: const EdgeInsets.symmetric(vertical: 16),
                                  ),
                                ),
                              ),
                            ],
                          ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 24),

                // Debug Info Section
                Text('Debug Information', style: textTheme.headlineSmall),
                const SizedBox(height: 16),
                Card(
                  color: colorScheme.surfaceContainerLow,
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _buildDebugRow('Registration State:', _registrationState.state.toString()),
                        const Divider(),
                        _buildDebugRow('Active Call:', _activeCallId ?? 'None'),
                        const Divider(),
                        _buildDebugRow('Incoming Call:', _incomingCallId ?? 'None'),
                        const Divider(),
                        _buildDebugRow('Tracked Calls:', _trackedCallsCount.toString()),
                        const Divider(),
                        _buildDebugRow('Call Stack Depth:', _callStackDepth.toString()),
                        const Divider(),
                        _buildDebugRow('Is Calling:', _isCalling.toString()),
                      ],
                    ),
                  ),
                ),
              ]),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDebugRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          Expanded(
            flex: 2,
            child: Text(label, style: const TextStyle(fontWeight: FontWeight.w600)),
          ),
          Expanded(
            flex: 3,
            child: Text(value, style: const TextStyle(fontFamily: 'monospace')),
          ),
        ],
      ),
    );
  }
}
