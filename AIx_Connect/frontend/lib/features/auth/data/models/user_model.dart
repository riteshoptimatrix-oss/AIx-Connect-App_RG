class UserModel {
  const UserModel({
    required this.id,
    required this.fullName,
    required this.email,
    this.username = '',
    this.headline = '',
    this.company = '',
    this.avatarUrl = '',
    required this.isActive,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String fullName;
  final String email;
  final String username;
  final String headline;
  final String company;
  final String avatarUrl;
  final bool isActive;
  final DateTime createdAt;
  final DateTime updatedAt;

  factory UserModel.fromJson(Map<String, dynamic> json) {
    return UserModel(
      id: json['id'] as String,
      fullName: json['full_name'] as String,
      email: json['email'] as String,
      username: (json['username'] ?? '').toString(),
      headline: (json['headline'] ?? '').toString(),
      company: (json['company'] ?? '').toString(),
      avatarUrl: (json['avatar_url'] ?? '').toString(),
      isActive: json['is_active'] as bool? ?? true,
      createdAt: DateTime.parse(json['created_at'] as String),
      updatedAt: DateTime.parse(json['updated_at'] as String),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'full_name': fullName,
      'email': email,
      'username': username,
      'headline': headline,
      'company': company,
      'avatar_url': avatarUrl,
      'is_active': isActive,
      'created_at': createdAt.toIso8601String(),
      'updated_at': updatedAt.toIso8601String(),
    };
  }
}
