import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';

import '../face_check.dart';
import 'api.dart';

class FieldPosition {
  const FieldPosition(this.latitude, this.longitude, this.accuracy, this.at);

  factory FieldPosition.fromDevice(Position position) => FieldPosition(
    position.latitude,
    position.longitude,
    position.accuracy,
    position.timestamp.toLocal(),
  );

  /// The server's location shape: latitude, longitude, accuracy_m, time.
  static FieldPosition? fromServer(Object? json) {
    if (json is! Map<String, dynamic>) return null;
    final at = json['time'] ?? json['captured_at'];
    return FieldPosition(
      (json['latitude'] as num).toDouble(),
      (json['longitude'] as num).toDouble(),
      (json['accuracy_m'] as num?)?.toDouble() ?? 0,
      at is String ? DateTime.parse(at).toLocal() : DateTime.now(),
    );
  }

  final double latitude, longitude, accuracy;
  final DateTime at;

  String get coordinates =>
      '${latitude.toStringAsFixed(5)}, ${longitude.toStringAsFixed(5)}';
  String get description => '$coordinates (± ${accuracy.round()} m)';
  bool get isFresh =>
      DateTime.now().difference(at).abs() <= const Duration(minutes: 2);

  Map<String, Object> toServer() => {
    'latitude': latitude,
    'longitude': longitude,
    'accuracy_m': accuracy,
    'captured_at': at.toUtc().toIso8601String(),
  };
}

class FieldLocation {
  const FieldLocation();

  Future<FieldPosition> current() async {
    if (!kIsWeb) {
      if (!await Geolocator.isLocationServiceEnabled()) {
        throw const FieldWorkException(
          'Turn on Location Services and try again.',
        );
      }
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.deniedForever ||
          permission == LocationPermission.denied) {
        throw const FieldWorkException(
          'Allow location access for FieldForce and try again.',
        );
      }
    }
    final position = await Geolocator.getCurrentPosition(
      locationSettings: const LocationSettings(
        accuracy: LocationAccuracy.high,
        timeLimit: Duration(seconds: 25),
      ),
    );
    return FieldPosition.fromDevice(position);
  }

  Stream<FieldPosition> watch() => Geolocator.getPositionStream(
    locationSettings: const LocationSettings(
      accuracy: LocationAccuracy.high,
      distanceFilter: 10,
    ),
  ).map(FieldPosition.fromDevice);
}

class FieldWorkException implements Exception {
  const FieldWorkException(this.message);
  final String message;
}

String locationError(Object error) => switch (error) {
  FieldWorkException(:final message) => message,
  ApiException(:final message) => message,
  PermissionDeniedException() =>
    'Allow location access for FieldForce and retry.',
  LocationServiceDisabledException() => 'Turn on Location Services and retry.',
  TimeoutException() =>
    'No location fix yet. Move somewhere with a clearer signal and retry.',
  _ => 'Location is unavailable. Check device location and browser permissions, then retry.',
};

class ShiftRecord {
  const ShiftRecord({
    required this.started,
    this.checkIn,
    this.ended,
    this.status,
    this.worked,
    this.id,
  });

  /// From GET /attendance/active (a shift) or a /attendance/my-history day.
  factory ShiftRecord.fromServer(Map<String, dynamic> json) {
    final ended = json['check_out_at'] ?? json['check_out'];
    final seconds = (json['worked_seconds'] as num?)?.toInt();
    return ShiftRecord(
      id: json['id'] as int?,
      started: DateTime.parse(
        (json['check_in_at'] ?? json['check_in']) as String,
      ).toLocal(),
      ended: ended is String ? DateTime.parse(ended).toLocal() : null,
      checkIn: FieldPosition.fromServer(
        json['check_in_location'] ?? json['geo'],
      ),
      status: (json['attendance_status'] ?? json['status']) as String?,
      worked: seconds == null ? null : Duration(seconds: seconds),
    );
  }

  final int? id;
  final DateTime started;
  final DateTime? ended;
  final FieldPosition? checkIn;
  final String? status;
  final Duration? worked;

  bool get isOpen => ended == null;
  Duration get duration =>
      worked ?? (ended ?? DateTime.now()).difference(started);
}

class LeadVisit {
  const LeadVisit({
    required this.id,
    required this.outlet,
    required this.type,
    required this.details,
    required this.savedAt,
    required this.status,
    this.position,
    this.photoUrl,
  });

  factory LeadVisit.fromServer(Map<String, dynamic> json) {
    final photos = json['photos'] as List<dynamic>? ?? const [];
    return LeadVisit(
      id: json['id'] as String,
      outlet: json['outlet_name'] as String? ?? '',
      type: json['purpose'] as String? ?? '',
      details: json['notes'] as String? ?? '',
      savedAt: DateTime.parse(json['created_at'] as String).toLocal(),
      status: json['status'] as String? ?? 'pending',
      position: FieldPosition.fromServer(json['geo']),
      photoUrl: photos.isEmpty
          ? null
          : (photos.first as Map<String, dynamic>)['url'] as String?,
    );
  }

  final String id, outlet, type, details, status;
  final DateTime savedAt;
  final FieldPosition? position;
  final String? photoUrl;
}

/// The Team Lead's own shift, live GPS and visits, kept on the server.
class FieldWorkData extends ChangeNotifier {
  FieldWorkData(this.api, {this.location = const FieldLocation()}) {
    ready = load();
  }

  final Api api;
  final FieldLocation location;
  static const sendEvery = Duration(seconds: 30);

  List<ShiftRecord> _shifts = [];
  List<LeadVisit> _visits = [];
  ShiftRecord? _active;
  late Future<void> ready;

  bool loading = true;
  String? loadError;
  bool _disposed = false;
  bool _foreground = false;
  int _watchRequest = 0;
  Future<void> _cancellation = Future.value();
  StreamSubscription<FieldPosition>? _watch;
  FieldPosition? livePosition;
  String? trackingError;
  final _queue = <Map<String, Object>>[];
  DateTime? _lastSent;
  bool _sending = false;

  /// Newest first.
  List<ShiftRecord> get shifts => List.unmodifiable(_shifts);
  List<LeadVisit> get visits => List.unmodifiable(_visits);
  ShiftRecord? get active => _active;
  bool get tracking => _watch != null && trackingError == null;

  void _changed() {
    if (!_disposed) notifyListeners();
  }

  Future<void> load() async {
    loadError = null;
    try {
      final from = DateTime.now().subtract(const Duration(days: 92));
      final results = await Future.wait([
        api.get('/attendance/active'),
        api.get('/attendance/my-history', {
          'from':
              '${from.year}-${from.month.toString().padLeft(2, '0')}-${from.day.toString().padLeft(2, '0')}',
        }),
        api.get('/visits', {'scope': 'mine', 'limit': 100}),
      ]);
      if (_disposed) return;
      final active = (results[0] as Map<String, dynamic>)['shift'];
      _active = active is Map<String, dynamic>
          ? ShiftRecord.fromServer(active)
          : null;
      final days =
          (results[1] as Map<String, dynamic>)['items'] as List<dynamic>;
      _shifts = [
        for (final day in days.reversed)
          if ((day as Map<String, dynamic>)['check_in'] != null)
            ShiftRecord.fromServer(day),
      ];
      _visits = [
        for (final v in results[2] as List<dynamic>)
          LeadVisit.fromServer(v as Map<String, dynamic>),
      ];
    } on ApiException catch (e) {
      loadError = e.message;
    } finally {
      loading = false;
      _changed();
      if (!_disposed && _foreground && _active != null) {
        unawaited(_startTracking());
      } else if (_active == null) {
        _stopTracking();
      }
    }
  }

  void setForeground(bool foreground) {
    if (_disposed || _foreground == foreground) return;
    _foreground = foreground;
    if (foreground) {
      if (active != null) unawaited(_startTracking());
    } else {
      unawaited(_flush(force: true));
      _stopTracking();
    }
    _changed();
  }

  void _stopTracking() {
    _watchRequest++;
    final watch = _watch;
    _watch = null;
    if (watch != null) {
      _cancellation = watch.cancel().catchError((Object _) {});
    }
    livePosition = null;
    trackingError = null;
  }

  Future<void> _startTracking() async {
    if (_disposed || !_foreground || active == null || _watch != null) return;
    final request = ++_watchRequest;
    trackingError = null;
    _changed();
    await _cancellation;
    if (_disposed ||
        request != _watchRequest ||
        !_foreground ||
        active == null) {
      return;
    }
    try {
      _watch = location.watch().listen(
        (fix) {
          if (_disposed || request != _watchRequest) return;
          livePosition = fix;
          trackingError = null;
          _queue.add({
            'client_event_id':
                '${_active?.id ?? 0}-${fix.at.toUtc().millisecondsSinceEpoch}',
            ...fix.toServer(),
          });
          unawaited(_flush());
          _changed();
        },
        onError: (Object error) {
          if (_disposed || request != _watchRequest) return;
          trackingError = locationError(error);
          _changed();
        },
        onDone: () {
          if (_disposed || request != _watchRequest) return;
          _watch = null;
          trackingError ??=
              'Live location stopped. Retry tracking to reconnect.';
          _changed();
        },
      );
      _changed();
    } on Object catch (error) {
      if (request != _watchRequest) return;
      trackingError = locationError(error);
      _changed();
    }
  }

  /// Sends queued GPS points, at most every [sendEvery] unless [force].
  Future<void> _flush({bool force = false}) async {
    if (_sending || _queue.isEmpty || _active == null) return;
    final last = _lastSent;
    if (!force && last != null && DateTime.now().difference(last) < sendEvery) {
      return;
    }
    _sending = true;
    final batch = List.of(_queue.take(500));
    try {
      await api.post('/tracking/location', {'points': batch});
      _queue.removeRange(0, batch.length);
      _lastSent = DateTime.now();
    } on ApiException catch (e) {
      if (e.code == 'NO_ACTIVE_SHIFT') {
        _queue.clear();
        unawaited(load());
      }
      // Otherwise keep the points and try again with the next fix.
    } finally {
      _sending = false;
    }
  }

  void retryTracking() {
    _stopTracking();
    unawaited(_startTracking());
  }

  /// Checks in or out with a fresh location, and a selfie while the face
  /// check is on. The server checks them and saves the shift.
  Future<void> recordAttendance({
    required bool checkout,
    required Uint8List? selfie,
    required FieldPosition position,
  }) async {
    await ready;
    if (_disposed) return;
    _validateEvidence(selfie, position, selfieNeeded: FaceCheck.required);
    final shift = active;
    if (checkout && shift == null) {
      throw const FieldWorkException('You are already checked out.');
    }
    if (!checkout && shift != null) {
      throw const FieldWorkException('You are already checked in.');
    }
    try {
      if (checkout) await _flush(force: true);
      await api.upload(
        checkout ? '/attendance/check-out' : '/attendance/check-in',
        data: {'geo': position.toServer(), 'shift_id': ?shift?.id},
        files: [if (selfie != null) UploadFile('selfie', selfie, 'selfie.jpg')],
      );
    } on ApiException catch (e) {
      throw FieldWorkException(e.message);
    }
    if (checkout) _stopTracking();
    await load();
  }

  /// Sends a field visit for approval, with the selfie as its photo.
  Future<void> recordVisit({
    required String outlet,
    required String type,
    required String details,
    required Uint8List selfie,
    required FieldPosition position,
  }) async {
    await ready;
    if (_disposed) return;
    _validateEvidence(selfie, position);
    if (outlet.trim().isEmpty || details.trim().isEmpty) {
      throw const FieldWorkException(
        'Enter the customer or outlet and the visit details.',
      );
    }
    try {
      await api.upload(
        '/visits',
        data: {
          'outlet_name': outlet.trim(),
          'purpose': type,
          'notes': details.trim(),
          'geo': position.toServer(),
          'submit': true,
        },
        files: [UploadFile('photos', selfie, 'visit-selfie.jpg')],
      );
    } on ApiException catch (e) {
      throw FieldWorkException(e.message);
    }
    await load();
  }

  void _validateEvidence(
    Uint8List? selfie,
    FieldPosition position, {
    bool selfieNeeded = true,
  }) {
    if (selfieNeeded && (selfie == null || selfie.isEmpty)) {
      throw const FieldWorkException('Capture a selfie to continue.');
    }
    if (!position.isFresh) {
      throw const FieldWorkException('Refresh the location fix before saving.');
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _stopTracking();
    super.dispose();
  }
}
