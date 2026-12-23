import 'package:material_ui/material_ui.dart';

import '../data/repository.dart';
import '../face_check.dart';
import '../models/geo_tag.dart';
import '../services/attendance_store.dart';
import '../services/device_service.dart';
import '../theme/app_theme.dart';
import '../widgets/status_chip.dart';

/// Check-in (PDF page 3): map, current location, selfie, big button.
///
/// The selfie is only asked for while the face check is on.
/// Location and selfie are real. The map is only a drawing.
class CheckInScreen extends StatefulWidget {
  const CheckInScreen({super.key});

  @override
  State<CheckInScreen> createState() => _CheckInScreenState();
}

class _CheckInScreenState extends State<CheckInScreen> with LocationLoader {
  bool _busy = false; // stops a double tap from opening the camera twice

  @override
  void initState() {
    super.initState();
    loadLocation();
  }

  Future<void> _checkIn() async {
    setState(() => _busy = true);

    // Don't check in with an old position if the screen was left open.
    final age = DateTime.now().difference(geo!.time);
    if (age > const Duration(minutes: 1)) await loadLocation();

    final location = geo;
    if (location != null && mounted) {
      final needed = FaceCheck.required;
      final selfie = needed ? await takePhoto(context, selfie: true) : null;
      if ((!needed || selfie != null) && mounted) {
        final navigator = Navigator.of(context);
        final messenger = ScaffoldMessenger.of(context);
        try {
          await AttendanceStore.instance.checkIn(selfie: selfie, geo: location);
          navigator.pop();
          messenger.showSnackBar(
            const SnackBar(content: Text('You are checked in')),
          );
          return;
        } catch (e) {
          messenger.showSnackBar(SnackBar(content: Text(errorMessage(e))));
        }
      }
    }
    // No location, camera cancelled, or not saved: stay, not checked in.
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final failed = locationError != null;
    return Scaffold(
      appBar: AppBar(title: const Text('Attendance')),
      body: ListView(
        children: [
          _MapDrawing(geo: geo),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              // stretch = children fill the full width
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 12,
              children: [
                _LocationCard(geo: geo, error: locationError),
                if (FaceCheck.required) const _SelfieCard(),
              ],
            ),
          ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min, // only as tall as its content
            children: [
              FilledButton(
                // null = disabled, while loading or while the camera is open
                onPressed: failed
                    ? loadLocation
                    : (geo == null || _busy ? null : _checkIn),
                child: _busy
                    ? const SizedBox.square(
                        dimension: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : Text(
                        failed
                            ? 'Try location again'
                            : FaceCheck.required
                            ? 'Take selfie & check in'
                            : 'Check in',
                      ),
              ),
              const SizedBox(height: 10),
              const Text(
                'Works offline — synced when network returns',
                textAlign: TextAlign.center,
                style: TextStyle(color: AppColors.textSecondary, fontSize: 12),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _LocationCard extends StatelessWidget {
  const _LocationCard({required this.geo, required this.error});

  final GeoTag? geo;
  final String? error;

  @override
  Widget build(BuildContext context) {
    const grey = TextStyle(color: AppColors.textSecondary, fontSize: 13);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 6,
          children: [
            const Text('Current location', style: grey),
            Text(
              geo?.address ?? error ?? 'Finding your location…',
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: error == null ? null : AppColors.correction,
              ),
            ),
            if (geo != null) Text('${geo!.coordinates} · Live', style: grey),
          ],
        ),
      ),
    );
  }
}

class _SelfieCard extends StatelessWidget {
  const _SelfieCard();

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(
          children: [
            Container(
              width: 60,
              height: 60,
              decoration: BoxDecoration(
                color: AppColors.cardBorder,
                borderRadius: BorderRadius.circular(10),
              ),
              child: const Icon(
                Icons.photo_camera_outlined,
                color: AppColors.textSecondary,
              ),
            ),
            const SizedBox(width: 14),
            const Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 4,
                children: [
                  Text(
                    'Selfie evidence',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                  Text(
                    'Front camera photo, stamped with time and GPS before upload',
                    style: TextStyle(
                      color: AppColors.textSecondary,
                      fontSize: 13,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A drawing that looks like a map. Replace it with a real map later
/// (for example the `google_maps_flutter` package, which needs an API key).
class _MapDrawing extends StatelessWidget {
  const _MapDrawing({required this.geo});

  final GeoTag? geo;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 240,
      child: Stack(
        alignment: Alignment.center,
        children: [
          // ClipRect stops the roads from being drawn outside the map
          Positioned.fill(
            child: ClipRect(child: CustomPaint(painter: _RoadsPainter())),
          ),
          Container(
            width: 112,
            height: 112,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: AppColors.primaryLight.withValues(alpha: 0.2),
              border: Border.all(
                color: AppColors.primaryLight.withValues(alpha: 0.5),
              ),
            ),
            child: const Icon(
              Icons.location_on,
              size: 32,
              color: AppColors.primaryLight,
            ),
          ),
          if (geo != null)
            Positioned(
              left: 12,
              bottom: 12,
              child: StatusChip(
                label: 'GPS accuracy ± ${geo!.accuracy} m',
                color: AppColors.approved,
              ),
            ),
        ],
      ),
    );
  }
}

/// CustomPainter lets you draw shapes by hand: here, a few road lines.
class _RoadsPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(
      Offset.zero & size,
      Paint()..color = const Color(0xFF1C2732),
    );

    final road = Paint()
      ..color = const Color(0xFF2E3848)
      ..strokeWidth = 10;

    // Each road is (startX, startY, endX, endY) as a fraction of the size.
    const roads = [
      (0.0, 0.3, 1.0, 0.15),
      (0.0, 0.62, 1.0, 0.78),
      (0.2, 0.0, 0.32, 1.0),
      (0.68, 0.0, 0.56, 1.0),
    ];
    for (final (x1, y1, x2, y2) in roads) {
      canvas.drawLine(
        Offset(x1 * size.width, y1 * size.height),
        Offset(x2 * size.width, y2 * size.height),
        road,
      );
    }
  }

  @override
  bool shouldRepaint(_RoadsPainter oldDelegate) => false; // never changes
}
