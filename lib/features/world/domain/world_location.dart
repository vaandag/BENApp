/// A normalized geographic label returned by the BEN World API.
final class WorldRegion {
  const WorldRegion({
    required this.region,
    required this.country,
    required this.latitude,
    required this.longitude,
  });

  final String region;
  final String country;
  final double latitude;
  final double longitude;

  factory WorldRegion.fromJson(Map<String, dynamic> json) {
    final region = json['region']?.toString().trim() ?? '';
    final country = json['country']?.toString().trim().toUpperCase() ?? '';
    final latitude = _number(json['lat']);
    final longitude = _number(json['lng']);
    if (region.isEmpty ||
        !RegExp(r'^[A-Z]{2}$').hasMatch(country) ||
        latitude == null ||
        longitude == null) {
      throw const FormatException('BEN World bölge yanıtı geçersiz.');
    }
    return WorldRegion(
      region: region,
      country: country,
      latitude: latitude,
      longitude: longitude,
    );
  }
}

/// Persistent regional room identity used by BEN Connect regional spaces.
final class RegionalRoom {
  const RegionalRoom({
    required this.id,
    required this.slug,
    required this.name,
    required this.country,
  });

  final int id;
  final String slug;
  final String name;
  final String country;

  factory RegionalRoom.fromJson(Map<String, dynamic> json) {
    final id = _integer(json['id']);
    final slug = json['slug']?.toString().trim() ?? '';
    final name = json['name']?.toString().trim() ?? '';
    final country = json['country']?.toString().trim().toUpperCase() ?? '';
    if (id == null ||
        id <= 0 ||
        slug.isEmpty ||
        name.isEmpty ||
        !RegExp(r'^[A-Z]{2}$').hasMatch(country)) {
      throw const FormatException('BEN World bölgesel oda yanıtı geçersiz.');
    }
    return RegionalRoom(id: id, slug: slug, name: name, country: country);
  }
}

double? _number(Object? value) =>
    value is num ? value.toDouble() : double.tryParse(value?.toString() ?? '');

int? _integer(Object? value) =>
    value is num ? value.toInt() : int.tryParse(value?.toString() ?? '');
