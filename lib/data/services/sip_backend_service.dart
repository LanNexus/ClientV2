import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:sip_ua/sip_ua.dart';
// ignore: implementation_imports
import 'package:sip_ua/src/event_manager/call_events.dart';

import '../../core/utils/sip_client_data_codec.dart';
import '../../core/utils/windows_audio_preview_service.dart';
import '../../domain/entities/phonebook_contact.dart';
import 'app_settings_service.dart';
import 'phonebook_lookup_service.dart';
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

  final AppSettingsService _settingsService = AppSettingsService();
  final PhonebookLookupService _phonebookLookupService = PhonebookLookupService();
  final WindowsAudioPreviewService _windowsAudioPreviewService = WindowsAudioPreviewService();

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

  // Remote metadata captured from SIP responses (important for outgoing calls,
  // where `session.request` is our local INVITE and may include *our* metadata).
  final Set<String> _remoteAvatarListenersBoundCallIds = <String>{};
  final Map<String, String> _remoteAvatarUrlByCallId = <String, String>{};

  // Phonebook lookups (used for outgoing calls where SIP metadata is missing).
  final Set<String> _phonebookLookupStartedCallIds = <String>{};
  final Map<String, PhonebookContact?> _phonebookContactByCallId = <String, PhonebookContact?>{};
  final Map<String, String> _outgoingPhoneNumberByCallId = <String, String>{};
  String? _pendingOutgoingDestination;
  String? _pendingOutgoingPhoneNumber;
  PhonebookContact? _pendingOutgoingPhonebookContact;
  bool _pendingOutgoingPhonebookLookupStarted = false;
  String? _pendingOutgoingCallId;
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
  bool get isJoiningGroupRoom => (_pendingOutgoingGroupRoomId ?? '').trim().isNotEmpty;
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
    _microphoneErrorController.close();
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

    // For outgoing calls, prefer phonebook name (if resolved), otherwise show a clean phone number.
    if (call.direction == Direction.outgoing) {
      final contact = resolvePhonebookContact(call);
      final contactName = contact?.name.trim();
      if (contactName != null && contactName.isNotEmpty) {
        return contactName;
      }

      final callId = (call.id ?? '').trim();
      final cachedNumber = callId.isEmpty ? null : _outgoingPhoneNumberByCallId[callId];
      final extracted =
          cachedNumber ??
          _extractPhoneNumberCandidate(call.remote_identity ?? '') ??
          (call.remote_identity ?? '').trim();
      if (extracted.isNotEmpty) {
        return extracted;
      }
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

  PhonebookContact? resolvePhonebookContact(Call? call) {
    if (call == null) return null;
    final callId = (call.id ?? '').trim();
    if (callId.isEmpty) return null;
    return _phonebookContactByCallId[callId];
  }

  String? _extractPhoneNumberCandidate(String raw) {
    var value = raw.trim();
    if (value.isEmpty) return null;

    // Remote identities sometimes look like: "Display Name <sip:1234@host>;tag=..."
    final angle = RegExp(r'<\s*(sip:[^>]+)\s*>').firstMatch(value);
    if (angle != null) {
      value = angle.group(1) ?? value;
    }

    if (value.startsWith('sip:')) {
      value = value.substring(4);
    }

    // Strip params and domain.
    value = value.split(';').first;
    value = value.split('?').first;
    if (value.contains('@')) {
      value = value.split('@').first;
    }

    // If we still have a scheme prefix (e.g. "tel:"), remove it.
    if (value.contains(':')) {
      value = value.split(':').last;
    }

    final cleaned = value.replaceAll(RegExp(r'[^0-9+]'), '');
    if (cleaned.isEmpty) return null;

    final hasPlus = cleaned.startsWith('+');
    final digits = cleaned.replaceAll('+', '');
    final normalized = hasPlus ? '+$digits' : digits;
    return normalized.isEmpty ? null : normalized;
  }

  void _ensurePhonebookLookupForCall(Call call) {
    if (call.direction != Direction.outgoing) return;

    final callId = (call.id ?? '').trim();
    if (callId.isEmpty) return;
    if (_phonebookLookupStartedCallIds.contains(callId)) return;

    // Group/bridge calls should never hit the phonebook endpoint.
    // - During call setup we may not have bound the callId to a room yet, so
    //   also check the pending join context.
    if ((_pendingOutgoingGroupRoomId ?? '').trim().isNotEmpty) return;
    if ((_groupRoomByCallId[callId] ?? '').trim().isNotEmpty) return;

    final raw = _outgoingPhoneNumberByCallId[callId] ?? _pendingOutgoingDestination ?? call.remote_identity ?? '';
    final phoneNumber = _extractPhoneNumberCandidate(raw);
    if (phoneNumber == null || phoneNumber.trim().isEmpty) {
      return;
    }

    _outgoingPhoneNumberByCallId[callId] = phoneNumber;
    _phonebookLookupStartedCallIds.add(callId);

    unawaited(() async {
      final contact = await _phonebookLookupService.lookupByPhoneNumber(phoneNumber);

      // If call already ended/cleaned up, don't keep stale state.
      if (!_callsById.containsKey(callId)) {
        return;
      }

      _phonebookContactByCallId[callId] = contact;
      notifyListeners();
    }());
  }

  /// Attempts to resolve the *remote* party avatar URL for a call.
  ///
  /// Important nuance:
  /// - For **incoming** calls, `call.session.request` is the remote INVITE, so
  ///   reading headers from it is correct.
  /// - For **outgoing** calls, `call.session.request` is *our* local INVITE,
  ///   which may include our own metadata (and therefore produces the wrong
  ///   avatar if we parse it). For outgoing calls we prefer metadata captured
  ///   from remote SIP responses (180/200) via event listeners.
  String? resolveRemoteAvatarUrl(Call? call) {
    if (call == null) {
      return null;
    }

    // Outgoing calls: only use phonebook avatar (if any). We intentionally
    // ignore SIP-provided Call-Info/client-data avatars because they are often
    // missing or may represent our own metadata.
    if (call.direction == Direction.outgoing) {
      final contact = resolvePhonebookContact(call);
      final url = contact?.avatarUrl;
      if (url == null || url.trim().isEmpty) {
        return null;
      }
      final parsed = Uri.tryParse(url);
      if (parsed == null) {
        return null;
      }
      if (parsed.scheme == 'http' || parsed.scheme == 'https') {
        return url;
      }
      return null;
    }

    final callId = (call.id ?? '').trim();
    if (callId.isNotEmpty) {
      final cached = _remoteAvatarUrlByCallId[callId];
      if (cached != null && cached.trim().isNotEmpty) {
        return cached;
      }
    }

    final request = call.session.request;
    final callInfoAvatar = _resolveAvatarUrlFromCallInfoMessage(request);
    if (callInfoAvatar != null) {
      return callInfoAvatar;
    }

    final clientData = resolveClientDataMap(call);
    return _extractAvatarUrlFromClientData(clientData);
  }

  void _bindRemoteAvatarCaptureForCall(Call call) {
    final callId = (call.id ?? '').trim();
    if (callId.isEmpty) {
      return;
    }
    if (_remoteAvatarListenersBoundCallIds.contains(callId)) {
      return;
    }
    _remoteAvatarListenersBoundCallIds.add(callId);

    void updateFromMessage(dynamic message) {
      final avatarFromCallInfo = _resolveAvatarUrlFromCallInfoMessage(message);
      final avatarFromClientData = _extractAvatarUrlFromClientData(_resolveClientDataMapFromSipMessage(message));
      final resolved = avatarFromCallInfo ?? avatarFromClientData;
      if (resolved == null || resolved.trim().isEmpty) {
        return;
      }

      final previous = _remoteAvatarUrlByCallId[callId];
      if (previous == resolved) {
        return;
      }
      _remoteAvatarUrlByCallId[callId] = resolved;
      notifyListeners();
    }

    // For outgoing calls, EventCallProgress/EventCallAccepted include remote
    // SIP responses (180/183/200) which may carry Call-Info: ...;purpose=icon.
    call.session.on(EventCallProgress(), (EventCallProgress event) {
      updateFromMessage(event.response);
    });
    call.session.on(EventCallAccepted(), (EventCallAccepted event) {
      updateFromMessage(event.response);
    });
    call.session.on(EventCallFailed(), (EventCallFailed event) {
      updateFromMessage(event.response);
    });
  }

  String? _resolveAvatarUrlFromCallInfoMessage(dynamic message) {
    if (message == null) {
      return null;
    }

    final raw = _getHeaderValueCaseInsensitive(message, 'Call-Info');
    final values = _headerValueToStrings(raw);
    if (values.isEmpty) {
      return null;
    }

    // Call-Info can contain multiple comma-separated entries.
    final entries = <_CallInfoEntry>[];
    for (final headerValue in values) {
      entries.addAll(_parseCallInfoHeader(headerValue));
    }
    if (entries.isEmpty) {
      return null;
    }

    // Prefer purpose=icon.
    for (final entry in entries) {
      if (entry.isIcon && entry.url != null) {
        return entry.url;
      }
    }

    // Otherwise, return the first http(s) URL.
    for (final entry in entries) {
      if (entry.url != null) {
        return entry.url;
      }
    }

    return null;
  }

  dynamic _getHeaderValueCaseInsensitive(dynamic message, String headerName) {
    if (message == null) {
      return null;
    }

    final lower = headerName.trim().toLowerCase();

    // Best-effort: sip_ua helpers first (may be case-sensitive depending on impl).
    try {
      if (message.hasHeader(headerName)) {
        return message.getHeader(headerName);
      }
    } catch (_) {
      // ignore
    }
    try {
      if (message.hasHeader(lower)) {
        return message.getHeader(lower);
      }
    } catch (_) {
      // ignore
    }

    // Fallback: scan the raw headers map.
    try {
      final dynamic headersDynamic = (message as dynamic).headers;
      if (headersDynamic is Map) {
        final headers = headersDynamic.map((k, v) => MapEntry(k.toString(), v));
        for (final entry in headers.entries) {
          if (entry.key.trim().toLowerCase() == lower) {
            return entry.value;
          }
        }
      }
    } catch (_) {
      // ignore
    }

    return null;
  }

  List<String> _headerValueToStrings(dynamic raw) {
    final values = <String>[];
    if (raw is List) {
      for (final v in raw) {
        final s = v?.toString();
        if (s != null && s.trim().isNotEmpty) values.add(s.trim());
      }
    } else if (raw != null) {
      final s = raw.toString().trim();
      if (s.isNotEmpty) values.add(s);
    }
    return values;
  }

  List<_CallInfoEntry> _parseCallInfoHeader(String headerValue) {
    final parts = <String>[];
    final buffer = StringBuffer();
    var inAngle = false;
    for (var i = 0; i < headerValue.length; i++) {
      final ch = headerValue[i];
      if (ch == '<') inAngle = true;
      if (ch == '>') inAngle = false;

      if (ch == ',' && !inAngle) {
        final token = buffer.toString().trim();
        if (token.isNotEmpty) parts.add(token);
        buffer.clear();
        continue;
      }
      buffer.write(ch);
    }
    final tail = buffer.toString().trim();
    if (tail.isNotEmpty) parts.add(tail);

    final results = <_CallInfoEntry>[];
    for (final part in parts) {
      final parsed = _parseSingleCallInfoEntry(part);
      if (parsed != null) results.add(parsed);
    }
    return results;
  }

  _CallInfoEntry? _parseSingleCallInfoEntry(String value) {
    final trimmed = value.trim();
    if (trimmed.isEmpty) return null;

    String? uriString;
    String paramsSection = '';

    final lt = trimmed.indexOf('<');
    final gt = trimmed.indexOf('>');
    if (lt >= 0 && gt > lt) {
      uriString = trimmed.substring(lt + 1, gt).trim();
      paramsSection = trimmed.substring(gt + 1);
    } else {
      // No angle brackets; treat up to first ';' as URI.
      final semi = trimmed.indexOf(';');
      if (semi >= 0) {
        uriString = trimmed.substring(0, semi).trim();
        paramsSection = trimmed.substring(semi);
      } else {
        uriString = trimmed;
      }
    }

    final uri = Uri.tryParse(uriString);
    final isHttp = uri != null && (uri.scheme == 'http' || uri.scheme == 'https');
    final url = isHttp ? uri.toString() : null;

    final params = <String, String>{};
    for (final rawParam in paramsSection.split(';')) {
      final p = rawParam.trim();
      if (p.isEmpty) continue;
      final eq = p.indexOf('=');
      if (eq <= 0) continue;
      final key = p.substring(0, eq).trim().toLowerCase();
      var val = p.substring(eq + 1).trim();
      if ((val.startsWith('"') && val.endsWith('"')) || (val.startsWith("'") && val.endsWith("'"))) {
        val = val.substring(1, val.length - 1);
      }
      params[key] = val;
    }

    final purpose = params['purpose']?.trim().toLowerCase();
    final isIcon = purpose == 'icon';
    return _CallInfoEntry(url: url, isIcon: isIcon);
  }

  String? _extractAvatarUrlFromClientData(Map<String, dynamic>? clientData) {
    return _extractAvatarUrlFromDynamic(clientData, depth: 0);
  }

  String? _extractAvatarUrlFromDynamic(dynamic value, {required int depth}) {
    if (value == null) {
      return null;
    }
    if (depth > 6) {
      return null;
    }

    if (value is Map) {
      final map = value.map((k, v) => MapEntry(k.toString(), v));

      // Direct avatar URL in this map?
      final direct = _extractAvatarUrlFromMap(map);
      if (direct != null) {
        return direct;
      }

      // Bridge-style payloads often contain a base64 JSON blob under extraB64.
      const b64Keys = <String>[
        'extraB64',
        'extra_b64',
        'extraB64Url',
        'extra_b64_url',
        'clientDataB64',
        'client_data_b64',
      ];
      for (final key in b64Keys) {
        final encoded = _asNonEmptyString(map[key]);
        if (encoded == null) continue;
        final decoded = SipClientDataCodec.decodeBase64JsonMap(encoded);
        final decodedAvatar = _extractAvatarUrlFromDynamic(decoded, depth: depth + 1);
        if (decodedAvatar != null) {
          return decodedAvatar;
        }
      }

      // Recurse through nested maps/lists.
      for (final entry in map.entries) {
        final nested = entry.value;
        if (nested is Map || nested is List) {
          final nestedAvatar = _extractAvatarUrlFromDynamic(nested, depth: depth + 1);
          if (nestedAvatar != null) {
            return nestedAvatar;
          }
        }

        // Some producers incorrectly put a base64 blob under `extra`.
        if (entry.key == 'extra') {
          final encoded = _asNonEmptyString(nested);
          if (encoded != null) {
            final decoded = SipClientDataCodec.decodeBase64JsonMap(encoded);
            final decodedAvatar = _extractAvatarUrlFromDynamic(decoded, depth: depth + 1);
            if (decodedAvatar != null) {
              return decodedAvatar;
            }
          }
        }
      }

      return null;
    }

    if (value is List) {
      for (final item in value) {
        final found = _extractAvatarUrlFromDynamic(item, depth: depth + 1);
        if (found != null) {
          return found;
        }
      }
      return null;
    }

    return null;
  }

  String? _extractAvatarUrlFromMap(Map<String, dynamic> map) {
    final candidates = <String>[
      // Sip bridge participant fields.
      'jpgImageURL',
      'jpgImageUrl',
      'svgImageURL',
      'svgImageUrl',
      // Common generic keys.
      'avatar',
      'avatarUrl',
      'avatarURL',
      'avatar_url',
      'avatarUri',
      'avatarURI',
      'image',
      'imageUrl',
      'imageURL',
      'image_url',
    ];

    for (final key in candidates) {
      final url = _asNonEmptyString(map[key]);
      if (url == null) {
        continue;
      }
      final parsed = Uri.tryParse(url);
      if (parsed == null) {
        continue;
      }
      if (parsed.scheme == 'http' || parsed.scheme == 'https') {
        return url;
      }
    }

    return null;
  }

  String? _asNonEmptyString(dynamic value) {
    if (value == null) {
      return null;
    }
    if (value is String) {
      final trimmed = value.trim();
      return trimmed.isEmpty ? null : trimmed;
    }
    if (value is List && value.isNotEmpty) {
      return _asNonEmptyString(value.first);
    }
    return null;
  }

  String? resolveClientData(Call? call) {
    if (call == null) {
      return null;
    }

    final request = call.session.request;
    return _resolveClientDataFromSipMessage(request);
  }

  String? _resolveClientDataFromSipMessage(dynamic message) {
    if (message == null) {
      return null;
    }

    String? decodeCandidate(dynamic rawValue) {
      String? joinHeaderValue(dynamic value) {
        if (value == null) return null;
        if (value is List) {
          final joined = value.map((e) => e?.toString() ?? '').join('');
          final trimmed = joined.trim();
          return trimmed.isEmpty ? null : trimmed;
        }
        final trimmed = value.toString().trim();
        return trimmed.isEmpty ? null : trimmed;
      }

      final value = joinHeaderValue(rawValue);
      if (value == null || value.isEmpty) {
        return null;
      }

      // Sometimes the metadata is sent as raw JSON.
      if (value.startsWith('{') || value.startsWith('[')) {
        return value;
      }

      // Most commonly it is base64 JSON.
      final decoded = SipClientDataCodec.decodeBase64Utf8(value);
      if (decoded != null && decoded.isNotEmpty) {
        return decoded;
      }

      return null;
    }

    // Preferred: use sip_ua helpers (may be case-sensitive depending on impl).
    final headerCandidates = <String>[
      // Historical keys.
      'X-Client-Data-B64',
      'X-CLIENT_DATA_B64',
      'Client-Data-B64',
      'CLIENT_DATA_B64',
      // Common variants seen in the wild.
      'X-Client-Data',
      'X-CLIENT-DATA',
      'X-Client-Data-Json',
      'X-Client-Data-JSON',
      'X-ClientData-B64',
      'X-ClientData',
    ];

    for (final headerName in headerCandidates) {
      try {
        if (message.hasHeader(headerName)) {
          final resolved = decodeCandidate(message.getHeader(headerName));
          if (resolved != null) {
            return resolved;
          }
        }
      } catch (_) {
        // Ignore dynamic request parsing errors and continue fallback checks.
      }
    }

    // Fallback: scan the raw headers map (handles case differences).
    try {
      final dynamic headersDynamic = (message as dynamic).headers;
      if (headersDynamic is Map) {
        final headers = headersDynamic.map((k, v) => MapEntry(k.toString(), v));

        String normalizeKey(String key) => key.trim().toLowerCase().replaceAll('_', '-');

        final normalizedCandidates = headerCandidates.map(normalizeKey).toSet();

        for (final entry in headers.entries) {
          final normalizedKey = normalizeKey(entry.key);

          // Direct match against known keys.
          if (normalizedCandidates.contains(normalizedKey)) {
            final resolved = decodeCandidate(entry.value);
            if (resolved != null) {
              return resolved;
            }
          }

          // Heuristic match (covers e.g. x-client-data-b64url).
          if (normalizedKey.contains('client') && normalizedKey.contains('data')) {
            final resolved = decodeCandidate(entry.value);
            if (resolved != null) {
              return resolved;
            }
          }
        }
      }
    } catch (_) {
      // Ignore introspection errors.
    }

    return null;
  }

  Map<String, dynamic>? _resolveClientDataMapFromSipMessage(dynamic message) {
    return SipClientDataCodec.decodeJsonMap(_resolveClientDataFromSipMessage(message));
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

    await _notifications.initialize(
      settings: initializationSettings,
      onDidReceiveNotificationResponse: _onNotificationResponse,
    );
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
      id: _incomingCallNotificationId,
      title: 'Incoming Call',
      body: _incomingCallBody(call),
      notificationDetails: details,
      payload: callId,
    );
  }

  Future<void> _clearIncomingNotification() async {
    if (!_notificationsReady) return;
    await _notifications.cancel(id: _incomingCallNotificationId);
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

    _pendingOutgoingDestination = target;

    // Phonebook lookup is only useful for direct person-to-person dialing.
    // For group/bridge calls, skip it entirely.
    if ((_pendingOutgoingGroupRoomId ?? '').trim().isNotEmpty) {
      _pendingOutgoingPhoneNumber = null;
      _pendingOutgoingPhonebookContact = null;
      _pendingOutgoingPhonebookLookupStarted = false;
      _pendingOutgoingCallId = null;
    } else {
      // Start phonebook lookup immediately from the dialed number (do not rely on call.id).
      final phoneNumber = _extractPhoneNumberCandidate(target);
      if (phoneNumber != null && phoneNumber.trim().isNotEmpty) {
        _pendingOutgoingPhoneNumber = phoneNumber;
        if (!_pendingOutgoingPhonebookLookupStarted) {
          _pendingOutgoingPhonebookLookupStarted = true;
          unawaited(() async {
            final contact = await _phonebookLookupService.lookupByPhoneNumber(phoneNumber);

            // Keep it pending until we can attach to a callId.
            if (contact != null) {
              _pendingOutgoingPhonebookContact = contact;

              final callId = _pendingOutgoingCallId;
              if (callId != null && callId.trim().isNotEmpty && _callsById.containsKey(callId)) {
                _phonebookContactByCallId[callId] = contact;
                _outgoingPhoneNumberByCallId[callId] = phoneNumber;
                _pendingOutgoingPhonebookContact = null;
                _pendingOutgoingPhoneNumber = null;
                _pendingOutgoingCallId = null;
                _pendingOutgoingPhonebookLookupStarted = false;
              }

              notifyListeners();
            }
          }());
        }
      }
    }

    _isCalling = true;
    _statusMessage = 'Calling $target...';
    notifyListeners();

    try {
      await _applySelectedOutputDevice();
      final selectedInputDeviceId = await _resolveSelectedInputDeviceId();
      final ok = await _helper.call(
        target,
        voiceOnly: true,
        customOptions: _customMediaConstraintsOptions(selectedInputDeviceId),
      );

      if (!ok) {
        _statusMessage = 'Call error: Not connected';
        _isCalling = false;
        _pendingOutgoingGroupRoomId = null;
        notifyListeners();
        return;
      }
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
      // If the selected device constraint fails (common on some drivers), retry with default audio.
      debugPrint('Call error with selected microphone constraints: $e\nStack trace: $stackTrace');

      try {
        final ok = await _helper.call(target, voiceOnly: true, customOptions: _customMediaConstraintsOptions(null));
        if (ok) {
          _statusMessage = 'Calling $target...';
          notifyListeners();
          return;
        }
      } catch (retryError, retryStack) {
        debugPrint('Call retry error (default mic): $retryError\nStack trace: $retryStack');
      }

      _statusMessage = 'Call error: $e';
      _isCalling = false;
      _pendingOutgoingGroupRoomId = null;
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
      await _applySelectedOutputDevice();
      final selectedInputDeviceId = await _resolveSelectedInputDeviceId();
      final options = _helper.buildCallOptions(true);
      _applySelectedMicrophoneToOptions(options, selectedInputDeviceId);

      call.answer(options);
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
      debugPrint('Answer error with selected microphone constraints: $e\nStack trace: $stackTrace');

      try {
        // Retry with default audio constraints.
        final options = _helper.buildCallOptions(true);
        _applySelectedMicrophoneToOptions(options, null);
        call.answer(options);
        await _clearIncomingNotification();
        _pendingHoldCallId = previousActiveId;
        _syncCallingFlag();
        _isCallUiMinimized = false;
        _statusMessage = 'Call answered';
      } catch (retryError, retryStack) {
        _statusMessage = 'Answer error: $e';
        debugPrint('Answer retry error (default mic): $retryError\nStack trace: $retryStack');
      }
    }
    notifyListeners();
  }

  Future<String?> _resolveSelectedInputDeviceId() async {
    try {
      final audioSettings = await _settingsService.getAudioSettings();
      final id = audioSettings.inputDeviceId?.trim();
      if (id == null || id.isEmpty) {
        return null;
      }

      // Avoid passing stale device IDs into getUserMedia constraints.
      try {
        final devices = await navigator.mediaDevices.enumerateDevices();
        final stillExists = devices.any(
          (device) => device.kind == 'audioinput' && (device.deviceId ?? '').trim() == id,
        );
        return stillExists ? id : null;
      } catch (e) {
        debugPrint('Failed to validate microphone deviceId, falling back: $e');
        return null;
      }
    } catch (e) {
      debugPrint('Failed to resolve audio settings: $e');
      return null;
    }
  }

  Future<void> _applySelectedOutputDevice() async {
    try {
      final audioSettings = await _settingsService.getAudioSettings();

      // Windows: apply app audio-session volume so WebRTC call audio follows the
      // user's speaker volume preference.
      if (Platform.isWindows) {
        try {
          await _windowsAudioPreviewService.setAppVolume(audioSettings.speakerVolume.clamp(0.0, 1.0));
        } catch (_) {
          // Ignore.
        }
      }

      final id = audioSettings.outputDeviceId?.trim();
      if (id == null || id.isEmpty) {
        // Try selecting an explicit default if exposed by the platform.
        try {
          final devices = await navigator.mediaDevices.enumerateDevices();
          final hasDefault = devices.any((d) => d.kind == 'audiooutput' && (d.deviceId ?? '').trim() == 'default');
          if (hasDefault) {
            await Helper.selectAudioOutput('default');
          }
        } catch (_) {
          // Ignore.
        }
        return;
      }

      await Helper.selectAudioOutput(id);
    } catch (_) {
      // Best-effort only.
    }
  }

  Map<String, dynamic> _customMediaConstraintsOptions(String? inputDeviceId) {
    return <String, dynamic>{
      'mediaConstraints': <String, dynamic>{
        'audio': inputDeviceId == null || inputDeviceId.trim().isEmpty
            ? true
            : <String, dynamic>{'deviceId': inputDeviceId},
        'video': false,
      },
    };
  }

  void _applySelectedMicrophoneToOptions(Map<String, dynamic> options, String? inputDeviceId) {
    final mediaConstraints = <String, dynamic>{
      'audio': inputDeviceId == null || inputDeviceId.trim().isEmpty
          ? true
          : <String, dynamic>{'deviceId': inputDeviceId},
      'video': false,
    };

    options['mediaConstraints'] = mediaConstraints;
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
      _bindRemoteAvatarCaptureForCall(call);
    }

    // Kick off phonebook lookup early for outgoing calls.
    if (call.direction == Direction.outgoing) {
      if (callId != null && callId.trim().isNotEmpty) {
        _pendingOutgoingCallId = callId;

        // Attach any pending phonebook contact if it already resolved.
        final pendingContact = _pendingOutgoingPhonebookContact;
        final pendingNumber = _pendingOutgoingPhoneNumber;
        if (pendingContact != null && pendingNumber != null) {
          _phonebookContactByCallId[callId] = pendingContact;
          _outgoingPhoneNumberByCallId[callId] = pendingNumber;
          _pendingOutgoingPhonebookContact = null;
          _pendingOutgoingPhoneNumber = null;
          _pendingOutgoingCallId = null;
          _pendingOutgoingPhonebookLookupStarted = false;
        }
      }

      _ensurePhonebookLookupForCall(call);
      if (callId != null && callId.trim().isNotEmpty && _pendingOutgoingDestination != null) {
        final extracted = _extractPhoneNumberCandidate(_pendingOutgoingDestination!);
        if (extracted != null && extracted.trim().isNotEmpty) {
          _outgoingPhoneNumberByCallId[callId] = extracted;
        }
        _pendingOutgoingDestination = null;
      }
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
      case CallStateEnum.STREAM:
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

        if (Platform.isWindows) {
          unawaited(() async {
            try {
              final audioSettings = await _settingsService.getAudioSettings();
              await _windowsAudioPreviewService.setAppVolume(audioSettings.speakerVolume.clamp(0.0, 1.0));
            } catch (_) {
              // Ignore.
            }
          }());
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
          _remoteAvatarUrlByCallId.remove(callId);
          _remoteAvatarListenersBoundCallIds.remove(callId);
          _phonebookLookupStartedCallIds.remove(callId);
          _phonebookContactByCallId.remove(callId);
          _outgoingPhoneNumberByCallId.remove(callId);
          if (_pendingOutgoingCallId == callId) {
            _pendingOutgoingCallId = null;
          }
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

class _CallInfoEntry {
  const _CallInfoEntry({required this.url, required this.isIcon});

  final String? url;
  final bool isIcon;
}
