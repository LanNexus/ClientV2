import 'dart:async';

import 'package:flutter/material.dart';
import 'package:sip_ua/sip_ua.dart';

import '../../core/utils/dio_client.dart';
import '../../data/services/auth_service.dart';
import '../../data/services/sip_backend_service.dart';
import '../../data/services/voip_config_service.dart';
import '../../domain/entities/sip_configuration.dart';
import '../../domain/entities/user.dart';
import '../../domain/entities/voip_server_config.dart';
import '../providers/server_provider.dart';

class SipTestPage extends StatefulWidget {
  const SipTestPage({super.key});

  @override
  State<SipTestPage> createState() => _SipTestPageState();
}

class _SipTestPageState extends State<SipTestPage> {
  final SipBackendService _sipBackend = SipBackendService.instance;
  final AuthService _authService = AuthService();
  RegistrationState _registrationState = RegistrationState(state: RegistrationStateEnum.NONE);
  String? _statusMessage;
  StreamSubscription? _userSubscription;

  // Access singleton SIP configuration
  final SipConfiguration _sipConfig = SipConfiguration();

  // Track current user and voip config to rebuild combined config
  User? _currentUser;
  VoipServerConfig? _currentVoipConfig;

  // Prevent auto-reload from overwriting manual edits
  bool _hasAutoLoaded = false;

  // SIP configuration controllers - will be populated from server/user APIs
  final TextEditingController _displayNameController = TextEditingController();
  final TextEditingController _usernameController = TextEditingController();
  final TextEditingController _authUserController = TextEditingController();
  final TextEditingController _passwordController = TextEditingController();
  final TextEditingController _serverController = TextEditingController();
  final TextEditingController _sipDomainController = TextEditingController();
  final TextEditingController _portController = TextEditingController();

  // Call controllers
  final TextEditingController _callDestinationController = TextEditingController();
  String? _activeCallId;
  String? _incomingCallId;
  int _trackedCallsCount = 0;
  int _callStackDepth = 0;
  bool _isCalling = false;

  // Getter for current SIP configuration
  SipConfiguration get currentSipConfiguration {
    _updateModelFromControllers();
    return _sipConfig;
  }

  @override
  void initState() {
    super.initState();
    _sipBackend.addListener(_onSipBackendChanged);
    unawaited(_sipBackend.initialize());
    _onSipBackendChanged();
    unawaited(_loadServerVoipConfig());
    _listenToUserChanges();
  }

  void _listenToUserChanges() {
    _userSubscription = _authService.userStream.listen((user) {
      if (user != null && user.hasSipCredentials && mounted) {
        _currentUser = user;
        // Only auto-rebuild on initial load, not on subsequent updates
        if (!_hasAutoLoaded) {
          _rebuildSipConfig();
        }
      }
    });
  }

  /// Rebuild SIP configuration from current user and VoIP config
  void _rebuildSipConfig() {
    setState(() {
      if (_currentUser != null && _currentVoipConfig != null) {
        // Both available - update singleton from both sources
        _sipConfig.updateFromUserAndVoipConfig(user: _currentUser!, voipConfig: _currentVoipConfig!);
        _hasAutoLoaded = true; // Mark as loaded to prevent overwriting manual edits
      } else if (_currentUser != null) {
        // Only user available - update credentials
        _sipConfig.updateFromUser(_currentUser!);
      } else if (_currentVoipConfig != null) {
        // Only server config available - update server settings
        _sipConfig.updateFromVoipConfig(_currentVoipConfig!);
      }
      _updateControllersFromModel();
    });
  }

  /// Manually reload configuration from server (button action)
  Future<void> _reloadFromServer() async {
    _hasAutoLoaded = false; // Allow reload
    await _loadServerVoipConfig();
  }

  /// Update text controllers from the model
  void _updateControllersFromModel() {
    _displayNameController.text = _sipConfig.displayName;
    _usernameController.text = _sipConfig.username;
    _authUserController.text = _sipConfig.authUser;
    _passwordController.text = _sipConfig.password;
    _serverController.text = _sipConfig.server;
    _sipDomainController.text = _sipConfig.sipDomain;
    _portController.text = _sipConfig.port;
  }

  /// Update model from text controllers
  void _updateModelFromControllers() {
    _sipConfig.displayName = _displayNameController.text;
    _sipConfig.username = _usernameController.text;
    _sipConfig.authUser = _authUserController.text;
    _sipConfig.password = _passwordController.text;
    _sipConfig.server = _serverController.text;
    _sipConfig.sipDomain = _sipDomainController.text;
    _sipConfig.port = _portController.text;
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

  Future<void> _loadServerVoipConfig() async {
    // Only prefill from server if a server is selected
    final selectedServer = SelectedServer.server;
    if (selectedServer == null) return;

    try {
      final baseUrl = '${selectedServer.protocol}://${selectedServer.ipAddress}:${selectedServer.port}';
      final dioClient = DioClient(baseUrl: baseUrl);
      final authService = AuthService();
      final voipConfigService = VoipConfigService(dioClient: dioClient, authService: authService);

      // Fetch config from server
      final config = await voipConfigService.fetchConfig(baseUrl);

      if (config != null && mounted) {
        _currentVoipConfig = config;
        // Only auto-rebuild on initial load, not on subsequent updates
        if (!_hasAutoLoaded) {
          _rebuildSipConfig();
        }
      }
    } catch (e) {
      print('Error loading VoIP config from server: $e');
    }
  }

  Future<void> _register() async {
    // Update model from current controller values
    _updateModelFromControllers();

    // Validate configuration
    if (!_sipConfig.isValid) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please fill in all required fields (username, password, server, port)')),
      );
      return;
    }

    // Register using the model
    await _sipBackend.register(_sipConfig.toRegisterConfig());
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
    _userSubscription?.cancel();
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
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text('SIP Server Configuration', style: textTheme.headlineSmall),
                    if (SelectedServer.server != null)
                      FilledButton.tonalIcon(
                        onPressed: () async {
                          await _loadServerVoipConfig();
                        },
                        icon: const Icon(Icons.refresh, size: 18),
                        label: const Text('Reload from Server'),
                      ),
                  ],
                ),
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
                          value: _sipConfig.isWss,
                          onChanged: (value) {
                            setState(() {
                              _sipConfig.isWss = value;
                            });
                          },
                          title: const Text('Use Secure WebSocket (WSS)'),
                          subtitle: Text(
                            _sipConfig.isWss ? 'Using wss:// protocol (secure)' : 'Using ws:// protocol (unsecure)',
                            style: const TextStyle(fontSize: 12),
                          ),
                          secondary: Icon(
                            _sipConfig.isWss ? Icons.lock : Icons.lock_open,
                            color: _sipConfig.isWss ? Colors.green : Colors.orange,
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
