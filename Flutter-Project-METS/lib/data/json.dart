import 'package:flutter/foundation.dart';

/// Safe reading of the JSON that the server sends.
///
/// `json['name'] as String` crashes when a field is missing or has the wrong
/// type. These helpers throw a FormatException that names the field instead.
/// The data layer turns it into a message for the employee, and readList()
/// skips the one bad item instead of failing the whole list.
///
/// An "extension type" wraps the Map without copying it.
extension type JsonMap(Map<String, dynamic> raw) {
  Never _wrong(String key, String expected) => throw FormatException(
    '"$key" should be $expected, but it is ${raw[key] ?? 'missing'}',
  );

  String text(String key) {
    final value = raw[key];
    if (value is String) return value;
    _wrong(key, 'text');
  }

  /// Missing or null = [fallback].
  String optionalText(String key, [String fallback = '']) {
    final value = raw[key];
    if (value == null) return fallback;
    if (value is String) return value;
    _wrong(key, 'text');
  }

  String? nullableText(String key) {
    final value = raw[key];
    if (value == null || value is String) return value as String?;
    _wrong(key, 'text');
  }

  /// Accepts 12500 and 12500.0.
  int number(String key) {
    final value = raw[key];
    if (value is num) return value.round();
    _wrong(key, 'a number');
  }

  int? nullableNumber(String key) => raw[key] == null ? null : number(key);

  bool flag(String key, {bool fallback = false}) {
    final value = raw[key];
    if (value == null) return fallback;
    if (value is bool) return value;
    _wrong(key, 'true or false');
  }

  /// A moment in time, e.g. "2026-12-03T03:52:00Z", in the phone's time zone.
  DateTime time(String key) {
    final parsed = DateTime.tryParse(text(key));
    if (parsed == null) _wrong(key, 'a time like 2026-12-03T03:52:00Z');
    return parsed.toLocal();
  }

  DateTime? nullableTime(String key) => raw[key] == null ? null : time(key);

  /// A calendar date without a time, e.g. "2026-12-03".
  DateTime date(String key) {
    final parsed = DateTime.tryParse(text(key));
    if (parsed == null) _wrong(key, 'a date like 2026-12-03');
    return DateTime(parsed.year, parsed.month, parsed.day);
  }

  /// A time of day, e.g. "09:30", as minutes after midnight (570).
  int timeOfDay(String key) {
    final match = RegExp(r'^(\d{1,2}):(\d{2})$').firstMatch(text(key));
    if (match == null) _wrong(key, 'a time like 09:30');
    final hours = int.parse(match.group(1)!);
    final minutes = int.parse(match.group(2)!);
    if (hours > 23 || minutes > 59) _wrong(key, 'a time like 09:30');
    return hours * 60 + minutes;
  }

  JsonMap object(String key) {
    final value = raw[key];
    if (value is Map<String, dynamic>) return JsonMap(value);
    _wrong(key, 'an object');
  }

  JsonMap? nullableObject(String key) => raw[key] == null ? null : object(key);

  /// Missing or null = empty list.
  List<dynamic> list(String key) {
    final value = raw[key];
    if (value == null) return const [];
    if (value is List) return value;
    _wrong(key, 'a list');
  }

  /// {"PF": 1800, "Professional tax": 200}, keeping the order.
  Map<String, int> amounts(String key) {
    final result = <String, int>{};
    for (final MapEntry(key: name, :value) in object(key).raw.entries) {
      if (value is! num) throw FormatException('"$name" should be a number');
      result[name] = value.round();
    }
    return result;
  }

  /// One of a fixed list of values, e.g. "pending" -> VisitStatus.pending.
  T choice<T extends Enum>(String key, List<T> values) {
    final value = text(key).toLowerCase();
    for (final v in values) {
      if (v.name == value) return v;
    }
    _wrong(key, 'one of ${values.map((v) => v.name).join(', ')}');
  }
}

/// The whole answer must be a JSON object.
JsonMap asObject(Object? json) {
  if (json is Map<String, dynamic>) return JsonMap(json);
  throw const FormatException('Expected a JSON object');
}

/// Reads a list, skipping the items that can't be read, so one bad record
/// doesn't hide all the others. Skipped items are printed in the debug log.
List<T> readList<T>(Object? json, T Function(JsonMap item) read) {
  if (json is! List) throw const FormatException('Expected a JSON list');
  final result = <T>[];
  for (final item in json) {
    try {
      result.add(read(asObject(item)));
    } on FormatException catch (e) {
      debugPrint('Skipped one item from the server: ${e.message}');
    }
  }
  return result;
}
