class MemoryCollection {
  final String id;
  final String name;
  final String? description;
  final String? coverMemoryId;
  final DateTime createdAt;
  final DateTime updatedAt;
  final bool isFavorite;
  final bool isPublic;
  final String? shareSlug;
  final int itemCount;
  final String? legacyId;

  const MemoryCollection({
    required this.id,
    required this.name,
    this.description,
    this.coverMemoryId,
    required this.createdAt,
    required this.updatedAt,
    this.isFavorite = false,
    this.isPublic = false,
    this.shareSlug,
    this.itemCount = 0,
    this.legacyId,
  });

  MemoryCollection copyWith({
    String? id,
    String? name,
    String? description,
    bool clearDescription = false,
    String? coverMemoryId,
    DateTime? createdAt,
    DateTime? updatedAt,
    bool? isFavorite,
    bool? isPublic,
    String? shareSlug,
    bool clearShareSlug = false,
    int? itemCount,
    String? legacyId,
  }) {
    return MemoryCollection(
      id: id ?? this.id,
      name: name ?? this.name,
      description: clearDescription ? null : (description ?? this.description),
      coverMemoryId: coverMemoryId ?? this.coverMemoryId,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? DateTime.now(),
      isFavorite: isFavorite ?? this.isFavorite,
      isPublic: isPublic ?? this.isPublic,
      shareSlug: clearShareSlug ? null : (shareSlug ?? this.shareSlug),
      itemCount: itemCount ?? this.itemCount,
      legacyId: legacyId ?? this.legacyId,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'name': name,
      'description': description,
      'coverMemoryId': coverMemoryId,
      'createdAt': createdAt.toIso8601String(),
      'updatedAt': updatedAt.toIso8601String(),
      'isFavorite': isFavorite,
      'isPublic': isPublic,
      'shareSlug': shareSlug,
      'itemCount': itemCount,
      'legacyId': legacyId,
    };
  }

  factory MemoryCollection.fromJson(Map<String, dynamic> json) {
    final now = DateTime.now();
    final id = json['id']?.toString().trim() ?? '';
    if (id.isEmpty) throw const FormatException('Koleksiyon kimliği eksik.');
    final rawFavorite = json['isFavorite'] ?? json['is_favorite'];
    final rawPublic = json['isPublic'] ?? json['is_public'];
    final rawCount = json['itemCount'] ?? json['item_count'] ?? 0;

    return MemoryCollection(
      id: id,
      name: (json['name'] ?? '').toString(),
      description: (json['description'] as String?)?.trim().isEmpty == true
          ? null
          : json['description'] as String?,
      coverMemoryId: (json['coverMemoryId'] ?? json['cover_memory_id'])?.toString(),
      createdAt: DateTime.tryParse(
            (json['createdAt'] ?? json['created_at'] ?? '').toString(),
          ) ??
          now,
      updatedAt: DateTime.tryParse(
            (json['updatedAt'] ?? json['updated_at'] ?? '').toString(),
          ) ??
          now,
      isFavorite: rawFavorite == true || rawFavorite == 1 || rawFavorite == '1',
      isPublic: rawPublic == true || rawPublic == 1 || rawPublic == '1',
      shareSlug: (json['shareSlug'] ?? json['share_slug'])?.toString(),
      itemCount: rawCount is num ? rawCount.toInt() : int.tryParse('$rawCount') ?? 0,
      legacyId: (json['legacyId'] ?? json['legacy_id'])?.toString(),
    );
  }

  factory MemoryCollection.create({
    required String name,
    String? description,
  }) {
    final now = DateTime.now();
    return MemoryCollection(
      id: now.microsecondsSinceEpoch.toString(),
      name: name.trim(),
      description: description?.trim(),
      createdAt: now,
      updatedAt: now,
    );
  }
}
