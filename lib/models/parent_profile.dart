/// Account profile for the signed-in parent or guardian.
///
/// Caregiver relationship is profile information only; it does not change the
/// account's authorization. Profile pictures are stored on-device only.
class ParentProfile {
  const ParentProfile({
    required this.id,
    required this.email,
    this.fullName = '',
    this.phone = '',
    this.relationship = '',
    this.relationshipOther = '',
    this.localPhotoPath,
  });

  final String id;
  final String email;
  final String fullName;
  final String phone;
  final String relationship;
  final String relationshipOther;
  final String? localPhotoPath;

  ParentProfile copyWith({
    String? fullName,
    String? phone,
    String? relationship,
    String? relationshipOther,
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
      localPhotoPath:
          clearLocalPhoto ? null : (localPhotoPath ?? this.localPhotoPath),
    );
  }

  factory ParentProfile.fromJson(Map<String, dynamic> json) {
    final localRaw = (json['local_photo_path'] as String?)?.trim();
    return ParentProfile(
      id: (json['id'] ?? '').toString(),
      email: (json['email'] ?? '').toString(),
      fullName: (json['full_name'] ?? '').toString(),
      phone: (json['phone'] ?? '').toString(),
      relationship: (json['relationship'] ?? '').toString(),
      relationshipOther: (json['relationship_other'] ?? '').toString(),
      localPhotoPath: (localRaw == null || localRaw.isEmpty) ? null : localRaw,
    );
  }
}
