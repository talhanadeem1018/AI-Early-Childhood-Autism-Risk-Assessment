class ChildProfile {
  const ChildProfile({
    required this.id,
    required this.childName,
    required this.dateOfBirth,
    this.gender = 'prefer_not_to_say',
    this.relationship = 'parent',
    this.relationshipOther = '',
    this.phone = '',
    this.avatarId = 'panda',
    this.localPhotoPath,
    this.createdAt,
    this.isPendingSync = false,
  });

  final String id;
  final String childName;
  final DateTime dateOfBirth;
  final String gender;
  final String relationship;
  final String relationshipOther;
  final String phone;
  final String avatarId;
  final String? localPhotoPath;
  final DateTime? createdAt;
  final bool isPendingSync;

  static const validAvatars = {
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

  String get avatarAssetPath => 'assets/avatars/$avatarId.png';

  ChildProfile copyWith({
    String? id,
    String? childName,
    DateTime? dateOfBirth,
    String? gender,
    String? relationship,
    String? relationshipOther,
    String? phone,
    String? avatarId,
    String? localPhotoPath,
    bool clearLocalPhoto = false,
    bool? isPendingSync,
  }) {
    return ChildProfile(
      id: id ?? this.id,
      childName: childName ?? this.childName,
      dateOfBirth: dateOfBirth ?? this.dateOfBirth,
      gender: gender ?? this.gender,
      relationship: relationship ?? this.relationship,
      relationshipOther: relationshipOther ?? this.relationshipOther,
      phone: phone ?? this.phone,
      avatarId: avatarId ?? this.avatarId,
      localPhotoPath: clearLocalPhoto
          ? null
          : (localPhotoPath ?? this.localPhotoPath),
      createdAt: createdAt,
      isPendingSync: isPendingSync ?? this.isPendingSync,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'child_name': childName,
    'date_of_birth':
        '${dateOfBirth.year.toString().padLeft(4, '0')}-${dateOfBirth.month.toString().padLeft(2, '0')}-${dateOfBirth.day.toString().padLeft(2, '0')}',
    'gender': gender,
    'relationship': relationship,
    'relationship_other': relationshipOther,
    'phone': phone,
    'avatar_id': avatarId,
    'local_photo_path': localPhotoPath,
    'created_at': createdAt?.toIso8601String(),
    'is_pending_sync': isPendingSync,
  };

  factory ChildProfile.fromJson(Map<String, dynamic> json) {
    final dobRaw = (json['date_of_birth'] ?? '').toString();
    final parsedDob = DateTime.tryParse(dobRaw) ?? DateTime.now();
    final localRaw = (json['local_photo_path'] as String?)?.trim();

    final avatar = (json['avatar_id'] ?? '').toString();

    return ChildProfile(
      id: (json['id'] ?? '').toString(),
      childName: (json['child_name'] ?? '').toString(),
      dateOfBirth: DateTime(parsedDob.year, parsedDob.month, parsedDob.day),
      gender: (json['gender'] ?? 'prefer_not_to_say').toString(),
      relationship: (json['relationship'] ?? 'parent').toString(),
      relationshipOther: (json['relationship_other'] ?? '').toString(),
      phone: (json['phone'] ?? '').toString(),
      avatarId: validAvatars.contains(avatar) ? avatar : 'panda',
      localPhotoPath: (localRaw == null || localRaw.isEmpty) ? null : localRaw,
      createdAt: json['created_at'] != null
          ? DateTime.tryParse(json['created_at'].toString())
          : null,
      isPendingSync: json['is_pending_sync'] == true,
    );
  }
}
