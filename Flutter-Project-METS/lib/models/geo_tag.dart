import '../data/json.dart';

/// A GPS reading: where the phone was, and when.
class GeoTag {
  const GeoTag({
    required this.latitude,
    required this.longitude,
    required this.accuracy,
    required this.time,
    required this.place,
    required this.address,
  });

  final double latitude;
  final double longitude;
  final int accuracy; // in meters: the real position is within this distance
  final DateTime time;
  final String place; // short name, e.g. "KPHB Colony"
  final String address; // full address

  String get coordinates => formatCoordinates(latitude, longitude);

  /// 17.4933, 78.3996 -> "17.4933° N, 78.3996° E"
  static String formatCoordinates(double lat, double lng) =>
      '${lat.abs().toStringAsFixed(4)}° ${lat < 0 ? 'S' : 'N'}, '
      '${lng.abs().toStringAsFixed(4)}° ${lng < 0 ? 'W' : 'E'}';

  /// What the app sends. Times go in UTC, with a "Z" at the end.
  Map<String, dynamic> toJson() => {
    'latitude': latitude,
    'longitude': longitude,
    'accuracy_m': accuracy,
    'time': time.toUtc().toIso8601String(),
    'place': place,
    'address': address,
  };

  factory GeoTag.fromJson(JsonMap json) {
    double coordinate(String key) {
      final value = json.raw[key];
      if (value is num) return value.toDouble();
      throw FormatException('"$key" should be a number');
    }

    final latitude = coordinate('latitude');
    final longitude = coordinate('longitude');
    final coordinates = formatCoordinates(latitude, longitude);
    return GeoTag(
      latitude: latitude,
      longitude: longitude,
      accuracy: json.number('accuracy_m'),
      time: json.time('time'),
      place: json.optionalText('place', coordinates),
      address: json.optionalText('address', coordinates),
    );
  }
}
