import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:sip_ua/sip_ua.dart';

import '../../core/utils/sip_client_data_codec.dart';
import 'sip_shared_helper_service.dart';

class SipRegisterConfig {
  const SipRegisterConfig({
    required this.displayName,
    required this.username,
    required this.authUser,
    required this.password,
    required this.server,
    required this.sipDomain,
    required this.port,
    required this.useSecureWebSocket,
    this.websocketUrl,
  });

  final String displayName;
  final String username;
  final String authUser;
  final String password;
  final String server;
  final String sipDomain;
  final String port;
  final bool useSecureWebSocket;
  final String? websocketUrl; // Full websocket URL from server config (optional)
}

class SipBackendService extends ChangeNotifier with WidgetsBindingObserver implements SipUaHelperListener {
  SipBackendService._();

  static final SipBackendService instance = SipBackendService._();

  static const int _incomingCallNotificationId = 7001;
  static const String _notificationActionAnswer = 'sip_answer';
  static const String _notificationActionReject = 'sip_reject';
  static const String _darwinIncomingCallCategory = 'incoming_call_actions';

  final SIPUAHelper _helper = SipSharedHelperService.instance.helper;
  final FlutterLocalNotificationsPlugin _notifications = FlutterLocalNotificationsPlugin();
  final StreamController<String> _incomingCallAlertController = StreamController<String>.broadcast();
  final StreamController<String> _microphoneErrorController = StreamController<String>.broadcast();

  RegistrationState _registrationState = RegistrationState(state: RegistrationStateEnum.NONE);
  String? _statusMessage;
  final Map<String, Call> _callsById = <String, Call>{};
  final List<String> _callStack = <String>[];
  final Map<String, String> _groupRoomByCallId = <String, String>{};
  String? _activeCallId;
  String? _incomingCallId;
  String? _pendingHoldCallId;
  String? _pendingOutgoingGroupRoomId;
  bool _isCalling = false;
  bool _isMuted = false;
  bool _isCallUiMinimized = false;
  bool _notificationsReady = false;
  bool _isAppForeground = true;
  String? _lastIncomingAlertCallId;
  final Set<String> _activeIncomingAlertCallIds = <String>{};
  final Set<String> _closedIncomingAlertCallIds = <String>{};
  final Set<String> _suppressedIncomingAlertCallIds = <String>{};
  bool _initialized = false;

  RegistrationState get registrationState => _registrationState;
  String? get statusMessage => _statusMessage;
  bool get isCalling => _isCalling;
  bool get isMuted => _isMuted;
  bool get isCallUiMinimized => _isCallUiMinimized;
  String? get activeClientData => resolveClientData(activeCall);
  String? get incomingClientData => resolveClientData(incomingCall);
  String? get currentClientData => activeClientData ?? incomingClientData;
  Map<String, dynamic>? get activeClientDataMap => resolveClientDataMap(activeCall);
  Map<String, dynamic>? get incomingClientDataMap => resolveClientDataMap(incomingCall);
  Map<String, dynamic>? get currentClientDataMap => activeClientDataMap ?? incomingClientDataMap;
  String? get activeCallId => _activeCallId;
  String? get incomingCallId => _incomingCallId;
  String? get activeGroupRoomId => _activeCallId == null ? null : _groupRoomByCallId[_activeCallId!];
  bool get isInGroupRoom => activeGroupRoomId != null;
  Call? get activeCall => _activeCallId == null ? null : _callsById[_activeCallId!];
  Call? get incomingCall => _incomingCallId == null ? null : _callsById[_incomingCallId!];
  int get trackedCallsCount => _callsById.length;
  int get callStackDepth => _callStack.length;
  Map<String, Call> get callsById => Map<String, Call>.unmodifiable(_callsById);
  List<String> get callStack => List<String>.unmodifiable(_callStack);
  SIPUAHelper get helper => _helper;
  Stream<String> get incomingCallAlerts => _incomingCallAlertController.stream;
  Stream<String> get microphoneErrors => _microphoneErrorController.stream;

  Future<void> initialize() async {
    if (_initialized) return;
    _initialized = true;
    WidgetsBinding.instance.addObserver(this);
    _helper.addSipUaHelperListener(this);
    _syncRegistrationFromHelper();
    await _initializeNotifications();
    notifyListeners();
  }

  /// Emit a microphone error message to be displayed to the user
  void emitMicrophoneError(String message) {
    debugPrint('🎤 SipBackendService: Emitting microphone error');
    _microphoneErrorController.add(message);
    debugPrint('🎤 SipBackendService: Error added to stream');
  }

  /// Check if a microphone is available before making or answering calls
  /// Returns true if microphone is available, false otherwise
  Future<bool> checkMicrophoneAvailability() async {
    try {
      debugPrint('🎤 Checking for microphone availability...');

      // Try to enumerate devices
      final devices = await navigator.mediaDevices.enumerateDevices();

      // Look for audio input devices
      final hasAudioInput = devices.any((device) => device.kind == 'audioinput');

      if (!hasAudioInput) {
        debugPrint('🎤 No audio input devices found');
        emitMicrophoneError('No microphone detected. Please connect a microphone and try again.');
        // Give the error dialog time to show
        await Future.delayed(const Duration(milliseconds: 100));
        return false;
      }

      debugPrint('🎤 Microphone available');
      return true;
    } on FormatException catch (e) {
      // UTF-8 decoding error - likely special characters in device name
      debugPrint('🎤 Microphone check failed due to device name encoding issue: $e');
      emitMicrophoneError(
        'Unable to access microphone. This may be caused by special characters in your audio device name. '
        'Try renaming your audio devices to use only standard characters, or select a different default microphone in your system settings.',
      );
      // Give the error dialog time to show
      await Future.delayed(const Duration(milliseconds: 100));
      return false;
    } catch (e) {
      debugPrint('🎤 Microphone check failed: $e');
      emitMicrophoneError('Unable to access microphone. Please check your system settings and try again.');
      // Give the error dialog time to show
      await Future.delayed(const Duration(milliseconds: 100));
      return false;
    }
  }

  @override
  void dispose() {
    _helper.removeSipUaHelperListener(this);
    WidgetsBinding.instance.removeObserver(this);
    _incomingCallAlertController.close();
    super.dispose();
  }

  String? _safeCallId(Call call) => call.id;

  bool _isEndedState(CallStateEnum state) {
    return state == CallStateEnum.ENDED || state == CallStateEnum.FAILED;
  }

  bool _canHoldCall(Call call) {
    return call.state == CallStateEnum.ACCEPTED ||
        call.state == CallStateEnum.CONFIRMED ||
        call.state == CallStateEnum.UNHOLD ||
        call.state == CallStateEnum.STREAM;
  }

  void _pushCallToStack(String? callId) {
    if (callId == null) return;
    _callStack.removeWhere((id) => id == callId);
    _callStack.add(callId);
  }

  void _removeCallFromStack(String callId) {
    _callStack.removeWhere((id) => id == callId);
  }

  Call? _selectFallbackCall() {
    while (_callStack.isNotEmpty) {
      final fallbackId = _callStack.removeLast();
      final fallbackCall = _callsById[fallbackId];
      if (fallbackCall == null) {
        continue;
      }
      if (_isEndedState(fallbackCall.state)) {
        continue;
      }
      return fallbackCall;
    }

    for (final call in _callsById.values) {
      if (call.state == CallStateEnum.ACCEPTED ||
          call.state == CallStateEnum.CONFIRMED ||
          call.state == CallStateEnum.UNHOLD ||
          call.state == CallStateEnum.HOLD ||
          call.state == CallStateEnum.PROGRESS ||
          call.state == CallStateEnum.CALL_INITIATION) {
        return call;
      }
    }
    return null;
  }

  void _syncCallingFlag() {
    _isCalling = _callsById.isNotEmpty || incomingCall != null;
  }

  void _syncRegistrationFromHelper() {
    final snapshot = _helper.registerState;
    final snapshotState = snapshot.state ?? RegistrationStateEnum.NONE;
    _registrationState = RegistrationState(state: snapshotState, cause: snapshot.cause);
    if (_registrationState.state == RegistrationStateEnum.REGISTERED) {
      _statusMessage = 'Registered successfully';
    }
  }

  String resolveCallerName(Call? call, {String fallback = 'Unknown Caller'}) {
    if (call == null) {
      return fallback;
    }

    final displayName = (call.remote_display_name ?? '').trim();
    if (displayName.isNotEmpty && displayName.toLowerCase() != 'unknown') {
      return displayName;
    }

    final remoteIdentity = (call.remote_identity ?? '').trim();
    if (remoteIdentity.isNotEmpty && remoteIdentity.toLowerCase() != 'anonymous') {
      return remoteIdentity;
    }

    final callId = (call.id ?? '').trim();
    if (callId.isNotEmpty) {
      return 'Call $callId';
    }

    return fallback;
  }

  String? resolveClientData(Call? call) {
    if (call == null) {
      return null;
    }

    final request = call.session.request;
    final headerCandidates = <String>['X-Client-Data-B64', 'X-CLIENT_DATA_B64', 'Client-Data-B64', 'CLIENT_DATA_B64'];

    for (final headerName in headerCandidates) {
      try {
        if (request != null && request.hasHeader(headerName)) {
          final headerValue = request.getHeader(headerName)?.toString().trim();
          if (headerValue != null && headerValue.isNotEmpty) {
            final decoded = SipClientDataCodec.decodeBase64Utf8(headerValue);
            if (decoded != null && decoded.isNotEmpty) {
              return decoded;
            }
          }
        }
      } catch (_) {
        // Ignore dynamic request parsing errors and continue fallback checks.
      }
    }

    return null;
  }

  Map<String, dynamic>? resolveClientDataMap(Call? call) {
    return SipClientDataCodec.decodeJsonMap(resolveClientData(call));
  }

  Future<void> joinGroupRoom({required String roomId, String? destination}) async {
    final normalizedRoomId = roomId.trim();
    final target = (destination ?? roomId).trim();

    if (normalizedRoomId.isEmpty || target.isEmpty) {
      _statusMessage = 'Error: Room ID is required';
      notifyListeners();
      return;
    }

    if (activeGroupRoomId == normalizedRoomId && activeCall != null) {
      _statusMessage = 'Already connected to room $normalizedRoomId';
      _isCallUiMinimized = true;
      notifyListeners();
      return;
    }

    final currentRoomId = activeGroupRoomId;
    final switchingRooms = currentRoomId != null && currentRoomId != normalizedRoomId && activeCall != null;
    if (switchingRooms) {
      await hangUp();
    }

    _pendingOutgoingGroupRoomId = normalizedRoomId;
    _isCallUiMinimized = true;
    await makeCall(target, groupRoomId: normalizedRoomId);
  }

  void clearGroupRoomContext() {
    _pendingOutgoingGroupRoomId = null;
    if (_activeCallId == null) {
      _groupRoomByCallId.clear();
    }
    notifyListeners();
  }

  void _bindPendingGroupRoomToCall(String callId, {required bool isIncoming}) {
    if (isIncoming) {
      return;
    }

    final pendingGroupRoomId = _pendingOutgoingGroupRoomId;
    if (pendingGroupRoomId == null || pendingGroupRoomId.isEmpty) {
      return;
    }

    _groupRoomByCallId[callId] = pendingGroupRoomId;
    _pendingOutgoingGroupRoomId = null;
  }

  String _incomingCallBody(Call call) {
    final callerName = resolveCallerName(call, fallback: 'Unknown caller');
    return 'Incoming call from $callerName';
  }

  Future<void> _initializeNotifications() async {
    final darwinSettings = DarwinInitializationSettings(
      requestAlertPermission: true,
      requestBadgePermission: false,
      requestSoundPermission: true,
      notificationCategories: <DarwinNotificationCategory>[
        DarwinNotificationCategory(
          _darwinIncomingCallCategory,
          actions: <DarwinNotificationAction>[
            DarwinNotificationAction.plain(
              _notificationActionAnswer,
              'Answer',
              options: <DarwinNotificationActionOption>{DarwinNotificationActionOption.foreground},
            ),
            DarwinNotificationAction.plain(
              _notificationActionReject,
              'Reject',
              options: <DarwinNotificationActionOption>{
                DarwinNotificationActionOption.destructive,
                DarwinNotificationActionOption.foreground,
              },
            ),
          ],
        ),
      ],
    );

    const linuxSettings = LinuxInitializationSettings(defaultActionName: 'Open LAN Nexus');

    const windowsSettings = WindowsInitializationSettings(
      appName: 'LAN Nexus',
      appUserModelId: 'online.lan_nexus.desktop',
      guid: 'cd76db95-209e-4f8c-9f98-bfd44fe7a679',
    );

    final initializationSettings = InitializationSettings(
      macOS: darwinSettings,
      iOS: darwinSettings,
      linux: linuxSettings,
      windows: windowsSettings,
    );

    await _notifications.initialize(initializationSettings, onDidReceiveNotificationResponse: _onNotificationResponse);
    _notificationsReady = true;
  }

  Future<void> _onNotificationResponse(NotificationResponse response) async {
    final actionCandidates = <String?>[
      response.actionId,
      response.data['actionId']?.toString(),
      response.data['action']?.toString(),
      response.data['arguments']?.toString(),
    ].whereType<String>();

    String? normalizedAction;
    for (final candidate in actionCandidates) {
      final value = candidate.trim().toLowerCase();
      if (value.startsWith(_notificationActionAnswer) || value.startsWith(_notificationActionReject)) {
        normalizedAction = value;
        break;
      }
    }

    String? extractCallIdFromAction() {
      for (final rawValue in actionCandidates) {
        final value = rawValue.trim();
        final lower = value.toLowerCase();
        if (lower.startsWith('$_notificationActionAnswer:') || lower.startsWith('$_notificationActionReject:')) {
          final separatorIndex = value.indexOf(':');
          if (separatorIndex > -1 && separatorIndex < value.length - 1) {
            final actionCallId = value.substring(separatorIndex + 1).trim();
            if (actionCallId.isNotEmpty) {
              return actionCallId;
            }
          }
        }
      }
      return null;
    }

    bool isKnownCallId(String callId) {
      return _callsById.containsKey(callId) || _helper.findCall(callId) != null;
    }

    final payloadCallId = response.data['callId']?.toString() ?? response.payload;
    final actionCallId = extractCallIdFromAction();
    final resolvedCallIdCandidates = [actionCallId, payloadCallId].whereType<String>().map((value) => value.trim());
    String? resolvedCallId;
    for (final candidate in resolvedCallIdCandidates) {
      if (candidate.isEmpty) {
        continue;
      }
      if (isKnownCallId(candidate)) {
        resolvedCallId = candidate;
        break;
      }
    }

    final shouldAnswer = normalizedAction?.startsWith(_notificationActionAnswer) ?? false;
    final shouldReject = normalizedAction?.startsWith(_notificationActionReject) ?? false;

    if (shouldAnswer) {
      if (resolvedCallId != null) {
        await answerCallById(resolvedCallId);
        return;
      }
      await answerIncomingCall();
      return;
    }

    if (shouldReject) {
      if (resolvedCallId != null) {
        await rejectCallById(resolvedCallId);
        return;
      }
      await rejectIncomingCall();
      return;
    }

    debugPrint(
      'Ignoring notification callback without explicit SIP action. '
      'actionId=${response.actionId}, payload=${response.payload}, data=${response.data}',
    );
  }

  Future<void> _showIncomingNotification(String callId) async {
    if (!_notificationsReady) return;
    if (!_activeIncomingAlertCallIds.contains(callId)) return;
    if (_incomingCallId != callId) return;

    final call = _callsById[callId] ?? _helper.findCall(callId);
    if (call == null) return;
    if (_isEndedState(call.state)) return;

    final details = NotificationDetails(
      windows: WindowsNotificationDetails(
        scenario: WindowsNotificationScenario.incomingCall,
        actions: <WindowsAction>[
          WindowsAction(content: 'Answer', arguments: '$_notificationActionAnswer:$callId'),
          WindowsAction(content: 'Reject', arguments: '$_notificationActionReject:$callId'),
        ],
      ),
      linux: LinuxNotificationDetails(
        defaultActionName: 'Open LAN Nexus',
        actions: <LinuxNotificationAction>[
          LinuxNotificationAction(key: _notificationActionAnswer, label: 'Answer'),
          LinuxNotificationAction(key: _notificationActionReject, label: 'Reject'),
        ],
      ),
      macOS: const DarwinNotificationDetails(
        categoryIdentifier: _darwinIncomingCallCategory,
        presentAlert: true,
        presentBanner: true,
        presentList: true,
        presentSound: true,
      ),
      iOS: const DarwinNotificationDetails(categoryIdentifier: _darwinIncomingCallCategory),
    );

    await _notifications.show(
      _incomingCallNotificationId,
      'Incoming Call',
      _incomingCallBody(call),
      details,
      payload: callId,
    );
  }

  Future<void> _clearIncomingNotification() async {
    if (!_notificationsReady) return;
    await _notifications.cancel(_incomingCallNotificationId);
    if (Platform.isWindows) {
      await _notifications.cancelAll();
    }
  }

  void _handleIncomingCallAlerts(Call call) {
    final callId = _safeCallId(call);
    if (callId != null && _closedIncomingAlertCallIds.contains(callId)) {
      return;
    }
    if (callId != null && _suppressedIncomingAlertCallIds.contains(callId)) {
      return;
    }
    if (callId != null && callId == _lastIncomingAlertCallId) {
      return;
    }

    _lastIncomingAlertCallId = callId;
    if (callId != null) {
      _activeIncomingAlertCallIds.add(callId);
      _incomingCallAlertController.add(callId);
      if (!_isAppForeground) {
        unawaited(_showIncomingNotification(callId));
      }
    }
  }

  Future<void> register(SipRegisterConfig config) async {
    final username = config.username.trim();
    final server = config.server.trim();
    final sipDomain = config.sipDomain.trim().isNotEmpty ? config.sipDomain.trim() : server;
    final authUser = config.authUser.trim().isNotEmpty ? config.authUser.trim() : username;

    if (username.isEmpty || server.isEmpty) {
      _statusMessage = 'Error: Username and Server are required';
      notifyListeners();
      return;
    }

    final uaSettings = UaSettings();
    uaSettings.transportType = TransportType.WS;

    // Use server-provided websocket URL if available, otherwise construct it
    if (config.websocketUrl != null && config.websocketUrl!.isNotEmpty) {
      uaSettings.webSocketUrl = config.websocketUrl!;
    } else {
      final protocol = config.useSecureWebSocket ? 'wss' : 'ws';
      uaSettings.webSocketUrl = '$protocol://$server:${config.port}/ws';
    }
    uaSettings.webSocketSettings.extraHeaders = {};
    uaSettings.webSocketSettings.allowBadCertificate = true;
    uaSettings.webSocketSettings.userAgent = 'LAN Nexus SIP Client';

    uaSettings.uri = 'sip:$username@$sipDomain';
    uaSettings.authorizationUser = authUser;
    uaSettings.password = config.password.isNotEmpty ? config.password : null;
    uaSettings.realm = sipDomain;
    uaSettings.registrarServer = 'sip:$sipDomain';
    uaSettings.displayName = config.displayName.isNotEmpty ? config.displayName : username;
    uaSettings.userAgent = 'LAN Nexus SIP Client';
    uaSettings.dtmfMode = DtmfMode.RFC2833;
    uaSettings.register = true;
    uaSettings.iceServers = [
      {'urls': 'stun:stun.l.google.com:19302'},
    ];

    try {
      await _helper.start(uaSettings);
      _statusMessage = 'Registering...';
    } catch (e, stackTrace) {
      _statusMessage = 'Registration error: $e';
      debugPrint('Registration error: $e\nStack trace: $stackTrace');
    }
    notifyListeners();
  }

  Future<void> unregister() async {
    try {
      _helper.stop();
      await _clearIncomingNotification();
      _groupRoomByCallId.clear();
      _pendingOutgoingGroupRoomId = null;
      _statusMessage = 'Unregistering...';
    } catch (e) {
      _statusMessage = 'Unregister error: $e';
    }
    notifyListeners();
  }

  Future<void> makeCall(String destination, {String? groupRoomId}) async {
    final target = destination.trim();
    if (target.isEmpty) {
      _statusMessage = 'Error: Please enter a destination';
      notifyListeners();
      return;
    }

    // Check for microphone availability before making the call
    final hasMicrophone = await checkMicrophoneAvailability();
    if (!hasMicrophone) {
      _statusMessage = 'No microphone detected';
      notifyListeners();
      return;
    }

    if (groupRoomId == null || groupRoomId.trim().isEmpty) {
      _pendingOutgoingGroupRoomId = null;
    } else {
      _pendingOutgoingGroupRoomId = groupRoomId.trim();
    }

    _isCalling = true;
    _statusMessage = 'Calling $target...';
    notifyListeners();

    try {
      await _helper.call(target);
    } on FormatException catch (e, stackTrace) {
      // Handle UTF-8 decoding errors from corrupted device data
      _statusMessage = 'Microphone error';
      _isCalling = false;
      _pendingOutgoingGroupRoomId = null;
      debugPrint('Microphone access error (device name encoding issue): $e\nStack trace: $stackTrace');
      emitMicrophoneError(
        'Unable to access microphone. This may be caused by special characters in your audio device name. '
        'Try renaming your audio devices to use only standard characters, or select a different default microphone in your system settings.',
      );
      notifyListeners();
    } catch (e, stackTrace) {
      _statusMessage = 'Call error: $e';
      _isCalling = false;
      _pendingOutgoingGroupRoomId = null;
      debugPrint('Call error: $e\nStack trace: $stackTrace');
      notifyListeners();
    }
  }

  Future<void> hangUp() async {
    final callToEnd = activeCall ?? incomingCall;
    if (callToEnd == null) return;
    callToEnd.hangup();
    await _clearIncomingNotification();
    if (callToEnd.id != null) {
      _groupRoomByCallId.remove(callToEnd.id);
    }
    _pendingOutgoingGroupRoomId = null;
    _statusMessage = 'Ending call...';
    _isMuted = false;
    _isCallUiMinimized = false;
    notifyListeners();
  }

  void minimizeCallUi() {
    if (_isCallUiMinimized) return;
    _isCallUiMinimized = true;
    notifyListeners();
  }

  void expandCallUi() {
    if (!_isCallUiMinimized) return;
    _isCallUiMinimized = false;
    notifyListeners();
  }

  Future<void> setMuted(bool muted) async {
    final call = activeCall;
    if (call == null) return;

    try {
      if (muted) {
        call.mute(true, false);
      } else {
        call.unmute(true, false);
      }
      _isMuted = muted;
      _statusMessage = muted ? 'Microphone muted' : 'Microphone unmuted';
    } catch (e) {
      _statusMessage = muted ? 'Mute error: $e' : 'Unmute error: $e';
    }
    notifyListeners();
  }

  Future<void> toggleMute() async {
    await setMuted(!_isMuted);
  }

  Future<void> answerIncomingCall() async {
    final callToAnswer = incomingCall;
    if (callToAnswer == null) {
      _statusMessage = 'No incoming call to answer';
      notifyListeners();
      return;
    }
    await answerCallById(callToAnswer.id ?? '');
  }

  Future<void> rejectIncomingCall() async {
    final callToReject = incomingCall;
    if (callToReject == null) {
      _statusMessage = 'No incoming call to reject';
      notifyListeners();
      return;
    }
    await rejectCallById(callToReject.id ?? '');
  }

  Future<void> answerCallById(String callId) async {
    if (callId.isEmpty) return;
    final call = _callsById[callId] ?? _helper.findCall(callId);
    if (call == null) return;

    // Check for microphone availability before answering the call
    final hasMicrophone = await checkMicrophoneAvailability();
    if (!hasMicrophone) {
      _statusMessage = 'No microphone detected';
      notifyListeners();
      return;
    }

    final previousActiveId = _activeCallId;
    _activeIncomingAlertCallIds.remove(callId);
    _suppressedIncomingAlertCallIds.add(callId);
    _lastIncomingAlertCallId = callId;

    try {
      call.answer(_helper.buildCallOptions());
      await _clearIncomingNotification();
      _pendingHoldCallId = previousActiveId;
      _syncCallingFlag();
      _isCallUiMinimized = false;
      _statusMessage = 'Call answered';
    } on FormatException catch (e, stackTrace) {
      // Handle UTF-8 decoding errors from corrupted device data
      _statusMessage = 'Microphone error';
      debugPrint('Microphone access error (device name encoding issue): $e\nStack trace: $stackTrace');
      emitMicrophoneError(
        'Unable to access microphone. This may be caused by special characters in your audio device name. '
        'Try renaming your audio devices to use only standard characters, or select a different default microphone in your system settings.',
      );
    } catch (e, stackTrace) {
      _statusMessage = 'Answer error: $e';
      debugPrint('Answer error: $e\nStack trace: $stackTrace');
    }
    notifyListeners();
  }

  Future<void> rejectCallById(String callId) async {
    if (callId.isEmpty) return;
    final call = _callsById[callId] ?? _helper.findCall(callId);
    if (call == null) return;

    _closedIncomingAlertCallIds.add(callId);
    _activeIncomingAlertCallIds.remove(callId);
    _suppressedIncomingAlertCallIds.add(callId);
    _lastIncomingAlertCallId = callId;

    try {
      call.hangup();
      await _clearIncomingNotification();
      _isCallUiMinimized = false;
      _statusMessage = 'Rejecting incoming call...';
    } catch (e, stackTrace) {
      _statusMessage = 'Reject error: $e';
      debugPrint('Reject error: $e\nStack trace: $stackTrace');
    }
    notifyListeners();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _isAppForeground = state == AppLifecycleState.resumed;
    if (_isAppForeground) {
      _syncRegistrationFromHelper();
      notifyListeners();
    }
  }

  @override
  void callStateChanged(Call call, CallState state) {
    bool shouldAlertIncoming = false;
    bool shouldClearIncomingAlerts = false;

    final callId = _safeCallId(call);
    final isIncomingCall = call.direction != Direction.outgoing;
    if (callId != null) {
      _callsById[callId] = call;
    }

    _statusMessage = 'Call state: ${state.state.toString()}';

    switch (state.state) {
      case CallStateEnum.CALL_INITIATION:
        if (callId != null) {
          _closedIncomingAlertCallIds.remove(callId);
          _bindPendingGroupRoomToCall(callId, isIncoming: isIncomingCall);
          if (isIncomingCall) {
            _incomingCallId = callId;
            _statusMessage = 'Incoming call';
            shouldAlertIncoming = true;
          } else if (_activeCallId == null) {
            _activeCallId = callId;
          } else if (callId != _activeCallId) {
            _incomingCallId = callId;
            _statusMessage = 'Incoming call waiting';
            shouldAlertIncoming = true;
          }
        }
        break;
      case CallStateEnum.PROGRESS:
      case CallStateEnum.CONNECTING:
        if (callId != null) {
          _bindPendingGroupRoomToCall(callId, isIncoming: isIncomingCall);
          if (isIncomingCall) {
            if (_closedIncomingAlertCallIds.contains(callId)) {
              break;
            }
            _incomingCallId = callId;
            _statusMessage = 'Incoming call';
            shouldAlertIncoming = true;
          } else if (_activeCallId == null) {
            _activeCallId = callId;
          }
        }
        break;
      case CallStateEnum.ACCEPTED:
      case CallStateEnum.CONFIRMED:
      case CallStateEnum.UNHOLD:
        if (callId != null) {
          final previousToHoldId = _pendingHoldCallId;
          if (previousToHoldId != null && previousToHoldId != callId) {
            final previousActive = _callsById[previousToHoldId];
            if (previousActive != null && _canHoldCall(previousActive)) {
              _pushCallToStack(previousToHoldId);
              previousActive.hold();
            }
          }
          _activeCallId = callId;
          if (_incomingCallId == callId) {
            _incomingCallId = null;
            _activeIncomingAlertCallIds.remove(callId);
            shouldClearIncomingAlerts = true;
          }
          if (_pendingHoldCallId == previousToHoldId) {
            _pendingHoldCallId = null;
          }
        }
        _statusMessage = 'Call connected';
        break;
      case CallStateEnum.HOLD:
        if (_activeCallId == callId) {
          final fallback = _selectFallbackCall();
          _activeCallId = fallback?.id;
        }
        break;
      case CallStateEnum.FAILED:
      case CallStateEnum.ENDED:
        _isMuted = false;
        _isCallUiMinimized = false;
        shouldClearIncomingAlerts = true;

        // Check if call failed due to microphone/media access issues
        if (state.state == CallStateEnum.FAILED) {
          final cause = state.cause?.toString().toLowerCase() ?? '';
          if (cause.contains('media access') || cause.contains('user denied')) {
            _statusMessage = 'Call failed: No microphone detected';
            _microphoneErrorController.add('No microphone detected or microphone access was denied');
          } else {
            _statusMessage = 'Call failed: ${state.cause ?? "Unknown error"}';
          }
        }

        if (callId != null) {
          _groupRoomByCallId.remove(callId);
          _closedIncomingAlertCallIds.add(callId);
          final wasAlertedCall = callId == _lastIncomingAlertCallId || _suppressedIncomingAlertCallIds.contains(callId);
          _activeIncomingAlertCallIds.remove(callId);
          _suppressedIncomingAlertCallIds.remove(callId);
          _callsById.remove(callId);
          _removeCallFromStack(callId);
          if (_pendingHoldCallId == callId) {
            _pendingHoldCallId = null;
          }
          if (_incomingCallId == callId) {
            _incomingCallId = null;
            shouldClearIncomingAlerts = true;
          }
          if (wasAlertedCall) {
            shouldClearIncomingAlerts = true;
          }
          if (_activeCallId == callId) {
            final fallback = _selectFallbackCall();
            _activeCallId = fallback?.id;
            if (fallback != null && fallback.state == CallStateEnum.HOLD) {
              fallback.unhold();
            }
          }
        }

        if (state.state == CallStateEnum.ENDED && _statusMessage?.contains('failed') != true) {
          _statusMessage = _activeCallId != null ? 'Switched to active call' : 'Call ended';
        }
        break;
      default:
        break;
    }

    _syncCallingFlag();

    if (shouldAlertIncoming) {
      _handleIncomingCallAlerts(call);
    }

    if (shouldClearIncomingAlerts) {
      unawaited(_clearIncomingNotification());
    }

    notifyListeners();
  }

  @override
  void onNewMessage(SIPMessageRequest msg) {
    _statusMessage = 'New message received';
    notifyListeners();
  }

  @override
  void onNewNotify(Notify notify) {
    _statusMessage = 'Notification received';
    notifyListeners();
  }

  @override
  void onNewReinvite(ReInvite event) {
    _statusMessage = 'RE-INVITE received';
    notifyListeners();
  }

  @override
  void registrationStateChanged(RegistrationState state) {
    _registrationState = state;
    switch (state.state) {
      case RegistrationStateEnum.REGISTERED:
        _statusMessage = 'Registered successfully';
        break;
      case RegistrationStateEnum.UNREGISTERED:
        _statusMessage = 'Unregistered';
        break;
      case RegistrationStateEnum.REGISTRATION_FAILED:
        _statusMessage = 'Registration failed: ${state.cause}';
        break;
      default:
        _statusMessage = 'Registration state: ${state.state}';
    }
    notifyListeners();
  }

  @override
  void transportStateChanged(TransportState state) {
    _statusMessage = 'Transport: ${state.state}';
    notifyListeners();
  }
}
