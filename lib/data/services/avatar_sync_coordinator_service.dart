import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:go_router/go_router.dart';
import 'auth_service.dart';
import '../../presentation/providers/avatar_config_provider.dart';

/// Coordinates avatar synchronization when user data becomes available
class AvatarSyncCoordinatorService {
  final AuthService _authService;
  final GoRouter _router;
  StreamSubscription<dynamic>? _userSubscription;
  bool _isHandlingConflict = false;

  AvatarSyncCoordinatorService({required AuthService authService, required GoRouter router})
    : _authService = authService,
      _router = router;

  /// Start listening to user changes and check avatar sync when user data arrives
  void startListening() {
    _userSubscription = _authService.userStream.listen((user) async {
      if (user != null) {
        debugPrint('User data received, checking avatar sync...');
        await _checkAndSyncAvatar();
      }
    }, cancelOnError: false);
  }

  Future<void> _checkAndSyncAvatar() async {
    try {
      final avatarProvider = AvatarConfigProvider();
      final syncResult = await avatarProvider.checkAvatarSync();

      if (syncResult == null) {
        debugPrint('Avatar sync check failed or no server connection');
        return;
      }

      switch (syncResult.status) {
        case AvatarSyncStatus.synced:
          _isHandlingConflict = false;
          debugPrint('Avatars already synced, no action needed');
          break;

        case AvatarSyncStatus.push:
          _isHandlingConflict = false;
          debugPrint('Server has null avatar, pushing local avatar to server');
          final success = await avatarProvider.pushAvatarToServer();
          if (success) {
            debugPrint('Avatar pushed to server successfully');
          } else {
            debugPrint('Failed to push avatar to server');
          }
          break;

        case AvatarSyncStatus.conflict:
          if (_isHandlingConflict) {
            debugPrint('Avatar conflict already being handled, skipping duplicate navigation');
            break;
          }

          _isHandlingConflict = true;
          debugPrint('Avatar conflict detected, navigating to avatar sync page');
          _router.push(
            '/avatar-sync',
            extra: {
              'localAvatarUrl': syncResult.localAvatarUrl ?? avatarProvider.getLocalAvatarUrl(),
              'serverAvatarUrl': syncResult.serverAvatarUrl,
            },
          );
          break;
      }
    } catch (e) {
      debugPrint('Error during avatar sync check: $e');
    }
  }

  void dispose() {
    _userSubscription?.cancel();
  }
}
