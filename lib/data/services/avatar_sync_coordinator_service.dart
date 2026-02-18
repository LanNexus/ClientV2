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
          debugPrint('Avatars already synced, no action needed');
          break;

        case AvatarSyncStatus.push:
          debugPrint('Server has null avatar, pushing local avatar to server');
          final success = await avatarProvider.pushAvatarToServer();
          if (success) {
            debugPrint('Avatar pushed to server successfully');
          } else {
            debugPrint('Failed to push avatar to server');
          }
          break;

        case AvatarSyncStatus.conflict:
          // NOTE: Navigation disabled - avatar sync is now handled proactively
          // during server selection in server_discovery_page.dart
          debugPrint('Avatar conflict detected (navigation handled during server selection)');
          // _router.push(
          //   '/avatar-sync',
          //   extra: {
          //     'serverConfig': syncResult.serverConfig,
          //     'localConfig': syncResult.localConfig,
          //   },
          // );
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
