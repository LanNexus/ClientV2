class PhonebookContact {
  final int id;
  final String name;
  final String sipUsername;
  final String? avatarUrl;

  const PhonebookContact({required this.id, required this.name, required this.sipUsername, this.avatarUrl});

  factory PhonebookContact.fromJson(Map<String, dynamic> json) {
    return PhonebookContact(
      id: (json['id'] is num) ? (json['id'] as num).toInt() : int.parse(json['id'].toString()),
      name: (json['name'] ?? '').toString(),
      sipUsername: (json['sip_username'] ?? '').toString(),
      avatarUrl: (json['avatar_url'] as String?)?.trim().isEmpty == true ? null : (json['avatar_url'] as String?),
    );
  }
}
