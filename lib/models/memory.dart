import 'dart:io';

import 'package:latlong2/latlong.dart';

enum MemoryType {
  photo,
  text,
  video,
  music,
  location,
}

class Memory {
  final String id;
  final int? ownerId;
  final String? ownerUsername;
  final String? ownerAvatarUrl;
  final MemoryType type;

  final File? photo;
  final String? text;
  final String? video;
  final String? music;
  final String? mediaUrl;

  final double? latitude;
  final double? longitude;
  final double? locationAccuracy;
  final DateTime? locationCapturedAt;

  final String? title;
  final String? description;
  final List<String> tags;
  final String privacy;
  /// 'memory' = kalıcı anı, 'story' = 24 saatlik paylaşım.
  final String postType;
  final DateTime? expiresAt;
  final String textCardStyle;
  /// 'post' is shared map/feed content; 'journal' is a private long-form entry.
  final String entryFormat;

  final bool isFavorite;
  final bool isPinned;
  final int likesCount;
  final int commentsCount;
  final int savesCount;

  final List<String> collectionIds;

  final DateTime createdAt;
  final DateTime updatedAt;

  const Memory({
    required this.id,
    this.ownerId,
    this.ownerUsername,
    this.ownerAvatarUrl,
    required this.type,
    this.photo,
    this.text,
    this.video,
    this.music,
    this.mediaUrl,
    this.latitude,
    this.longitude,
    this.locationAccuracy,
    this.locationCapturedAt,
    this.title,
    this.description,
    this.tags = const [],
    this.privacy = 'public',
    this.postType = 'memory',
    this.expiresAt,
    this.textCardStyle = 'paper',
    this.entryFormat = 'post',
    this.isFavorite = false,
    this.isPinned = false,
    this.likesCount = 0,
    this.commentsCount = 0,
    this.savesCount = 0,
    this.collectionIds = const [],
    required this.createdAt,
    DateTime? updatedAt,
  }) : updatedAt = updatedAt ?? createdAt;

  factory Memory.photo({
    required File photo,
    LatLng? location,
    double? locationAccuracy,
    DateTime? locationCapturedAt,
    String? title,
    String? description,
    List<String> tags = const [],
    String privacy = 'public',
    String postType = 'memory',
    DateTime? expiresAt,
  }) {
    final now = DateTime.now();

    return Memory(
      id: now.microsecondsSinceEpoch.toString(),
      type: MemoryType.photo,
      photo: photo,
      latitude: location?.latitude,
      longitude: location?.longitude,
      locationAccuracy: locationAccuracy,
      title: title,
      description: description,
      tags: List.unmodifiable(tags),
      privacy: privacy,
      postType: postType,
      expiresAt: expiresAt,
      createdAt: now,
      updatedAt: now,
    );
  }

  factory Memory.text({
    required String text,
    LatLng? location,
    double? locationAccuracy,
    String? title,
    String? description,
    List<String> tags = const [],
    String privacy = 'public',
    String postType = 'memory',
    DateTime? expiresAt,
    String textCardStyle = 'paper',
    String entryFormat = 'post',
  }) {
    final now = DateTime.now();

    return Memory(
      id: now.microsecondsSinceEpoch.toString(),
      type: MemoryType.text,
      text: text,
      latitude: location?.latitude,
      longitude: location?.longitude,
      locationAccuracy: locationAccuracy,
      title: title,
      description: description,
      tags: List.unmodifiable(tags),
      privacy: privacy,
      postType: postType,
      expiresAt: expiresAt,
      textCardStyle: textCardStyle,
      entryFormat: entryFormat,
      createdAt: now,
      updatedAt: now,
    );
  }

  factory Memory.video({
    required File video,
    LatLng? location,
    double? locationAccuracy,
    String? title,
    String? description,
    List<String> tags = const [],
    String privacy = 'public',
    String postType = 'memory',
    DateTime? expiresAt,
  }) {
    final now = DateTime.now();

    return Memory(
      id: now.microsecondsSinceEpoch.toString(),
      type: MemoryType.video,
      video: video.path,
      latitude: location?.latitude,
      longitude: location?.longitude,
      locationAccuracy: locationAccuracy,
      title: title,
      description: description,
      tags: List.unmodifiable(tags),
      privacy: privacy,
      postType: postType,
      expiresAt: expiresAt,
      createdAt: now,
      updatedAt: now,
    );
  }

  factory Memory.music({required String music, LatLng? location, double? locationAccuracy, String? title, String? description, List<String> tags = const [], String privacy = 'public', String postType = 'memory', DateTime? expiresAt}) {
    final now = DateTime.now();
    return Memory(id: now.microsecondsSinceEpoch.toString(), type: MemoryType.music, music: music, latitude: location?.latitude, longitude: location?.longitude, locationAccuracy: locationAccuracy, title: title, description: description, tags: List.unmodifiable(tags), privacy: privacy, postType: postType, expiresAt: expiresAt, createdAt: now, updatedAt: now);
  }

  factory Memory.location({
    required double latitude,
    required double longitude,
    double? locationAccuracy,
    String? title,
    String? description,
    List<String> tags = const [],
    String privacy = 'public',
    String postType = 'memory',
    DateTime? expiresAt,
  }) {
    final now = DateTime.now();

    return Memory(
      id: now.microsecondsSinceEpoch.toString(),
      type: MemoryType.location,
      latitude: latitude,
      longitude: longitude,
      locationAccuracy: locationAccuracy,
      title: title,
      description: description,
      tags: List.unmodifiable(tags),
      privacy: privacy,
      postType: postType,
      expiresAt: expiresAt,
      createdAt: now,
      updatedAt: now,
    );
  }

  Memory copyWith({
    String? id,
    int? ownerId,
    String? ownerUsername,
    String? ownerAvatarUrl,
    MemoryType? type,
    File? photo,
    String? text,
    String? video,
    String? music,
    String? mediaUrl,
    double? latitude,
    double? longitude,
    double? locationAccuracy,
    DateTime? locationCapturedAt,
    String? title,
    String? description,
    List<String>? tags,
    String? privacy,
    String? postType,
    DateTime? expiresAt,
    String? textCardStyle,
    String? entryFormat,
    bool? isFavorite,
    bool? isPinned,
    int? likesCount,
    int? commentsCount,
    int? savesCount,
    List<String>? collectionIds,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return Memory(
      id: id ?? this.id,
      ownerId: ownerId ?? this.ownerId,
      ownerUsername: ownerUsername ?? this.ownerUsername,
      ownerAvatarUrl: ownerAvatarUrl ?? this.ownerAvatarUrl,
      type: type ?? this.type,
      photo: photo ?? this.photo,
      text: text ?? this.text,
      video: video ?? this.video,
      music: music ?? this.music,
      mediaUrl: mediaUrl ?? this.mediaUrl,
      latitude: latitude ?? this.latitude,
      longitude: longitude ?? this.longitude,
      locationAccuracy: locationAccuracy ?? this.locationAccuracy,
      locationCapturedAt: locationCapturedAt ?? this.locationCapturedAt,
      title: title ?? this.title,
      description: description ?? this.description,
      tags: List.unmodifiable(
        tags ?? this.tags,
      ),
      privacy: privacy ?? this.privacy,
      postType: postType ?? this.postType,
      expiresAt: expiresAt ?? this.expiresAt,
      textCardStyle: textCardStyle ?? this.textCardStyle,
      entryFormat: entryFormat ?? this.entryFormat,
      isFavorite:
          isFavorite ?? this.isFavorite,
      isPinned:
          isPinned ?? this.isPinned,
      likesCount: likesCount ?? this.likesCount,
      commentsCount: commentsCount ?? this.commentsCount,
      savesCount: savesCount ?? this.savesCount,
      collectionIds: List.unmodifiable(
        collectionIds ?? this.collectionIds,
      ),
      createdAt:
          createdAt ?? this.createdAt,
      updatedAt:
          updatedAt ?? DateTime.now(),
    );
  }

  bool get isStory => postType == 'story';

  bool get isJournalEntry => entryFormat == 'journal';

  bool get isExpired => isStory && expiresAt != null && DateTime.now().isAfter(expiresAt!);

  bool get hasLocation =>
      latitude != null &&
      longitude != null;

  bool get hasPhoto =>
      photo != null;

  bool get hasText =>
      text != null &&
      text!.trim().isNotEmpty;

  bool get hasVideo =>
      video != null &&
      video!.trim().isNotEmpty;

  bool get hasMusic =>
      music != null &&
      music!.trim().isNotEmpty;

  bool get hasTitle =>
      title != null &&
      title!.trim().isNotEmpty;

  bool get hasDescription =>
      description != null &&
      description!.trim().isNotEmpty;

  bool get hasTags =>
      tags.isNotEmpty;

  bool belongsToCollection(
    String collectionId,
  ) {
    return collectionIds.contains(
      collectionId,
    );
  }
}