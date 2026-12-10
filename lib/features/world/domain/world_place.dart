/// A named place returned by BEN's World geocoding endpoint.
final class WorldPlace {
  const WorldPlace({
    required this.name,
    required this.displayName,
    required this.latitude,
    required this.longitude,
    required this.category,
  });

  final String name;
  final String displayName;
  final double latitude;
  final double longitude;
  final String category;

  factory WorldPlace.fromJson(Map<String, dynamic> json) {
    final name = json['name']?.toString().trim() ?? '';
    final displayName = json['display_name']?.toString().trim() ?? '';
    final latitude = _number(json['lat']);
    final longitude = _number(json['lng']);
    final category = json['category']?.toString().trim() ?? 'place';
    if (name.isEmpty ||
        displayName.isEmpty ||
        latitude == null ||
        longitude == null ||
        !latitude.isFinite ||
        !longitude.isFinite ||
        latitude < -90 ||
        latitude > 90 ||
        longitude < -180 ||
        longitude > 180) {
      throw const FormatException('BEN yer arama sonucu geçersiz.');
    }
    return WorldPlace(
      name: name,
      displayName: displayName,
      latitude: latitude,
      longitude: longitude,
      category: category.isEmpty ? 'place' : category,
    );
  }
}

double? _number(Object? value) =>
    value is num ? value.toDouble() : double.tryParse(value?.toString() ?? '');
