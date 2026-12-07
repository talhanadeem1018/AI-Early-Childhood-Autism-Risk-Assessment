/// Account profile for the signed-in parent or guardian.
///
/// Caregiver relationship is profile information only.
/// Avatar selections are stored in the backend.
class ParentProfile {
  const ParentProfile({
    required this.id,
    required this.email,
    this.fullName = '',
    this.phone = '',
    this.relationship = '',
    this.relationshipOther = '',
    this.avatarId = 'bear',
    this.localPhotoPath,
  });

  final String id;
  final String email;
  final String fullName;
  final String phone;
  final String relationship;
  final String relationshipOther;
  final String avatarId;
  final String? localPhotoPath;

  String get avatarAssetPath => 'assets/avatars/$avatarId.png';

  ParentProfile copyWith({
    String? fullName,
    String? phone,
    String? relationship,
    String? relationshipOther,
    String? avatarId,
    String? localPhotoPath,
    bool clearLocalPhoto = false,
  }) {
    return ParentProfile(
      id: id,
      email: email,
      fullName: fullName ?? this.fullName,
      phone: phone ?? this.phone,
      relationship: relationship ?? this.relationship,
      relationshipOther: relationshipOther ?? this.relationshipOther,
      avatarId: avatarId ?? this.avatarId,
      localPhotoPath: clearLocalPhoto
          ? null
          : (localPhotoPath ?? this.localPhotoPath),
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'email': email,
    'full_name': fullName,
    'phone': phone,
    'relationship': relationship,
    'relationship_other': relationshipOther,
    'avatar_id': avatarId,
  };

  factory ParentProfile.fromJson(Map<String, dynamic> json) {
    final localRaw = (json['local_photo_path'] as String?)?.trim();

    const validAvatars = {
      'bear',
      'deer',
      'elephant',
      'fox',
      'giraffe',
      'koala',
      'lion',
      'monkey',
      'owl',
      'panda',
      'penguin',
    };

    final avatar = (json['avatar_id'] ?? '').toString();

    return ParentProfile(
      id: (json['id'] ?? '').toString(),
      email: (json['email'] ?? '').toString(),
      fullName: (json['full_name'] ?? '').toString(),
      phone: (json['phone'] ?? '').toString(),
      relationship: (json['relationship'] ?? '').toString(),
      relationshipOther: (json['relationship_other'] ?? '').toString(),
      avatarId: validAvatars.contains(avatar) ? avatar : 'bear',
      localPhotoPath: (localRaw == null || localRaw.isEmpty) ? null : localRaw,
    );
  }
}
