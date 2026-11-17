import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../data/services/auth_service.dart';
import '../../data/services/dicebear_avatar_service.dart';
import '../../data/services/sip_backend_service.dart';
import '../../data/services/sip_bridges_websocket_service.dart';
import '../providers/avatar_config_provider.dart';

class SipRoomsPage extends StatefulWidget {
  const SipRoomsPage({super.key, this.initialRoomId});

  final String? initialRoomId;

  @override
  State<SipRoomsPage> createState() => _SipRoomsPageState();
}

class _SipRoomsPageState extends State<SipRoomsPage> {
  final SipBackendService _sipBackend = SipBackendService.instance;
  final SipBridgesWebSocketService _bridgesService = SipBridgesWebSocketService.instance;
  final AvatarConfigProvider _avatarProvider = AvatarConfigProvider();
  final AuthService _authService = AuthService();
  final TextEditingController _chatMessageController = TextEditingController();
  final ScrollController _chatScrollController = ScrollController();
  final FocusNode _chatInputFocusNode = FocusNode();

  String? _selectedRoomId;
  String? _localMachineId;
  String? _localUserIdTag;
  String? _localSipDisplayName;
  String? _localSipUsername;
  String? _subscribedChatRoomId;
  int _lastChatMessageCount = 0;
  String? _lastChatRoomForScroll;
  final Set<String> _expandedMessageTimestamps = <String>{};
  bool _isChatScrolledUnderHeader = false;
  static const bool _reverseChatList = true;
  static final RegExp _chatUrlPattern = RegExp(r'((https?:\/\/|www\.)[^\s]+)', caseSensitive: false);

  @override
  void initState() {
    super.initState();
    _chatScrollController.addListener(_handleChatScrollStateChanged);
    _selectedRoomId = widget.initialRoomId?.trim().isNotEmpty == true ? widget.initialRoomId!.trim() : null;
    _sipBackend.addListener(_onDataChanged);
    _bridgesService.addListener(_onDataChanged);
    unawaited(_loadLocalIdentity());
    // Note: Bridges connection is now handled by UserSipCoordinatorService after user login
    // If already connected, request bridges
    if (_bridgesService.isConnected) {
      _bridgesService.requestBridges();
    }
  }

  @override
  void didUpdateWidget(covariant SipRoomsPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialRoomId != widget.initialRoomId && widget.initialRoomId != null) {
      final normalized = widget.initialRoomId!.trim();
      if (normalized.isNotEmpty && normalized != _selectedRoomId) {
        _selectedRoomId = normalized;
        unawaited(_subscribeChatRoom(normalized));
      }
    }
  }

  @override
  void dispose() {
    if (_subscribedChatRoomId != null) {
      _bridgesService.unsubscribeChat(_subscribedChatRoomId!);
    }
    _chatMessageController.dispose();
    _chatScrollController.removeListener(_handleChatScrollStateChanged);
    _chatScrollController.dispose();
    _chatInputFocusNode.dispose();
    _sipBackend.removeListener(_onDataChanged);
    _bridgesService.removeListener(_onDataChanged);
    // Don't dispose AuthService - it's a singleton
    super.dispose();
  }

  void _handleChatScrollStateChanged() {
    if (!_chatScrollController.hasClients || !mounted) {
      return;
    }

    final isScrolledUnder =
        _chatScrollController.position.pixels > _chatScrollController.position.minScrollExtent + 0.5;
    if (isScrolledUnder == _isChatScrolledUnderHeader) {
      return;
    }

    setState(() {
      _isChatScrolledUnderHeader = isScrolledUnder;
    });
  }

  Future<void> _loadLocalIdentity() async {
    try {
      final machineId = await _authService.getMachineId();
      final user = _authService.currentUser;

      if (!mounted) {
        return;
      }

      setState(() {
        _localMachineId = machineId.trim();
        _localUserIdTag = user == null ? null : 'user-${user.id}';
        _localSipDisplayName = user?.name.trim().toLowerCase() ?? '';
        _localSipUsername = user?.sipUsername?.trim().toLowerCase() ?? '';
      });
    } catch (_) {
      // Ignore local identity load errors; fallback rendering still works.
    }
  }

  void _onDataChanged() {
    if (!mounted) {
      return;
    }
    setState(() {});
  }

  Future<void> _joinRoom(String roomId) async {
    await _subscribeChatRoom(roomId);
    _selectedRoomId = roomId;
    setState(() {});
  }

  Future<void> _joinRoomCall(String roomId) async {
    final normalizedRoomId = roomId.trim();
    if (normalizedRoomId.isEmpty) {
      return;
    }

    await _joinRoom(normalizedRoomId);
    await _sipBackend.joinGroupRoom(roomId: normalizedRoomId, destination: normalizedRoomId);
  }

  Future<void> _handleCallAction() async {
    if (_sipBackend.isInGroupRoom) {
      await _sipBackend.hangUp();
      return;
    }

    final selectedRoomId = _selectedRoomId?.trim();
    if (selectedRoomId == null || selectedRoomId.isEmpty) {
      return;
    }

    await _sipBackend.joinGroupRoom(roomId: selectedRoomId, destination: selectedRoomId);
  }

  Future<void> _subscribeChatRoom(String roomId) async {
    final normalized = roomId.trim();
    if (normalized.isEmpty) {
      return;
    }

    final previousRoomId = _subscribedChatRoomId;
    if (previousRoomId == normalized) {
      return;
    }

    if (previousRoomId != null && previousRoomId.isNotEmpty) {
      _bridgesService.unsubscribeChat(previousRoomId);
    }

    _subscribedChatRoomId = normalized;
    _lastChatMessageCount = 0;
    _lastChatRoomForScroll = normalized;
    _expandedMessageTimestamps.clear();
    _isChatScrolledUnderHeader = false;
    await _bridgesService.subscribeChat(normalized);
  }

  Future<void> _sendChatMessage(String roomId) async {
    final message = _chatMessageController.text.trim();
    final machineId = _localMachineId?.trim() ?? '';

    if (message.isEmpty || machineId.isEmpty) {
      return;
    }

    _bridgesService.sendChatMessage(roomId: roomId, machineId: machineId, message: message);
    _chatMessageController.clear();
    _scrollChatToBottom();
    if (mounted) {
      _chatInputFocusNode.requestFocus();
    }
  }

  void _scrollChatToBottom({bool animated = true}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_chatScrollController.hasClients) {
        return;
      }

      final targetOffset = _reverseChatList
          ? _chatScrollController.position.minScrollExtent
          : _chatScrollController.position.maxScrollExtent;

      if (animated) {
        _chatScrollController.animateTo(
          targetOffset,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOut,
        );
      } else {
        _chatScrollController.jumpTo(targetOffset);
      }
    });
  }

  SipBridgeRoom? _resolveSelectedRoom() {
    final bridges = _bridgesService.bridges;
    if (bridges.isEmpty) {
      return null;
    }

    _selectedRoomId ??= bridges.first.bridge;

    for (final room in bridges) {
      if (room.bridge == _selectedRoomId) {
        return room;
      }
    }

    _selectedRoomId = bridges.first.bridge;
    return bridges.first;
  }

  String _roomLabel(SipBridgeRoom room) {
    final displayName = room.displayName?.trim();
    if (displayName != null && displayName.isNotEmpty) {
      return displayName;
    }
    return 'Room ${room.bridge}';
  }

  Widget _buildParticipantsContent(BuildContext context, SipBridgeRoom room) {
    final screenHeight = MediaQuery.of(context).size.height;
    final useGridOnSmallHeight = screenHeight < 760;
    final useListLayout = room.participants.length > 6 && !useGridOnSmallHeight;

    if (useListLayout) {
      return _buildParticipantsList(context, room);
    }
    return _buildParticipantsAvatarGrid(context, room);
  }

  Widget _buildRoomActionBar(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final isInCall = _sipBackend.isInGroupRoom;
    final hasSelectedRoom = _selectedRoomId?.trim().isNotEmpty == true;

    return Container(
      decoration: BoxDecoration(color: colorScheme.surfaceContainer),
      child: SafeArea(
        top: false,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          child: Row(
            children: [
              _buildActionBarUserAvatar(context),
              Expanded(
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    if (isInCall)
                      SizedBox(
                        height: 44,
                        width: 44,
                        child: IconButton.filledTonal(
                          tooltip: _sipBackend.isMuted ? 'Unmute' : 'Mute',
                          onPressed: _sipBackend.toggleMute,
                          style: IconButton.styleFrom(visualDensity: VisualDensity.compact),
                          icon: Icon(_sipBackend.isMuted ? Icons.mic_off : Icons.mic),
                        ),
                      ),
                    if (isInCall) const SizedBox(width: 8),
                    SizedBox(
                      height: 44,
                      width: 44,
                      child: IconButton.filled(
                        tooltip: isInCall ? 'Disconnect' : 'Join call',
                        onPressed: isInCall || hasSelectedRoom ? _handleCallAction : null,
                        style: IconButton.styleFrom(
                          backgroundColor: isInCall ? colorScheme.error : colorScheme.primary,
                          foregroundColor: isInCall ? colorScheme.onError : colorScheme.onPrimary,
                          visualDensity: VisualDensity.compact,
                        ),
                        icon: Icon(isInCall ? Icons.call_end : Icons.call),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildParticipantsAvatarGrid(BuildContext context, SipBridgeRoom room) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    final participants = room.participants;
    if (participants.isEmpty) {
      return Container(
        color: colorScheme.surfaceContainer,
        child: Center(child: Text('No users in this room', style: textTheme.titleMedium)),
      );
    }

    return Container(
      color: colorScheme.surfaceContainer,
      child: GridView.builder(
        padding: const EdgeInsets.all(20),
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: (MediaQuery.of(context).size.width ~/ 250).clamp(5, 10),
          crossAxisSpacing: 0,
          mainAxisSpacing: 0,
          childAspectRatio: 1.5,
        ),
        itemCount: participants.length,
        itemBuilder: (context, index) {
          final participant = participants[index];
          final isTalking = participant.talking;

          return LayoutBuilder(
            builder: (context, itemConstraints) {
              final targetRadius = (itemConstraints.maxWidth / 3).clamp(32.0, 64.0);

              return Tooltip(
                message: participant.user,
                child: _buildParticipantGlowingAvatar(context, participant, radius: targetRadius, isTalking: isTalking),
              );
            },
          );
        },
      ),
    );
  }

  Widget _buildParticipantsList(BuildContext context, SipBridgeRoom room) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return GridView.builder(
      padding: const EdgeInsets.all(20),
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: (MediaQuery.of(context).size.width ~/ 160).clamp(1, 8),
        crossAxisSpacing: 12,
        mainAxisSpacing: 10,
        childAspectRatio: 0.88,
      ),
      itemBuilder: (context, index) {
        final participant = room.participants[index];
        final isTalking = participant.talking;

        return Tooltip(
          message: '${participant.user}\n${participant.machineId ?? participant.userId ?? participant.channel}',
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              _buildParticipantGlowingAvatar(context, participant, radius: 30, isTalking: isTalking),
              const SizedBox(height: 8),
              Text(
                isTalking ? 'Talking' : 'Connected',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: textTheme.labelSmall?.copyWith(
                  color: isTalking ? colorScheme.primary : colorScheme.onSurfaceVariant,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        );
      },
      itemCount: room.participants.length,
    );
  }

  Widget _buildParticipantGlowingAvatar(
    BuildContext context,
    SipBridgeParticipant participant, {
    required double radius,
    required bool isTalking,
  }) {
    final colorScheme = Theme.of(context).colorScheme;

    return AnimatedContainer(
      duration: const Duration(milliseconds: 150),
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        boxShadow: isTalking
            ? [
                BoxShadow(
                  offset: Offset(0, 5),
                  color: colorScheme.primary.withValues(alpha: 0.3),
                  blurRadius: 18,
                  spreadRadius: 1,
                ),
              ]
            : const [BoxShadow(offset: Offset(0, 5), color: Colors.transparent, blurRadius: 18, spreadRadius: 1)],
      ),
      child: _buildParticipantAvatar(context, participant, radius: radius, isTalking: isTalking),
    );
  }

  String? _participantAvatarProvider(SipBridgeParticipant participant) {
    final avatarUrl = participant.avatar?.trim();
    if (avatarUrl == null || avatarUrl.isEmpty) {
      return null;
    }

    final uri = Uri.tryParse(avatarUrl);
    final isNetwork = uri != null && (uri.scheme == 'http' || uri.scheme == 'https');
    if (!isNetwork) {
      return null;
    }

    return avatarUrl;
  }

  String? _chatAvatarProvider(String? avatarUrl) {
    final trimmed = avatarUrl?.trim();
    if (trimmed == null || trimmed.isEmpty) {
      return null;
    }

    final uri = Uri.tryParse(trimmed);
    final isNetwork = uri != null && (uri.scheme == 'http' || uri.scheme == 'https');
    if (!isNetwork) {
      return null;
    }

    return trimmed;
  }

  Widget _buildChatMessageAvatar(BuildContext context, {required String avatarLabel, required String? avatarUrl}) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final resolvedUrl = _chatAvatarProvider(avatarUrl);

    if (resolvedUrl == null) {
      return CircleAvatar(
        radius: 16,
        backgroundColor: colorScheme.secondaryContainer,
        child: Text(
          avatarLabel,
          style: textTheme.labelSmall?.copyWith(color: colorScheme.onSecondaryContainer, fontWeight: FontWeight.w700),
        ),
      );
    }

    final fallback = CircleAvatar(
      radius: 16,
      backgroundColor: colorScheme.secondaryContainer,
      child: Text(
        avatarLabel,
        style: textTheme.labelSmall?.copyWith(color: colorScheme.onSecondaryContainer, fontWeight: FontWeight.w700),
      ),
    );

    return SizedBox(
      width: 32,
      height: 32,
      child: ClipOval(
        child: Image.network(
          resolvedUrl,
          fit: BoxFit.cover,
          errorBuilder: (context, error, stackTrace) => fallback,
          loadingBuilder: (context, child, loadingProgress) {
            if (loadingProgress == null) {
              return child;
            }
            return fallback;
          },
        ),
      ),
    );
  }

  bool _isCurrentUserParticipant(SipBridgeParticipant participant) {
    final participantMachineId = participant.machineId?.trim().toLowerCase();
    final localMachineId = _localMachineId?.trim().toLowerCase();

    if (participantMachineId != null && participantMachineId.isNotEmpty && localMachineId != null) {
      if (participantMachineId == localMachineId) {
        return true;
      }
      return false;
    }

    // Some bridge backends only provide a `user-*` identifier.
    final participantUserId = participant.userId?.trim().toLowerCase();
    final localUserId = _localUserIdTag?.trim().toLowerCase();
    if (participantUserId != null && participantUserId.isNotEmpty && localUserId != null && localUserId.isNotEmpty) {
      if (participantUserId == localUserId) {
        return true;
      }
    }

    final participantName = participant.user.trim().toLowerCase();
    if (participantName.isEmpty) {
      return false;
    }

    if (_localSipDisplayName != null && _localSipDisplayName!.isNotEmpty && participantName == _localSipDisplayName) {
      return true;
    }

    if (_localSipUsername != null && _localSipUsername!.isNotEmpty && participantName == _localSipUsername) {
      return true;
    }

    return false;
  }

  Widget _buildParticipantAvatar(
    BuildContext context,
    SipBridgeParticipant participant, {
    required double radius,
    required bool isTalking,
  }) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final avatarProvider = _participantAvatarProvider(participant);

    // Current user: always render locally with theme-based background.
    // Background is a local rendering concern — not baked into the server URL.
    if (_isCurrentUserParticipant(participant)) {
      return DiceBearAvatarService.toCircularAvatar(
        _avatarProvider.generateAvatarWithFeatures(
          size: (radius * 100).round(),
          backgroundColor: colorScheme.primaryContainer,
        ),
        radius: radius,
      );
    }

    // Other participants: prefer server-provided avatar when available.
    if (avatarProvider != null) {
      return SizedBox(width: radius * 2, height: radius * 2, child: Image.network(avatarProvider));
    }

    // No avatar → initials fallback.
    return CircleAvatar(
      radius: radius,
      backgroundColor: isTalking ? colorScheme.primary : colorScheme.secondaryContainer,
      child: Text(
        _participantInitials(participant.user),
        style: textTheme.labelMedium?.copyWith(
          color: isTalking ? colorScheme.onPrimary : colorScheme.onSecondaryContainer,
          fontWeight: FontWeight.bold,
        ),
      ),
    );
  }

  Widget _buildActionBarUserAvatar(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return DiceBearAvatarService.toCircularAvatar(
      _avatarProvider.generateAvatarWithFeatures(size: 50, backgroundColor: colorScheme.primaryContainer),
      radius: 25,
    );
  }

  Widget _buildRoomSubtitle(BuildContext context, SipBridgeRoom room) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final participants = room.participants;

    if (participants.isEmpty) {
      return const SizedBox.shrink();
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ...participants.take(3).map((participant) {
          final isTalking = participant.talking;
          final isCurrentUser = _isCurrentUserParticipant(participant);

          return Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Row(
              children: [
                _buildParticipantAvatar(context, participant, radius: 15, isTalking: isTalking),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    isCurrentUser ? '${participant.user} (You)' : participant.user,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: textTheme.bodySmall?.copyWith(
                      fontWeight: isTalking ? FontWeight.w700 : FontWeight.w500,
                      color: isTalking ? colorScheme.primary : colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ),
          );
        }),
        if (participants.length > 3)
          Text(
            'and ${participants.length - 3} more',
            style: textTheme.labelSmall?.copyWith(color: colorScheme.onSurfaceVariant),
          ),
      ],
    );
  }

  String _participantInitials(String rawName) {
    final name = rawName.trim();
    if (name.isEmpty) {
      return '?';
    }

    final parts = name.split(RegExp(r'\s+')).where((value) => value.isNotEmpty).toList();
    if (parts.isEmpty) {
      return '?';
    }

    if (parts.length == 1) {
      final value = parts.first;
      return value.length >= 2 ? value.substring(0, 2).toUpperCase() : value.toUpperCase();
    }

    return '${parts.first[0]}${parts[1][0]}'.toUpperCase();
  }

  String _formatChatTimestamp(DateTime timestamp) {
    final local = timestamp.toLocal();
    final hour = local.hour.toString().padLeft(2, '0');
    final minute = local.minute.toString().padLeft(2, '0');
    return '$hour:$minute';
  }

  String _chatMessageToggleKey(SipRoomChatMessage message) {
    return '${message.roomId}|${message.machineId}|${message.timestamp.toUtc().toIso8601String()}|${message.message}';
  }

  void _toggleMessageTimestamp(SipRoomChatMessage message) {
    final key = _chatMessageToggleKey(message);
    setState(() {
      if (_expandedMessageTimestamps.contains(key)) {
        _expandedMessageTimestamps.remove(key);
      } else {
        _expandedMessageTimestamps.add(key);
      }
    });
  }

  bool _isSameChatDay(DateTime left, DateTime right) {
    final leftLocal = left.toLocal();
    final rightLocal = right.toLocal();
    return leftLocal.year == rightLocal.year && leftLocal.month == rightLocal.month && leftLocal.day == rightLocal.day;
  }

  String _formatChatDateLabel(DateTime timestamp) {
    final value = timestamp.toLocal();
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final messageDate = DateTime(value.year, value.month, value.day);
    final daysDiff = today.difference(messageDate).inDays;

    if (daysDiff == 0) {
      return 'Today';
    }
    if (daysDiff == 1) {
      return 'Yesterday';
    }

    const months = <String>['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    final month = months[value.month - 1];
    return '$month ${value.day}, ${value.year}';
  }

  bool _isLinkedChatMessage(SipRoomChatMessage current, SipRoomChatMessage adjacent) {
    final currentSender = current.machineId.trim().toLowerCase();
    final adjacentSender = adjacent.machineId.trim().toLowerCase();
    if (currentSender.isEmpty || adjacentSender.isEmpty || currentSender != adjacentSender) {
      return false;
    }

    final delta = current.timestamp.difference(adjacent.timestamp).inMinutes.abs();
    return delta <= 2;
  }

  String _trimTrailingPunctuation(String value) {
    return value.replaceFirst(RegExp(r'[\.,!\?;:]+$'), '');
  }

  Uri? _normalizeChatLinkUri(String rawValue) {
    final trimmed = _trimTrailingPunctuation(rawValue.trim());
    if (trimmed.isEmpty) {
      return null;
    }

    final prefixed = trimmed.startsWith('www.') ? 'https://$trimmed' : trimmed;
    final parsed = Uri.tryParse(prefixed);
    if (parsed == null) {
      return null;
    }

    if (parsed.scheme != 'http' && parsed.scheme != 'https') {
      return null;
    }

    return parsed;
  }

  Future<void> _openChatLink(String rawValue) async {
    final uri = _normalizeChatLinkUri(rawValue);
    if (uri == null) {
      return;
    }

    final launched = await launchUrl(uri, mode: LaunchMode.platformDefault);
    if (!launched || !mounted) {
      return;
    }
  }

  List<InlineSpan> _buildChatMessageSpans(
    BuildContext context,
    String message,
    TextStyle? baseStyle,
    TextStyle? linkStyle,
  ) {
    final spans = <InlineSpan>[];
    var start = 0;

    for (final match in _chatUrlPattern.allMatches(message)) {
      if (match.start > start) {
        spans.add(TextSpan(text: message.substring(start, match.start), style: baseStyle));
      }

      final rawUrl = match.group(0);
      if (rawUrl != null && rawUrl.isNotEmpty) {
        final displayUrl = _trimTrailingPunctuation(rawUrl);
        spans.add(
          TextSpan(
            text: displayUrl,
            style: linkStyle,
            recognizer: TapGestureRecognizer()..onTap = () => unawaited(_openChatLink(rawUrl)),
          ),
        );

        final trailing = rawUrl.substring(displayUrl.length);
        if (trailing.isNotEmpty) {
          spans.add(TextSpan(text: trailing, style: baseStyle));
        }
      }

      start = match.end;
    }

    if (start < message.length) {
      spans.add(TextSpan(text: message.substring(start), style: baseStyle));
    }

    if (spans.isEmpty) {
      return <InlineSpan>[TextSpan(text: message, style: baseStyle)];
    }

    return spans;
  }

  String _resolveChatSenderLabel(SipBridgeRoom room, String senderId, {String? username, required bool isOwnMessage}) {
    if (isOwnMessage) {
      return 'You';
    }

    final normalizedSenderId = senderId.trim().toLowerCase();
    final trimmedUsername = username?.trim();
    final resolvedUsername =
        (trimmedUsername != null && trimmedUsername.isNotEmpty && trimmedUsername.toLowerCase() != 'unknown')
        ? trimmedUsername
        : null;

    if (normalizedSenderId.isEmpty) {
      return resolvedUsername ?? 'Unknown';
    }

    for (final participant in room.participants) {
      final participantMachineId = participant.machineId?.trim().toLowerCase();
      final participantUserId = participant.userId?.trim().toLowerCase();
      final matches =
          (participantMachineId != null &&
              participantMachineId.isNotEmpty &&
              participantMachineId == normalizedSenderId) ||
          (participantUserId != null && participantUserId.isNotEmpty && participantUserId == normalizedSenderId);
      if (matches) {
        final participantName = participant.user.trim();
        if (participantName.isNotEmpty && participantName.toLowerCase() != 'unknown') {
          return participantName;
        }

        if (resolvedUsername != null) {
          return resolvedUsername;
        }
      }
    }

    return resolvedUsername ?? senderId;
  }

  Widget _buildRoomChatPanel(BuildContext context, SipBridgeRoom room) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final chatMessages = [..._bridgesService.chatMessagesForRoom(room.bridge)]
      ..sort((left, right) => right.timestamp.compareTo(left.timestamp));

    if (_lastChatRoomForScroll != room.bridge || chatMessages.length != _lastChatMessageCount) {
      _lastChatRoomForScroll = room.bridge;
      _lastChatMessageCount = chatMessages.length;
      _scrollChatToBottom(animated: false);
    }

    return Container(
      color: colorScheme.surfaceContainerHigh,
      child: Column(
        children: [
          Expanded(
            child: chatMessages.isEmpty
                ? Center(
                    child: Text(
                      'No chat messages yet',
                      style: textTheme.bodyLarge?.copyWith(color: colorScheme.onSurfaceVariant),
                    ),
                  )
                : ListView.separated(
                    controller: _chatScrollController,
                    reverse: _reverseChatList,
                    padding: const EdgeInsets.fromLTRB(18, 16, 18, 14),
                    itemCount: chatMessages.length,
                    separatorBuilder: (_, index) {
                      final current = chatMessages[index];
                      final next = chatMessages[index + 1];
                      return SizedBox(height: _isLinkedChatMessage(current, next) ? 2 : 10);
                    },
                    itemBuilder: (context, index) {
                      final message = chatMessages[index];
                      final newerMessage = index > 0 ? chatMessages[index - 1] : null;
                      final olderMessage = index < chatMessages.length - 1 ? chatMessages[index + 1] : null;
                      final showDateDivider =
                          olderMessage == null || !_isSameChatDay(message.timestamp, olderMessage.timestamp);
                      final normalizedSenderId = message.machineId.trim().toLowerCase();
                      final localMachineId = _localMachineId?.trim().toLowerCase() ?? '';
                      final localUserId = _localUserIdTag?.trim().toLowerCase() ?? '';
                      final isOwnMessage =
                          (localMachineId.isNotEmpty && normalizedSenderId == localMachineId) ||
                          (localUserId.isNotEmpty && normalizedSenderId == localUserId);
                      final linkedWithPrevious = olderMessage != null && _isLinkedChatMessage(message, olderMessage);
                      final linkedWithNext = newerMessage != null && _isLinkedChatMessage(message, newerMessage);
                      final isLastMessage = index == 0;
                      final senderLabel = _resolveChatSenderLabel(
                        room,
                        message.machineId,
                        username: message.username,
                        isOwnMessage: isOwnMessage,
                      );
                      final avatarLabel = senderLabel == 'You' ? 'Y' : _participantInitials(senderLabel);
                      final showTimestamp = _expandedMessageTimestamps.contains(_chatMessageToggleKey(message));

                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (showDateDivider)
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 8),
                              child: Align(
                                child: Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                                  decoration: BoxDecoration(
                                    color: colorScheme.primaryContainer,
                                    borderRadius: BorderRadius.circular(14),
                                    border: Border.all(color: colorScheme.primary.withValues(alpha: 0.35)),
                                  ),
                                  child: Text(
                                    _formatChatDateLabel(message.timestamp),
                                    style: textTheme.labelSmall?.copyWith(
                                      color: colorScheme.onPrimaryContainer,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            mainAxisAlignment: isOwnMessage ? MainAxisAlignment.end : MainAxisAlignment.start,
                            children: [
                              if (!isOwnMessage)
                                Padding(
                                  padding: const EdgeInsets.only(right: 10),
                                  child: linkedWithPrevious
                                      ? const SizedBox(width: 32, height: 32)
                                      : _buildChatMessageAvatar(
                                          context,
                                          avatarLabel: avatarLabel,
                                          avatarUrl: message.avatarUrl,
                                        ),
                                ),
                              Flexible(
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  crossAxisAlignment: isOwnMessage ? CrossAxisAlignment.end : CrossAxisAlignment.start,
                                  children: [
                                    GestureDetector(
                                      behavior: HitTestBehavior.opaque,
                                      onTap: () => _toggleMessageTimestamp(message),
                                      child: Container(
                                        constraints: const BoxConstraints(maxWidth: double.infinity, minWidth: 200),
                                        padding: const EdgeInsets.fromLTRB(12, 9, 12, 10),
                                        decoration: BoxDecoration(
                                          color: isOwnMessage ? colorScheme.primaryContainer : colorScheme.surface,
                                          borderRadius: BorderRadius.only(
                                            topLeft: Radius.circular(linkedWithPrevious ? (isOwnMessage ? 18 : 4) : 18),
                                            topRight: Radius.circular(
                                              linkedWithPrevious ? (isOwnMessage ? 4 : 18) : 18,
                                            ),
                                            bottomLeft: Radius.circular(linkedWithNext ? (isOwnMessage ? 18 : 4) : 18),
                                            bottomRight: Radius.circular(
                                              linkedWithNext ? (isOwnMessage ? (isLastMessage ? 18 : 4) : 18) : 18,
                                            ),
                                          ),
                                          border: Border.all(
                                            color: isOwnMessage
                                                ? colorScheme.primaryContainer
                                                : colorScheme.outlineVariant.withValues(alpha: 0.85),
                                          ),
                                        ),
                                        child: Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                                            Padding(
                                              padding: const EdgeInsets.only(bottom: 6),
                                              child: Text(
                                                senderLabel,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: textTheme.labelMedium?.copyWith(
                                                  fontWeight: FontWeight.w700,
                                                  color: isOwnMessage
                                                      ? colorScheme.onPrimaryContainer
                                                      : colorScheme.onSurfaceVariant,
                                                ),
                                              ),
                                            ),
                                            SelectableText.rich(
                                              TextSpan(
                                                children: _buildChatMessageSpans(
                                                  context,
                                                  message.message,
                                                  textTheme.bodyMedium?.copyWith(
                                                    color: isOwnMessage
                                                        ? colorScheme.onPrimaryContainer
                                                        : colorScheme.onSurface,
                                                    height: 1.35,
                                                  ),
                                                  textTheme.bodyMedium?.copyWith(
                                                    color: isOwnMessage
                                                        ? colorScheme.onPrimaryContainer
                                                        : colorScheme.primaryContainer,
                                                    decoration: TextDecoration.underline,
                                                    height: 1.35,
                                                  ),
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                    if (showTimestamp)
                                      Padding(
                                        padding: const EdgeInsets.only(top: 4, right: 4, left: 4),
                                        child: Text(
                                          _formatChatTimestamp(message.timestamp),
                                          style: textTheme.labelSmall?.copyWith(color: colorScheme.onSurfaceVariant),
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ],
                      );
                    },
                  ),
          ),
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(color: colorScheme.surfaceContainer),
            child: Row(
              children: [
                Expanded(
                  child: Container(
                    decoration: BoxDecoration(
                      color: colorScheme.surfaceContainerHigh,
                      borderRadius: BorderRadius.circular(24),
                      border: Border.all(color: colorScheme.outlineVariant),
                    ),
                    child: TextField(
                      controller: _chatMessageController,
                      focusNode: _chatInputFocusNode,
                      textInputAction: TextInputAction.send,
                      minLines: 1,
                      maxLines: 4,
                      decoration: const InputDecoration(
                        hintText: 'Type a message…',
                        border: InputBorder.none,
                        contentPadding: EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                        isDense: true,
                      ),
                      onSubmitted: (_) => _sendChatMessage(room.bridge),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                SizedBox(
                  width: 44,
                  height: 44,
                  child: IconButton.filled(
                    tooltip: 'Send message',
                    onPressed: () => _sendChatMessage(room.bridge),
                    icon: const Icon(Icons.send_rounded),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final selectedRoom = _resolveSelectedRoom();

    if (selectedRoom != null && selectedRoom.bridge != _subscribedChatRoomId) {
      unawaited(_subscribeChatRoom(selectedRoom.bridge));
    }

    final canJoinSelectedRoom =
        selectedRoom != null &&
        (_sipBackend.activeGroupRoomId == null || _sipBackend.activeGroupRoomId != selectedRoom.bridge);
    const headerActionHeight = 40.0;
    final screenHeight = MediaQuery.of(context).size.height;
    final showChatOnly = screenHeight < 650;

    return Row(
      children: [
        Container(
          width: 280,
          decoration: BoxDecoration(color: colorScheme.surfaceContainerLowest),
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                child: Row(
                  children: [
                    Expanded(
                      child: Text('Rooms', style: textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
                    ),
                    IconButton(
                      tooltip: 'Refresh rooms',
                      onPressed: _bridgesService.requestBridges,
                      icon: const Icon(Icons.refresh),
                    ),
                  ],
                ),
              ),
              if (_bridgesService.isConnecting)
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                  child: LinearProgressIndicator(),
                ),
              if (_bridgesService.error != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                  child: Text(_bridgesService.error!, style: textTheme.bodySmall?.copyWith(color: colorScheme.error)),
                ),
              Expanded(
                child: Container(
                  color: colorScheme.surfaceContainerLow,
                  child: ListView.builder(
                    itemCount: _bridgesService.bridges.length,
                    itemBuilder: (context, index) {
                      final room = _bridgesService.bridges[index];
                      final isSelected = room.bridge == _selectedRoomId;
                      final isActiveRoom = room.bridge == _sipBackend.activeGroupRoomId;

                      return Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Material(
                              color: isSelected ? colorScheme.secondaryContainer : Colors.transparent,
                              borderRadius: BorderRadius.circular(8),
                              child: ListTile(
                                dense: true,
                                contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                                leading: Icon(
                                  color: colorScheme.onSecondaryContainer,
                                  isActiveRoom ? Icons.record_voice_over : Icons.volume_up_outlined,
                                ),
                                title: Text(_roomLabel(room), maxLines: 1, overflow: TextOverflow.ellipsis),
                                subtitle: Text('${room.participants.length} connected'),
                                onTap: () => _joinRoom(room.bridge),
                              ),
                            ),
                            Padding(
                              padding: const EdgeInsets.fromLTRB(16, 6, 8, 10),
                              child: _buildRoomSubtitle(context, room),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ),
              ),
              _buildRoomActionBar(context),
            ],
          ),
        ),
        Expanded(
          child: selectedRoom == null
              ? Center(
                  child: Text(
                    _bridgesService.isConnecting ? 'Connecting to room service…' : 'No rooms available',
                    style: textTheme.titleMedium,
                  ),
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    AnimatedContainer(
                      duration: const Duration(milliseconds: 160),
                      decoration: BoxDecoration(
                        color: colorScheme.surface,
                        boxShadow: _isChatScrolledUnderHeader
                            ? [
                                BoxShadow(
                                  color: colorScheme.shadow.withValues(alpha: 0.16),
                                  blurRadius: 10,
                                  offset: const Offset(0, 3),
                                ),
                              ]
                            : const [],
                      ),
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                _roomLabel(selectedRoom),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.bold),
                              ),
                            ),
                            const SizedBox(width: 12),
                            if (canJoinSelectedRoom)
                              SizedBox(
                                height: headerActionHeight,
                                child: FilledButton.icon(
                                  onPressed: () => _joinRoomCall(selectedRoom.bridge),
                                  style: FilledButton.styleFrom(
                                    padding: const EdgeInsets.symmetric(horizontal: 12),
                                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                  ),
                                  icon: const Icon(Icons.call),
                                  label: const Text('Join'),
                                ),
                              ),
                            const SizedBox(width: 12),
                            if (_sipBackend.activeGroupRoomId == selectedRoom.bridge)
                              SizedBox(
                                height: headerActionHeight,
                                child: FilledButton(
                                  onPressed: null,
                                  style: FilledButton.styleFrom(
                                    disabledBackgroundColor: colorScheme.primaryContainer,
                                    disabledForegroundColor: colorScheme.onPrimaryContainer,
                                    padding: const EdgeInsets.symmetric(horizontal: 12),
                                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                  ),
                                  child: const Text('Connected'),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                    Expanded(
                      child: showChatOnly
                          ? _buildRoomChatPanel(context, selectedRoom)
                          : Column(
                              children: [
                                Expanded(child: _buildParticipantsContent(context, selectedRoom)),
                                const Divider(height: 1),
                                Expanded(flex: 2, child: _buildRoomChatPanel(context, selectedRoom)),
                              ],
                            ),
                    ),
                  ],
                ),
        ),
      ],
    );
  }
}
