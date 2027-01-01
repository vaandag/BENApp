import '../../../core/network/api_client.dart';
import '../domain/world_location.dart';
import '../domain/world_place.dart';
import '../domain/world_place_search_repository_contract.dart';
import '../domain/world_repository_contract.dart';
import '../domain/world_discovery_repository_contract.dart';
import '../domain/world_map_ads_repository_contract.dart';
import '../domain/world_map_featured_places_repository_contract.dart';
import '../domain/world_map_events_repository_contract.dart';

/// BEN API adapter for World region and regional-room operations.
final class ApiWorldRepository implements WorldRepositoryContract, WorldDiscoveryRepositoryContract, WorldPlaceSearchRepositoryContract, WorldMapAdsRepositoryContract, WorldMapFeaturedPlacesRepositoryContract, WorldMapEventsRepositoryContract {
  const ApiWorldRepository(this._api);

  final ApiClient _api;

  @override
  Future<WorldRegion> resolveRegion(
    double latitude,
    double longitude,
  ) async {
    _validateCoordinates(latitude, longitude);
    final result = _asMap(
      await _api.get(
        'regions/resolve',
        query: _coordinateQuery(latitude, longitude),
      ),
    );
    return WorldRegion.fromJson(result);
  }

  @override
  Future<List<WorldPlace>> searchPlaces(String query, {int limit = 8}) async {
    final cleanQuery = query.trim();
    if (cleanQuery.length < 3 || cleanQuery.length > 100 ||
        limit < 1 || limit > 8) {
      throw ArgumentError('Yer araması 3-100 karakter ve en fazla 8 sonuç olmalı.');
    }
    final result = _asMap(
      await _api.get('places/search', query: {
        'q': cleanQuery,
        'limit': '$limit',
      }),
    );
    final rows = result['places'];
    if (rows is! List) {
      throw const FormatException('BEN yer arama yanıtı geçersiz.');
    }
    return rows
        .whereType<Map>()
        .map((row) => WorldPlace.fromJson(Map<String, dynamic>.from(row)))
        .toList(growable: false);
  }

  @override
  Future<RegionalRoom> getOrCreateRegionalRoom(
    double latitude,
    double longitude,
  ) async {
    _validateCoordinates(latitude, longitude);
    final result = _asMap(
      await _api.get(
        'regional/rooms',
        query: _coordinateQuery(latitude, longitude),
      ),
    );
    final room = result['room'];
    if (room is! Map) {
      throw const FormatException('BEN bölgesel oda bilgisi alınamadı.');
    }
    return RegionalRoom.fromJson(Map<String, dynamic>.from(room));
  }

  @override
  Future<List<Map<String, dynamic>>> listMapAds({
    required double south,
    required double west,
    required double north,
    required double east,
  }) async {
    final result = _asMap(
      await _api.get('map/ads', query: {
        'south': south.toStringAsFixed(6),
        'west': west.toStringAsFixed(6),
        'north': north.toStringAsFixed(6),
        'east': east.toStringAsFixed(6),
        'limit': '60',
      }),
    );
    final rows = result['items'];
    if (rows is! List) {
      throw const FormatException('BEN harita reklamı yanıtı geçersiz.');
    }
    return rows.whereType<Map>()
        .map((row) => Map<String, dynamic>.from(row))
        .toList(growable: false);
  }

  @override
  Future<List<Map<String, dynamic>>> listMapFeaturedPlaces({
    required double south,
    required double west,
    required double north,
    required double east,
  }) async {
    _validateViewportBounds(south, west, north, east);
    final result = _asMap(
      await _api.get('map/featured-places', query: {
        'south': south.toStringAsFixed(6),
        'west': west.toStringAsFixed(6),
        'north': north.toStringAsFixed(6),
        'east': east.toStringAsFixed(6),
        'limit': '60',
      }),
    );
    return _asRows(result['items'], 'BEN öne çıkarılmış mekân yanıtı geçersiz.');
  }

  @override
  Future<List<Map<String, dynamic>>> listAdminFeaturedPlaces({
    int limit = 100,
  }) async {
    final bounded = limit.clamp(1, 200);
    final result = _asMap(
      await _api.get(
        'admin/map/featured-places',
        query: {'limit': '$bounded'},
      ),
    );
    return _asRows(
      result['items'],
      'Yönetim mekân listesi yanıtı geçersiz.',
    );
  }

  @override
  Future<int> createAdminFeaturedPlace({
    required String title,
    required String kind,
    required String category,
    required String address,
    required String description,
    required double latitude,
    required double longitude,
    String imageUrl = '',
    String actionLabel = '',
    String actionUrl = '',
    required DateTime endsAt,
  }) async {
    const allowedKinds = {
      'featured_place',
      'public_point',
      'event_zone',
      'editorial',
    };
    if (title.trim().isEmpty ||
        !allowedKinds.contains(kind) ||
        category.trim().isEmpty ||
        address.trim().isEmpty ||
        description.trim().length > 700 ||
        actionLabel.trim().length > 48 ||
        !latitude.isFinite ||
        !longitude.isFinite ||
        latitude < -90 ||
        latitude > 90 ||
        longitude < -180 ||
        longitude > 180 ||
        !endsAt.isAfter(DateTime.now())) {
      throw ArgumentError('Öne çıkarılmış mekân bilgileri geçersiz.');
    }

    final result = _asMap(
      await _api.post('admin/map/featured-places', body: {
        'title': title.trim(),
        'kind': kind,
        'category': category.trim(),
        'address': address.trim(),
        'description': description.trim(),
        'lat': latitude,
        'lng': longitude,
        'image_url': imageUrl.trim(),
        'action_label': actionLabel.trim(),
        'action_url': actionUrl.trim(),
        'starts_at': DateTime.now().toUtc().toIso8601String(),
        'ends_at': endsAt.toUtc().toIso8601String(),
      }),
    );
    final id = int.tryParse('${result['id'] ?? ''}');
    if (id == null || id <= 0) {
      throw const FormatException('Sunucu mekân kimliği döndürmedi.');
    }
    return id;
  }

  @override
  Future<void> setAdminFeaturedPlaceStatus(int placeId, String status) async {
    if (placeId <= 0 ||
        !const {'draft', 'active', 'paused', 'ended'}.contains(status)) {
      throw ArgumentError('Öne çıkarılmış mekân durumu geçersiz.');
    }
    await _api.post(
      'admin/map/featured-places/$placeId/status',
      body: {'status': status},
    );
  }


  @override
  Future<List<Map<String, dynamic>>> listMapWorldEvents({
    required double south,
    required double west,
    required double north,
    required double east,
    String? category,
  }) async {
    _validateViewportBounds(south, west, north, east);
    final cleanCategory = category?.trim() ?? '';
    const categories = {
      'concert',
      'festival',
      'meetup',
      'exhibition',
      'sports',
      'walking',
      'workshop',
      'community',
      'other',
    };
    if (cleanCategory.isNotEmpty && !categories.contains(cleanCategory)) {
      throw ArgumentError('BEN World etkinlik kategorisi geçersiz.');
    }
    final result = _asMap(
      await _api.get('world/events', query: {
        'south': south.toStringAsFixed(6),
        'west': west.toStringAsFixed(6),
        'north': north.toStringAsFixed(6),
        'east': east.toStringAsFixed(6),
        'limit': '120',
        if (cleanCategory.isNotEmpty) 'category': cleanCategory,
      }),
    );
    return _asRows(result['items'], 'BEN World etkinlik haritası yanıtı geçersiz.');
  }

  @override
  Future<Map<String, dynamic>> getWorldEvent(int eventId) async {
    if (eventId <= 0) throw ArgumentError('Geçerli BEN World etkinlik kimliği gerekli.');
    final result = _asMap(await _api.get('world/events/$eventId'));
    final event = result['event'];
    if (event is! Map) {
      throw const FormatException('BEN World etkinlik bilgisi geçersiz biçimde döndü.');
    }
    return Map<String, dynamic>.from(event);
  }

  @override
  Future<int> createWorldEvent({
    required String title,
    required String description,
    required String category,
    required String locationName,
    required double latitude,
    required double longitude,
    required DateTime startsAt,
    required DateTime endsAt,
    int? capacity,
  }) async {
    const categories = {
      'concert',
      'festival',
      'meetup',
      'exhibition',
      'sports',
      'walking',
      'workshop',
      'community',
      'other',
    };
    final cleanTitle = title.trim();
    final cleanDescription = description.trim();
    final cleanLocation = locationName.trim();
    final now = DateTime.now().toUtc();
    final start = startsAt.toUtc();
    final end = endsAt.toUtc();
    if (cleanTitle.runes.length < 3 ||
        cleanTitle.runes.length > 90 ||
        cleanDescription.runes.length > 2000 ||
        !categories.contains(category.trim()) ||
        cleanLocation.runes.length < 2 ||
        cleanLocation.runes.length > 160 ||
        !latitude.isFinite ||
        !longitude.isFinite ||
        latitude < -90 ||
        latitude > 90 ||
        longitude < -180 ||
        longitude > 180 ||
        !start.isAfter(now) ||
        start.isAfter(now.add(const Duration(days: 365))) ||
        !end.isAfter(start) ||
        end.difference(start) > const Duration(days: 7) ||
        (capacity != null && (capacity < 2 || capacity > 100000))) {
      throw ArgumentError('BEN World etkinlik bilgileri geçersiz.');
    }
    final result = _asMap(
      await _api.post('world/events', body: {
        'title': cleanTitle,
        'description': cleanDescription,
        'category': category.trim(),
        'location_name': cleanLocation,
        'latitude': latitude,
        'longitude': longitude,
        'starts_at': start.toIso8601String(),
        'ends_at': end.toIso8601String(),
        'capacity': capacity,
      }),
    );
    final id = int.tryParse('${result['id'] ?? ''}');
    if (id == null || id <= 0 || result['status'] != 'pending') {
      throw const FormatException('Etkinlik önerisi inceleme kaydına alınamadı.');
    }
    return id;
  }


  @override
  Future<void> editWorldEvent({
    required int eventId,
    required String title,
    required String description,
    required String category,
    required String locationName,
    required double latitude,
    required double longitude,
    required DateTime startsAt,
    required DateTime endsAt,
    int? capacity,
  }) async {
    const categories = {
      'concert',
      'festival',
      'meetup',
      'exhibition',
      'sports',
      'walking',
      'workshop',
      'community',
      'other',
    };
    final cleanTitle = title.trim();
    final cleanDescription = description.trim();
    final cleanLocation = locationName.trim();
    final now = DateTime.now().toUtc();
    final start = startsAt.toUtc();
    final end = endsAt.toUtc();
    if (eventId <= 0 ||
        cleanTitle.runes.length < 3 ||
        cleanTitle.runes.length > 90 ||
        cleanDescription.runes.length > 2000 ||
        !categories.contains(category.trim()) ||
        cleanLocation.runes.length < 2 ||
        cleanLocation.runes.length > 160 ||
        !latitude.isFinite ||
        !longitude.isFinite ||
        latitude < -90 ||
        latitude > 90 ||
        longitude < -180 ||
        longitude > 180 ||
        !start.isAfter(now) ||
        start.isAfter(now.add(const Duration(days: 365))) ||
        !end.isAfter(start) ||
        end.difference(start) > const Duration(days: 7) ||
        (capacity != null && (capacity < 2 || capacity > 100000))) {
      throw ArgumentError('BEN World etkinlik değişiklikleri geçersiz.');
    }
    final result = _asMap(
      await _api.post('world/events/$eventId/edit', body: {
        'title': cleanTitle,
        'description': cleanDescription,
        'category': category.trim(),
        'location_name': cleanLocation,
        'latitude': latitude,
        'longitude': longitude,
        'starts_at': start.toIso8601String(),
        'ends_at': end.toIso8601String(),
        'capacity': capacity,
      }),
    );
    if (result['updated'] != true || result['status'] != 'pending') {
      throw const FormatException('Etkinlik değişikliği yeniden incelemeye alınamadı.');
    }
  }

  @override
  Future<String> updateWorldEventRsvp({
    required int eventId,
    required String status,
  }) async {
    if (eventId <= 0 || !const {'going', 'interested', 'cancel'}.contains(status)) {
      throw ArgumentError('BEN World etkinlik katılım durumu geçersiz.');
    }
    final result = _asMap(
      await _api.post('world/events/$eventId/rsvp', body: {'status': status}),
    );
    final savedStatus = result['status']?.toString();
    if (savedStatus == null || savedStatus.isEmpty) {
      throw const FormatException('BEN World katılım durumu doğrulanamadı.');
    }
    return savedStatus;
  }

  @override
  Future<void> cancelWorldEvent(int eventId) async {
    if (eventId <= 0) throw ArgumentError('Geçerli BEN World etkinlik kimliği gerekli.');
    await _api.post('world/events/$eventId/cancel');
  }


  @override
  Future<List<Map<String, dynamic>>> listWorldEventChatMessages(
    int eventId, {
    int? beforeId,
    int limit = 50,
  }) async {
    if (eventId <= 0 ||
        (beforeId != null && beforeId <= 0) ||
        limit < 1 ||
        limit > 100) {
      throw ArgumentError('BEN World etkinlik sohbeti sayfalama bilgisi geçersiz.');
    }
    final result = _asMap(
      await _api.get(
        'world/events/$eventId/chat',
        query: {
          'limit': '$limit',
          if (beforeId != null) 'before_id': '$beforeId',
        },
      ),
    );
    return _asRows(
      result['items'],
      'BEN World etkinlik sohbeti yanıtı geçersiz.',
    );
  }

  @override
  Future<int> sendWorldEventChatMessage({
    required int eventId,
    required String body,
  }) async {
    final cleanBody = body.trim();
    if (eventId <= 0 || cleanBody.isEmpty || cleanBody.runes.length > 2000) {
      throw ArgumentError('Etkinlik mesajı 1-2000 karakter arasında olmalı.');
    }
    final result = _asMap(
      await _api.post(
        'world/events/$eventId/chat',
        body: {'body': cleanBody},
      ),
    );
    final id = int.tryParse('${result['id'] ?? ''}');
    if (id == null || id <= 0) {
      throw const FormatException('Etkinlik sohbeti mesaj kimliği alınamadı.');
    }
    return id;
  }

  @override
  Future<List<Map<String, dynamic>>> listAdminWorldEvents({
    String status = 'pending',
    int limit = 100,
  }) async {
    const statuses = {'pending', 'active', 'rejected', 'cancelled'};
    if (!statuses.contains(status)) {
      throw ArgumentError('BEN World etkinlik inceleme durumu geçersiz.');
    }
    final boundedLimit = limit.clamp(1, 200);
    final result = _asMap(
      await _api.get(
        'admin/world-events',
        query: {'status': status, 'limit': '$boundedLimit'},
      ),
    );
    return _asRows(
      result['items'],
      'BEN World yönetici etkinlik listesi yanıtı geçersiz.',
    );
  }

  @override
  Future<void> setAdminWorldEventStatus({
    required int eventId,
    required String status,
    String moderationNote = '',
  }) async {
    if (eventId <= 0 ||
        !const {'active', 'rejected', 'cancelled'}.contains(status) ||
        moderationNote.runes.length > 500) {
      throw ArgumentError('BEN World etkinlik moderasyon kararı geçersiz.');
    }
    await _api.post(
      'admin/world-events/$eventId/status',
      body: {
        'status': status,
        'moderation_note': moderationNote.trim(),
      },
    );
  }

  @override
  Future<Map<String, dynamic>> loadRegionFeed({
    required double latitude,
    required double longitude,
  }) async {
    _validateCoordinates(latitude, longitude);
    return _asMap(await _api.get(
      'regions/feed',
      query: _coordinateQuery(latitude, longitude),
    ));
  }

  @override
  Future<List<Map<String, dynamic>>> listSavedPlaces() async {
    final result = _asMap(await _api.get('places/saved'));
    return _asRows(result['items'], 'Kaydedilen mekânlar yanıtı geçersiz.');
  }

  @override
  Future<List<Map<String, dynamic>>> listFollowedPlaces() async {
    final result = _asMap(await _api.get('places/followed'));
    return _asRows(result['items'], 'Takip edilen mekânlar yanıtı geçersiz.');
  }

  Future<String> _saveOrFollowPlace({
    required String path,
    required String name,
    required String displayName,
    required String category,
    required double latitude,
    required double longitude,
  }) async {
    _validateCoordinates(latitude, longitude);
    final cleanName = name.trim();
    final cleanDisplayName = displayName.trim();
    final cleanCategory = category.trim();
    if (cleanName.length < 2 || cleanName.runes.length > 160 ||
        cleanDisplayName.runes.length > 500 ||
        cleanCategory.runes.length > 80) {
      throw ArgumentError('Mekân bilgileri geçersiz.');
    }
    final result = _asMap(await _api.post(path, body: {
      'name': cleanName,
      'display_name': cleanDisplayName,
      'category': cleanCategory.isEmpty ? 'place' : cleanCategory,
      'lat': latitude,
      'lng': longitude,
    }));
    final key = result['place_key']?.toString().trim() ?? '';
    if (!RegExp(r'^[a-f0-9]{32,64}
    double south,
    double west,
    double north,
    double east,
  ) {
    if (!south.isFinite ||
        !west.isFinite ||
        !north.isFinite ||
        !east.isFinite ||
        south < -90 ||
        north > 90 ||
        south >= north ||
        west < -180 ||
        west > 180 ||
        east < -180 ||
        east > 180) {
      throw ArgumentError('Harita görünüm sınırları geçersiz.');
    }
  }

  List<Map<String, dynamic>> _asRows(
    Object? value,
    String errorMessage,
  ) {
    if (value is! List) throw FormatException(errorMessage);
    return value
        .whereType<Map>()
        .map((row) => Map<String, dynamic>.from(row))
        .toList(growable: false);
  }

  Map<String, String> _coordinateQuery(double latitude, double longitude) => {
        'lat': latitude.toStringAsFixed(6),
        'lng': longitude.toStringAsFixed(6),
      };

  void _validateCoordinates(double latitude, double longitude) {
    if (!latitude.isFinite ||
        !longitude.isFinite ||
        latitude < -90 ||
        latitude > 90 ||
        longitude < -180 ||
        longitude > 180) {
      throw ArgumentError('Geçerli enlem ve boylam gerekli.');
    }
  }

  Map<String, dynamic> _asMap(dynamic value) {
    if (value is! Map) {
      throw const FormatException('BEN World sunucu yanıtı geçersiz.');
    }
    return Map<String, dynamic>.from(value);
  }
}
).hasMatch(key)) {
      throw const FormatException('Mekân kayıt kimliği döndürülmedi.');
    }
    return key;
  }

  @override
  Future<String> savePlace({
    required String name,
    required String displayName,
    required String category,
    required double latitude,
    required double longitude,
  }) => _saveOrFollowPlace(
    path: 'places/save',
    name: name,
    displayName: displayName,
    category: category,
    latitude: latitude,
    longitude: longitude,
  );

  @override
  Future<String> followPlace({
    required String name,
    required String displayName,
    required String category,
    required double latitude,
    required double longitude,
  }) => _saveOrFollowPlace(
    path: 'places/follow',
    name: name,
    displayName: displayName,
    category: category,
    latitude: latitude,
    longitude: longitude,
  );

  @override
  Future<void> removeSavedPlace(String placeKey) async {
    _validatePlaceKey(placeKey);
    await _api.delete('places/saved/$placeKey');
  }

  @override
  Future<void> unfollowPlace(String placeKey) async {
    _validatePlaceKey(placeKey);
    await _api.delete('places/followed/$placeKey');
  }

  void _validatePlaceKey(String key) {
    if (!RegExp(r'^[a-f0-9]{32,64}
    double south,
    double west,
    double north,
    double east,
  ) {
    if (!south.isFinite ||
        !west.isFinite ||
        !north.isFinite ||
        !east.isFinite ||
        south < -90 ||
        north > 90 ||
        south >= north ||
        west < -180 ||
        west > 180 ||
        east < -180 ||
        east > 180) {
      throw ArgumentError('Harita görünüm sınırları geçersiz.');
    }
  }

  List<Map<String, dynamic>> _asRows(
    Object? value,
    String errorMessage,
  ) {
    if (value is! List) throw FormatException(errorMessage);
    return value
        .whereType<Map>()
        .map((row) => Map<String, dynamic>.from(row))
        .toList(growable: false);
  }

  Map<String, String> _coordinateQuery(double latitude, double longitude) => {
        'lat': latitude.toStringAsFixed(6),
        'lng': longitude.toStringAsFixed(6),
      };

  void _validateCoordinates(double latitude, double longitude) {
    if (!latitude.isFinite ||
        !longitude.isFinite ||
        latitude < -90 ||
        latitude > 90 ||
        longitude < -180 ||
        longitude > 180) {
      throw ArgumentError('Geçerli enlem ve boylam gerekli.');
    }
  }

  Map<String, dynamic> _asMap(dynamic value) {
    if (value is! Map) {
      throw const FormatException('BEN World sunucu yanıtı geçersiz.');
    }
    return Map<String, dynamic>.from(value);
  }
}
).hasMatch(key)) {
      throw ArgumentError('Mekân kimliği geçersiz.');
    }
  }

  @override
  Future<void> followRegion({
    required String region,
    required String country,
  }) async {
    final cleanRegion = region.trim();
    final cleanCountry = country.trim().toUpperCase();
    if (cleanRegion.isEmpty || cleanRegion.runes.length > 120 ||
        !RegExp(r'^[A-Z]{2}
    double south,
    double west,
    double north,
    double east,
  ) {
    if (!south.isFinite ||
        !west.isFinite ||
        !north.isFinite ||
        !east.isFinite ||
        south < -90 ||
        north > 90 ||
        south >= north ||
        west < -180 ||
        west > 180 ||
        east < -180 ||
        east > 180) {
      throw ArgumentError('Harita görünüm sınırları geçersiz.');
    }
  }

  List<Map<String, dynamic>> _asRows(
    Object? value,
    String errorMessage,
  ) {
    if (value is! List) throw FormatException(errorMessage);
    return value
        .whereType<Map>()
        .map((row) => Map<String, dynamic>.from(row))
        .toList(growable: false);
  }

  Map<String, String> _coordinateQuery(double latitude, double longitude) => {
        'lat': latitude.toStringAsFixed(6),
        'lng': longitude.toStringAsFixed(6),
      };

  void _validateCoordinates(double latitude, double longitude) {
    if (!latitude.isFinite ||
        !longitude.isFinite ||
        latitude < -90 ||
        latitude > 90 ||
        longitude < -180 ||
        longitude > 180) {
      throw ArgumentError('Geçerli enlem ve boylam gerekli.');
    }
  }

  Map<String, dynamic> _asMap(dynamic value) {
    if (value is! Map) {
      throw const FormatException('BEN World sunucu yanıtı geçersiz.');
    }
    return Map<String, dynamic>.from(value);
  }
}
).hasMatch(cleanCountry)) {
      throw ArgumentError('Bölge bilgisi geçersiz.');
    }
    await _api.post('regions/follow', body: {
      'region': cleanRegion,
      'country': cleanCountry,
    });
  }

  @override
  Future<void> unfollowRegion({
    required String region,
    required String country,
  }) async {
    final cleanRegion = region.trim();
    final cleanCountry = country.trim().toUpperCase();
    if (cleanRegion.isEmpty || cleanRegion.runes.length > 120 ||
        !RegExp(r'^[A-Z]{2}
    double south,
    double west,
    double north,
    double east,
  ) {
    if (!south.isFinite ||
        !west.isFinite ||
        !north.isFinite ||
        !east.isFinite ||
        south < -90 ||
        north > 90 ||
        south >= north ||
        west < -180 ||
        west > 180 ||
        east < -180 ||
        east > 180) {
      throw ArgumentError('Harita görünüm sınırları geçersiz.');
    }
  }

  List<Map<String, dynamic>> _asRows(
    Object? value,
    String errorMessage,
  ) {
    if (value is! List) throw FormatException(errorMessage);
    return value
        .whereType<Map>()
        .map((row) => Map<String, dynamic>.from(row))
        .toList(growable: false);
  }

  Map<String, String> _coordinateQuery(double latitude, double longitude) => {
        'lat': latitude.toStringAsFixed(6),
        'lng': longitude.toStringAsFixed(6),
      };

  void _validateCoordinates(double latitude, double longitude) {
    if (!latitude.isFinite ||
        !longitude.isFinite ||
        latitude < -90 ||
        latitude > 90 ||
        longitude < -180 ||
        longitude > 180) {
      throw ArgumentError('Geçerli enlem ve boylam gerekli.');
    }
  }

  Map<String, dynamic> _asMap(dynamic value) {
    if (value is! Map) {
      throw const FormatException('BEN World sunucu yanıtı geçersiz.');
    }
    return Map<String, dynamic>.from(value);
  }
}
).hasMatch(cleanCountry)) {
      throw ArgumentError('Bölge bilgisi geçersiz.');
    }
    await _api.post('regions/unfollow', body: {
      'region': cleanRegion,
      'country': cleanCountry,
    });
  }

  @override
  Future<List<Map<String, dynamic>>> listFollowedRegions() async {
    final result = _asMap(await _api.get('regions/following'));
    return _asRows(result['items'], 'Takip edilen bölgeler yanıtı geçersiz.');
  }

  @override
  Future<List<Map<String, dynamic>>> listPublicCollections({int limit = 24}) async {
    final bounded = limit.clamp(1, 50);
    final result = _asMap(await _api.get(
      'collections/public',
      query: {'limit': '$bounded'},
    ));
    return _asRows(result['items'], 'Paylaşılan koleksiyon yanıtı geçersiz.');
  }

  @override
  Future<Map<String, dynamic>> getSharedCollection(String shareSlug) async {
    final slug = shareSlug.trim();
    if (!RegExp(r'^[a-f0-9]{24}
    double south,
    double west,
    double north,
    double east,
  ) {
    if (!south.isFinite ||
        !west.isFinite ||
        !north.isFinite ||
        !east.isFinite ||
        south < -90 ||
        north > 90 ||
        south >= north ||
        west < -180 ||
        west > 180 ||
        east < -180 ||
        east > 180) {
      throw ArgumentError('Harita görünüm sınırları geçersiz.');
    }
  }

  List<Map<String, dynamic>> _asRows(
    Object? value,
    String errorMessage,
  ) {
    if (value is! List) throw FormatException(errorMessage);
    return value
        .whereType<Map>()
        .map((row) => Map<String, dynamic>.from(row))
        .toList(growable: false);
  }

  Map<String, String> _coordinateQuery(double latitude, double longitude) => {
        'lat': latitude.toStringAsFixed(6),
        'lng': longitude.toStringAsFixed(6),
      };

  void _validateCoordinates(double latitude, double longitude) {
    if (!latitude.isFinite ||
        !longitude.isFinite ||
        latitude < -90 ||
        latitude > 90 ||
        longitude < -180 ||
        longitude > 180) {
      throw ArgumentError('Geçerli enlem ve boylam gerekli.');
    }
  }

  Map<String, dynamic> _asMap(dynamic value) {
    if (value is! Map) {
      throw const FormatException('BEN World sunucu yanıtı geçersiz.');
    }
    return Map<String, dynamic>.from(value);
  }
}
).hasMatch(slug)) {
      throw ArgumentError('Koleksiyon paylaşım kodu geçersiz.');
    }
    return _asMap(await _api.get('collections/share/$slug'));
  }

  @override
  Future<String?> setCollectionPublic({
    required String collectionId,
    required bool isPublic,
  }) async {
    final id = int.tryParse(collectionId);
    if (id == null || id <= 0) throw ArgumentError('Koleksiyon kimliği geçersiz.');
    final result = _asMap(await _api.post('collections/visibility', body: {
      'collection_id': id,
      'is_public': isPublic,
    }));
    if (result['is_public'] != isPublic) {
      throw const FormatException('Koleksiyon görünürlüğü kaydedilemedi.');
    }
    final slug = result['share_slug']?.toString().trim();
    return slug == null || slug.isEmpty ? null : slug;
  }

  @override
  Future<Map<String, dynamic>> getDiscoveryTasks() async {
    final result = _asMap(await _api.get('discovery/tasks'));
    return {
      'tasks': _asRows(result['tasks'], 'Keşif görevleri yanıtı geçersiz.'),
      'today': result['today']?.toString() ?? '',
    };
  }

  @override
  Future<void> trackEvent({
    required String eventName,
    String sessionId = '',
    String platform = 'unknown',
    Map<String, dynamic> properties = const {},
  }) async {
    const allowed = {
      'app_open','map_open','region_open','region_follow','memory_open',
      'memory_publish','profile_follow','place_save','place_follow',
      'collection_public','collection_open','task_complete','event_rsvp',
      'discovery_search','share_click','notification_open',
    };
    final cleanName = eventName.trim();
    if (!allowed.contains(cleanName)) {
      throw ArgumentError('Ürün ölçüm olayı desteklenmiyor.');
    }
    await _api.post('analytics/events', retrySafe: true, body: {
      'event_name': cleanName,
      'session_id': sessionId.trim(),
      'platform': platform.trim(),
      'properties': properties,
    });
  }

  @override
  Future<Map<String, dynamic>> getGrowthMetrics({int days = 30}) async {
    final bounded = days.clamp(1, 90);
    return _asMap(await _api.get(
      'admin/analytics/summary',
      query: {'days': '$bounded'},
    ));
  }

  void _validateViewportBounds(
    double south,
    double west,
    double north,
    double east,
  ) {
    if (!south.isFinite ||
        !west.isFinite ||
        !north.isFinite ||
        !east.isFinite ||
        south < -90 ||
        north > 90 ||
        south >= north ||
        west < -180 ||
        west > 180 ||
        east < -180 ||
        east > 180) {
      throw ArgumentError('Harita görünüm sınırları geçersiz.');
    }
  }

  List<Map<String, dynamic>> _asRows(
    Object? value,
    String errorMessage,
  ) {
    if (value is! List) throw FormatException(errorMessage);
    return value
        .whereType<Map>()
        .map((row) => Map<String, dynamic>.from(row))
        .toList(growable: false);
  }

  Map<String, String> _coordinateQuery(double latitude, double longitude) => {
        'lat': latitude.toStringAsFixed(6),
        'lng': longitude.toStringAsFixed(6),
      };

  void _validateCoordinates(double latitude, double longitude) {
    if (!latitude.isFinite ||
        !longitude.isFinite ||
        latitude < -90 ||
        latitude > 90 ||
        longitude < -180 ||
        longitude > 180) {
      throw ArgumentError('Geçerli enlem ve boylam gerekli.');
    }
  }

  Map<String, dynamic> _asMap(dynamic value) {
    if (value is! Map) {
      throw const FormatException('BEN World sunucu yanıtı geçersiz.');
    }
    return Map<String, dynamic>.from(value);
  }
}
