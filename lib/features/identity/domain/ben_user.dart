/// Authenticated BEN identity shared across the platform.
class BenUser {
  final int id;
  final String username;
  final String email;
  final int xp;
  final int coins;
  final String bio;
  final String avatarUrl;
  final String bioFont;
  final int bioColor;

  const BenUser({
    required this.id,
    required this.username,
    required this.email,
    this.xp = 0,
    this.coins = 0,
    this.bio = '',
    this.avatarUrl = '',
    this.bioFont = 'default',
    this.bioColor = 0xFFB9F7FF,
  });

  factory BenUser.fromJson(Map<String, dynamic> json) => BenUser(
        id: int.tryParse('${json['id']}') ?? 0,
        username: '${json['username'] ?? ''}',
        email: '${json['email'] ?? ''}',
        xp: int.tryParse('${json['xp'] ?? 0}') ?? 0,
        coins: int.tryParse('${json['coins'] ?? 0}') ?? 0,
        bio: '${json['bio'] ?? ''}',
        avatarUrl: '${json['avatar_url'] ?? ''}',
        bioFont: '${json['bio_font'] ?? 'default'}',
        bioColor: int.tryParse('${json['bio_color'] ?? 0xFFB9F7FF}') ??
            0xFFB9F7FF,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'username': username,
        'email': email,
        'xp': xp,
        'coins': coins,
        'bio': bio,
        'avatar_url': avatarUrl,
        'bio_font': bioFont,
        'bio_color': bioColor,
      };
}
