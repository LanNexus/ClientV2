import 'package:shared_preferences/shared_preferences.dart';
import 'auth_service.dart';

/// Local profile is authoritative; only profile fields are sent to the server.
class UserSyncService {
  final AuthService _authService = AuthService();

  Future<bool> checkUsernameNeedsSync() async {
    if (!_authService.isDesktopSession) return false;
    final prefs = await SharedPreferences.getInstance();
    final local = prefs.getString('user_name');
    return local != null && local.isNotEmpty && local != _authService.currentUser?.name;
  }

  Future<bool> pushUsernameToServer() async {
    final prefs = await SharedPreferences.getInstance();
    return updateUserData(name: prefs.getString('user_name'));
  }

  Future<bool> updateUserData({String? name, Map<String, dynamic>? avatarConfig}) async {
    if (!_authService.isDesktopSession || (name == null && avatarConfig == null)) return false;
    try {
      await _authService.updateProfile(displayName: name, avatarOptions: avatarConfig);
      return true;
    } catch (_) {
      return false;
    }
  }
}
