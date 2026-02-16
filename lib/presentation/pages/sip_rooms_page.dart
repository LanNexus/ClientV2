import 'dart:async';

import 'package:flutter/material.dart';

import '../../data/services/app_settings_service.dart';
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
  final AppSettingsService _settingsService = AppSettingsService();
  final AuthService _authService = AuthService();

  String? _selectedRoomId;
  String? _localMachineId;
  String? _localSipDisplayName;
  String? _localSipUsername;

  @override
  void initState() {
    super.initState();
    _selectedRoomId = widget.initialRoomId?.trim().isNotEmpty == true ? widget.initialRoomId!.trim() : null;
    _sipBackend.addListener(_onDataChanged);
    _bridgesService.addListener(_onDataChanged);
    unawaited(_loadLocalIdentity());
    unawaited(
      _bridgesService.connect().then((_) {
        _bridgesService.requestBridges();
      }),
    );
  }

  @override
  void didUpdateWidget(covariant SipRoomsPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialRoomId != widget.initialRoomId && widget.initialRoomId != null) {
      final normalized = widget.initialRoomId!.trim();
      if (normalized.isNotEmpty && normalized != _selectedRoomId) {
        _selectedRoomId = normalized;
      }
    }
  }

  @override
  void dispose() {
    _sipBackend.removeListener(_onDataChanged);
    _bridgesService.removeListener(_onDataChanged);
    _authService.dispose();
    super.dispose();
  }

  Future<void> _loadLocalIdentity() async {
    try {
      final settings = await _settingsService.getSipSettings();
      final machineId = await _authService.getMachineId();
      if (!mounted) {
        return;
      }

      setState(() {
        _localMachineId = machineId.trim().toLowerCase();
        _localSipDisplayName = settings.displayName.trim().toLowerCase();
        _localSipUsername = settings.username.trim().toLowerCase();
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
    _selectedRoomId = roomId;
    setState(() {});
    await _sipBackend.joinGroupRoom(roomId: roomId, destination: roomId);
  }

  SipBridgeRoom? _resolveSelectedRoom() {
    final bridges = _bridgesService.bridges;
    if (bridges.isEmpty) {
      return null;
    }

    if (_selectedRoomId == null) {
      _selectedRoomId = bridges.first.bridge;
    }

    for (final room in bridges) {
      if (room.bridge == _selectedRoomId) {
        return room;
      }
    }

    _selectedRoomId = bridges.first.bridge;
    return bridges.first;
  }

  Widget _buildParticipantsContent(BuildContext context, SipBridgeRoom room) {
    if (room.participants.length > 6) {
      return _buildParticipantsList(context, room);
    }
    return _buildParticipantsAvatarGrid(context, room);
  }

  Widget _buildRoomActionBar(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    if (!_sipBackend.isInGroupRoom) {
      return const SizedBox.shrink();
    }

    return Container(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
      decoration: BoxDecoration(
        color: colorScheme.surface,
        border: Border(top: BorderSide(color: colorScheme.outlineVariant)),
      ),
      child: SafeArea(
        top: false,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            color: colorScheme.primaryContainer,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: colorScheme.primary, width: 1.4),
            boxShadow: [
              BoxShadow(color: colorScheme.shadow.withValues(alpha: 0.2), blurRadius: 14, offset: const Offset(0, 4)),
            ],
          ),
          child: Stack(
            alignment: Alignment.center,
            children: [
              Align(alignment: Alignment.centerLeft, child: _buildActionBarUserAvatar(context)),
              Center(
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    FilledButton.tonalIcon(
                      onPressed: _sipBackend.toggleMute,
                      style: FilledButton.styleFrom(
                        backgroundColor: colorScheme.surface,
                        foregroundColor: colorScheme.onSurface,
                      ),
                      icon: Icon(_sipBackend.isMuted ? Icons.mic_off : Icons.mic),
                      label: Text(_sipBackend.isMuted ? 'Unmute' : 'Mute'),
                    ),
                    const SizedBox(width: 8),
                    FilledButton.icon(
                      onPressed: _sipBackend.hangUp,
                      style: FilledButton.styleFrom(
                        backgroundColor: colorScheme.error,
                        foregroundColor: colorScheme.onError,
                      ),
                      icon: const Icon(Icons.call_end),
                      label: const Text('Disconnect'),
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
      return Center(child: Text('No users in this room', style: textTheme.titleMedium));
    }

    return GridView.builder(
      padding: const EdgeInsets.all(20),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 3,
        crossAxisSpacing: 16,
        mainAxisSpacing: 16,
        childAspectRatio: 0.9,
      ),
      itemCount: participants.length,
      itemBuilder: (context, index) {
        final participant = participants[index];
        final isTalking = participant.talking;

        return AnimatedContainer(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOut,
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
          decoration: BoxDecoration(
            color: isTalking ? colorScheme.primaryContainer.withValues(alpha: 0.6) : colorScheme.surfaceContainerLow,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: isTalking ? colorScheme.primary : colorScheme.outlineVariant,
              width: isTalking ? 1.6 : 1,
            ),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                padding: const EdgeInsets.all(2),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(color: isTalking ? colorScheme.primary : colorScheme.outlineVariant, width: 2),
                ),
                child: CircleAvatar(
                  radius: 28,
                  backgroundColor: Colors.transparent,
                  child: _buildParticipantAvatar(context, participant, radius: 28, isTalking: isTalking),
                ),
              ),
              const SizedBox(height: 10),
              Text(
                participant.user,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                  color: isTalking ? colorScheme.onPrimaryContainer : colorScheme.onSurface,
                ),
              ),
              const SizedBox(height: 4),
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
    );
  }

  Widget _buildParticipantsList(BuildContext context, SipBridgeRoom room) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return ListView.separated(
      padding: const EdgeInsets.all(20),
      itemBuilder: (context, index) {
        final participant = room.participants[index];
        final isTalking = participant.talking;

        return AnimatedContainer(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOut,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            color: isTalking ? colorScheme.primaryContainer.withValues(alpha: 0.6) : colorScheme.surfaceContainerLow,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: isTalking ? colorScheme.primary : colorScheme.outlineVariant,
              width: isTalking ? 1.6 : 1,
            ),
          ),
          child: Row(
            children: [
              CircleAvatar(
                radius: 18,
                backgroundColor: Colors.transparent,
                child: _buildParticipantAvatar(context, participant, radius: 18, isTalking: isTalking),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      participant.user,
                      style: textTheme.titleMedium?.copyWith(
                        color: isTalking ? colorScheme.onPrimaryContainer : colorScheme.onSurface,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      participant.machineId ?? participant.channel,
                      style: textTheme.bodySmall?.copyWith(color: colorScheme.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
              if (isTalking)
                Text(
                  'Talking',
                  style: textTheme.labelMedium?.copyWith(color: colorScheme.primary, fontWeight: FontWeight.w700),
                ),
            ],
          ),
        );
      },
      separatorBuilder: (context, index) => const SizedBox(height: 10),
      itemCount: room.participants.length,
    );
  }

  ImageProvider<Object>? _participantAvatarProvider(SipBridgeParticipant participant) {
    final avatarUrl = participant.avatar?.trim();
    if (avatarUrl == null || avatarUrl.isEmpty) {
      return null;
    }

    final uri = Uri.tryParse(avatarUrl);
    final isNetwork = uri != null && (uri.scheme == 'http' || uri.scheme == 'https');
    if (!isNetwork) {
      return null;
    }

    return NetworkImage(avatarUrl);
  }

  bool _isCurrentUserParticipant(SipBridgeParticipant participant) {
    final participantMachineId = participant.machineId?.trim().toLowerCase();
    final localMachineId = _localMachineId;

    if (participantMachineId != null && participantMachineId.isNotEmpty && localMachineId != null) {
      if (participantMachineId == localMachineId) {
        return true;
      }
      return false;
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

    if (_isCurrentUserParticipant(participant)) {
      return DiceBearAvatarService.toCircularAvatar(
        _avatarProvider.generateAvatarWithFeatures(size: (radius * 2).round(), backgroundColor: colorScheme.primary),
        radius: radius,
      );
    }

    return CircleAvatar(
      radius: radius,
      backgroundColor: isTalking ? colorScheme.primary : colorScheme.secondaryContainer,
      foregroundImage: _participantAvatarProvider(participant),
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

    return Container(
      child: DiceBearAvatarService.toCircularAvatar(
        _avatarProvider.generateAvatarWithFeatures(size: 32, backgroundColor: colorScheme.primary),
        radius: 25,
      ),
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

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final selectedRoom = _resolveSelectedRoom();

    return Row(
      children: [
        Container(
          width: 280,
          decoration: BoxDecoration(
            color: colorScheme.surfaceContainerLow,
            border: Border(right: BorderSide(color: colorScheme.outlineVariant)),
          ),
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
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
                child: ListView.builder(
                  itemCount: _bridgesService.bridges.length,
                  itemBuilder: (context, index) {
                    final room = _bridgesService.bridges[index];
                    final isSelected = room.bridge == _selectedRoomId;
                    final isActiveRoom = room.bridge == _sipBackend.activeGroupRoomId;

                    return Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                      child: Material(
                        color: isSelected ? colorScheme.secondaryContainer : Colors.transparent,
                        borderRadius: BorderRadius.circular(8),
                        child: ListTile(
                          dense: true,
                          contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                          leading: Icon(isActiveRoom ? Icons.record_voice_over : Icons.volume_up_outlined),
                          title: Text('Room ${room.bridge}'),
                          subtitle: Text('${room.participants.length} connected'),
                          trailing: FilledButton.tonal(
                            onPressed: () => _joinRoom(room.bridge),
                            child: Text(isActiveRoom ? 'Joined' : 'Join'),
                          ),
                          onTap: () {
                            _selectedRoomId = room.bridge;
                            setState(() {});
                          },
                        ),
                      ),
                    );
                  },
                ),
              ),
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
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 20, 20, 12),
                      child: Row(
                        children: [
                          Text(
                            'Room ${selectedRoom.bridge}',
                            style: textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.bold),
                          ),
                          const SizedBox(width: 12),
                          if (_sipBackend.activeGroupRoomId == selectedRoom.bridge)
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                              decoration: BoxDecoration(
                                color: colorScheme.primaryContainer,
                                borderRadius: BorderRadius.circular(16),
                              ),
                              child: Text(
                                'Connected',
                                style: textTheme.labelMedium?.copyWith(
                                  color: colorScheme.onPrimaryContainer,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                    const Divider(height: 1),
                    Expanded(child: _buildParticipantsContent(context, selectedRoom)),
                    _buildRoomActionBar(context),
                  ],
                ),
        ),
      ],
    );
  }
}
