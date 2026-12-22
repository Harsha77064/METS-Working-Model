import 'dart:typed_data';

import 'package:geocoding/geocoding.dart';
import 'package:geolocator/geolocator.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../models/geo_tag.dart';

/// A camera or GPS problem, with a message the employee can understand.
class DeviceException implements Exception {
  const DeviceException(this.message);

  final String message;
}

/// The only place that talks to the phone's camera and GPS.
///
/// "async" functions take time. They return a Future, and "await" waits for
/// its result without freezing the screen.
class DeviceService {
  /// Tests replace this with a fake, because they have no camera or GPS.
  static DeviceService instance = DeviceService();

  /// Opens the camera. Returns the photo, or null if the user cancelled.
  Future<Uint8List?> takePhoto({bool selfie = false}) async {
    try {
      final file = await ImagePicker().pickImage(
        source: ImageSource.camera, // camera only, so no old gallery photos
        preferredCameraDevice: selfie ? CameraDevice.front : CameraDevice.rear,
        maxWidth: 1280, // smaller photos upload faster
        imageQuality: 80,
        requestFullMetadata: false,
      );
      return await file?.readAsBytes();
    } catch (_) {
      throw const DeviceException(
        'Could not open the camera. Check the camera permission.',
      );
    }
  }

  /// Asks for permission if needed, then reads the current position.
  Future<GeoTag> currentLocation() async {
    if (!await Geolocator.isLocationServiceEnabled()) {
      throw const DeviceException('Location is off. Turn it on.');
    }

    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }
    if (permission == LocationPermission.denied ||
        permission == LocationPermission.deniedForever) {
      throw const DeviceException(
        'FieldForce needs the location permission. Allow it in Settings.',
      );
    }

    final Position position;
    try {
      position = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 20),
        ),
      );
    } catch (_) {
      throw const DeviceException(
        'Could not find your location. Try near a window or outside.',
      );
    }

    final (place, address) = await _describe(position);
    return GeoTag(
      latitude: position.latitude,
      longitude: position.longitude,
      accuracy: position.accuracy.round(),
      time: DateTime.now(),
      place: place,
      address: address,
    );
  }

  /// Turns coordinates into (short name, full address). Falls back to the
  /// coordinates when there is no internet or no address.
  Future<(String, String)> _describe(Position p) async {
    final coordinates = GeoTag.formatCoordinates(p.latitude, p.longitude);
    try {
      final found = await Geocoding()
          .placemarkFromCoordinates(p.latitude, p.longitude)
          .timeout(const Duration(seconds: 6));
      final mark = found.first;
      final street = mark.street ?? '';
      final area = mark.subLocality ?? '';
      final city = mark.locality ?? '';

      // On some phones "street" is already the full address.
      final address = city.isNotEmpty && street.contains(city)
          ? street
          : [
              street,
              area,
              city,
              mark.postalCode ?? '',
            ].where((part) => part.isNotEmpty).join(', ');
      final place = [area, city, coordinates].firstWhere((s) => s.isNotEmpty);
      return (place, address.isEmpty ? coordinates : address);
    } catch (_) {
      return (coordinates, coordinates);
    }
  }
}

bool _cameraOpen = false; // ignores a second tap while the camera opens

/// Takes a photo and shows a message if the camera can't be opened.
Future<Uint8List?> takePhoto(
  BuildContext context, {
  bool selfie = false,
}) async {
  if (_cameraOpen) return null;
  _cameraOpen = true;
  final messenger = ScaffoldMessenger.of(context);
  try {
    return await DeviceService.instance.takePhoto(selfie: selfie);
  } on DeviceException catch (e) {
    messenger.showSnackBar(SnackBar(content: Text(e.message)));
    return null;
  } finally {
    _cameraOpen = false; // "finally" always runs, even after an error
  }
}

/// Shared by the check-in and New visit screens. A mixin adds ready-made
/// fields and functions to a State class ("with LocationLoader").
mixin LocationLoader<T extends StatefulWidget> on State<T> {
  GeoTag? geo; // null while loading, or after an error
  String? locationError;

  Future<void> loadLocation() async {
    if (geo != null || locationError != null) {
      setState(() => geo = locationError = null);
    }
    try {
      final result = await DeviceService.instance.currentLocation();
      // "mounted" is false if the screen was closed while we waited
      if (mounted) setState(() => geo = result);
    } on DeviceException catch (e) {
      if (mounted) setState(() => locationError = e.message);
    } catch (_) {
      if (mounted) setState(() => locationError = 'Location is unavailable.');
    }
  }
}
