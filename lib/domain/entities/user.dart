class User {
  final int id;
  final String name;
  final String email;
  final String machineId;
  final Map<String, dynamic>? avatarConfig;
  final String? avatarSvg;
  final bool isAdmin;
  final String? sipUsername;
  final String? sipPassword;
  final String? voipSyncedAt;
  final String? voipSyncStatus;
  final String? voipSyncError;
  final String? emailVerifiedAt;
  final String? twoFactorConfirmedAt;
  final String createdAt;
  final String updatedAt;
  final String role;
  final String? themeMode;

  const User({
    required this.id,
    required this.name,
    required this.email,
    required this.machineId,
    this.avatarConfig,
    this.avatarSvg,
    required this.isAdmin,
    this.sipUsername,
    this.sipPassword,
    this.voipSyncedAt,
    this.voipSyncStatus,
    this.voipSyncError,
    this.emailVerifiedAt,
    this.twoFactorConfirmedAt,
    required this.createdAt,
    required this.updatedAt,
    this.role = 'user',
    this.themeMode,
  });

  /// Check if user has valid SIP credentials
  bool get hasSipCredentials {
    return sipUsername != null && sipUsername!.isNotEmpty && sipPassword != null && sipPassword!.isNotEmpty;
  }

  /// Create a partial SipConfiguration with user credentials
  /// This only fills in the user-specific fields (username, password, displayName)
  /// Server configuration must be added separately
  Map<String, String> toSipCredentials() {
    return {'username': sipUsername ?? '', 'password': sipPassword ?? '', 'displayName': name};
  }

  factory User.fromJson(Map<String, dynamic> json) {
    return User(
      id: json['id'] as int,
      name: (json['displayName'] ?? json['name']) as String? ?? '',
      email: json['email'] as String? ?? '',
      machineId: json['machine_id'] as String? ?? '',
      avatarConfig: (json['avatarOptions'] ?? json['avatar_config']) as Map<String, dynamic>?,
      avatarSvg: json['avatar_svg'] as String?,
      isAdmin: json['role'] == 'admin' || (json['is_admin'] as bool? ?? false),
      role: json['role'] as String? ?? 'user',
      themeMode: json['themeMode'] as String?,
      sipUsername: json['sip_username'] as String?,
      sipPassword: json['sip_password'] as String?,
      voipSyncedAt: json['voip_synced_at'] as String?,
      voipSyncStatus: json['voip_sync_status'] as String?,
      voipSyncError: json['voip_sync_error'] as String?,
      emailVerifiedAt: json['email_verified_at'] as String?,
      twoFactorConfirmedAt: json['two_factor_confirmed_at'] as String?,
      createdAt: (json['createdAt'] ?? json['created_at'])?.toString() ?? '',
      updatedAt: (json['updatedAt'] ?? json['updated_at'])?.toString() ?? '',
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'role': role,
      'themeMode': themeMode,
      'name': name,
      'email': email,
      'machine_id': machineId,
      'avatar_config': avatarConfig,
      'avatar_svg': avatarSvg,
      'is_admin': isAdmin,
      'sip_username': sipUsername,
      'sip_password': sipPassword,
      'voip_synced_at': voipSyncedAt,
      'voip_sync_status': voipSyncStatus,
      'voip_sync_error': voipSyncError,
      'email_verified_at': emailVerifiedAt,
      'two_factor_confirmed_at': twoFactorConfirmedAt,
      'created_at': createdAt,
      'updated_at': updatedAt,
    };
  }

  User copyWith({
    int? id,
    String? name,
    String? email,
    String? machineId,
    Map<String, dynamic>? avatarConfig,
    String? avatarSvg,
    bool? isAdmin,
    String? sipUsername,
    String? sipPassword,
    String? voipSyncedAt,
    String? voipSyncStatus,
    String? voipSyncError,
    String? emailVerifiedAt,
    String? twoFactorConfirmedAt,
    String? createdAt,
    String? updatedAt,
  }) {
    return User(
      id: id ?? this.id,
      name: name ?? this.name,
      email: email ?? this.email,
      machineId: machineId ?? this.machineId,
      avatarConfig: avatarConfig ?? this.avatarConfig,
      avatarSvg: avatarSvg ?? this.avatarSvg,
      isAdmin: isAdmin ?? this.isAdmin,
      sipUsername: sipUsername ?? this.sipUsername,
      sipPassword: sipPassword ?? this.sipPassword,
      voipSyncedAt: voipSyncedAt ?? this.voipSyncedAt,
      voipSyncStatus: voipSyncStatus ?? this.voipSyncStatus,
      voipSyncError: voipSyncError ?? this.voipSyncError,
      emailVerifiedAt: emailVerifiedAt ?? this.emailVerifiedAt,
      twoFactorConfirmedAt: twoFactorConfirmedAt ?? this.twoFactorConfirmedAt,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      role: role,
      themeMode: themeMode,
    );
  }
}
