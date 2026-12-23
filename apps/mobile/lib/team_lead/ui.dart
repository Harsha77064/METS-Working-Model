import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'models.dart';

const background = Color(0xFF111419);
const surface = Color(0xFF1B1F29);
const line = Color(0xFF303746);
const textMain = Color(0xFFF4F5FA);
const muted = Color(0xFFAAB1C1);
const blue = Color(0xFF2D46A5);
const lightBlue = Color(0xFFA8B8FF);
const orange = Color(0xFFF28B37);
const green = Color(0xFF81DBAB);
const yellow = Color(0xFFFFCA6D);
const salmon = Color(0xFFFF9E84);

ThemeData appTheme() {
  final fieldBorder = OutlineInputBorder(
    borderRadius: BorderRadius.circular(12),
    borderSide: const BorderSide(color: line),
  );
  return ThemeData(
    colorScheme: const ColorScheme.dark(
      surface: background,
      primary: lightBlue,
      onSurface: textMain,
      error: salmon,
      outline: line,
    ),
    scaffoldBackgroundColor: background,
    useMaterial3: true,
    appBarTheme: const AppBarTheme(
      backgroundColor: surface,
      foregroundColor: textMain,
      centerTitle: false,
      scrolledUnderElevation: 0,
      titleTextStyle: TextStyle(
        color: textMain,
        fontSize: 17,
        fontWeight: FontWeight.w700,
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: background,
      hintStyle: const TextStyle(color: muted),
      labelStyle: const TextStyle(color: muted),
      contentPadding: const EdgeInsets.symmetric(vertical: 15, horizontal: 13),
      border: fieldBorder,
      enabledBorder: fieldBorder,
      focusedBorder: fieldBorder.copyWith(
        borderSide: const BorderSide(color: lightBlue),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(0, 49),
        backgroundColor: blue,
        foregroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13)),
        textStyle: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(0, 44),
        foregroundColor: textMain,
        side: const BorderSide(color: line),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    ),
  );
}

Widget title(String label, {double size = 16}) => Text(
  label,
  style: TextStyle(
    fontSize: size,
    fontWeight: FontWeight.w700,
    color: textMain,
  ),
);

class Caption extends StatelessWidget {
  const Caption(this.text, {super.key, this.color = muted, this.bold = false});
  final String text;
  final Color color;
  final bool bold;
  @override
  Widget build(BuildContext context) => Text(
    text,
    style: TextStyle(
      fontSize: 12,
      height: 1.35,
      color: color,
      fontWeight: bold ? FontWeight.w600 : FontWeight.w400,
    ),
  );
}

class Panel extends StatelessWidget {
  const Panel({
    super.key,
    required this.child,
    this.onTap,
    this.padding = const EdgeInsets.all(14),
    this.color = surface,
  });
  final Widget child;
  final VoidCallback? onTap;
  final EdgeInsetsGeometry padding;
  final Color color;

  @override
  Widget build(BuildContext context) => Material(
    color: color,
    borderRadius: BorderRadius.circular(15),
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: onTap,
      child: Padding(padding: padding, child: child),
    ),
  );
}

class PageList extends StatelessWidget {
  const PageList({
    super.key,
    required this.children,
    this.padding = const EdgeInsets.all(14),
  });
  final List<Widget> children;
  final EdgeInsets padding;
  @override
  Widget build(BuildContext context) => ListView(
    padding: padding,
    keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
    children: [
      for (int index = 0; index < children.length; index++) ...[
        if (index != 0) const SizedBox(height: 12),
        children[index],
      ],
    ],
  );
}

PreferredSizeWidget pageBar(
  String label, {
  Widget? trailing,
  bool back = true,
}) => AppBar(
  automaticallyImplyLeading: back,
  title: Text(label),
  actions: trailing == null
      ? null
      : [
          Padding(
            padding: const EdgeInsets.only(right: 14),
            child: Center(child: trailing),
          ),
        ],
);

class ActionBar extends StatelessWidget {
  const ActionBar({super.key, required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: const BoxDecoration(
      color: surface,
      border: Border(top: BorderSide(color: line)),
    ),
    child: SafeArea(
      top: false,
      child: Padding(padding: const EdgeInsets.all(14), child: child),
    ),
  );
}

Widget primary(String label, VoidCallback? onPressed, {Color? color}) =>
    SizedBox(
      width: double.infinity,
      child: FilledButton(
        onPressed: onPressed,
        style: color == null
            ? null
            : FilledButton.styleFrom(
                backgroundColor: color,
                foregroundColor: background,
              ),
        child: Text(label, textAlign: TextAlign.center),
      ),
    );

class StatusPill extends StatelessWidget {
  const StatusPill(this.label, this.foreground, this.fill, {super.key});
  final String label;
  final Color foreground, fill;

  factory StatusPill.attendance(Attendance status) => switch (status) {
    Attendance.present => const StatusPill('Present', green, Color(0xFF163629)),
    Attendance.late => const StatusPill('Late', yellow, Color(0xFF463418)),
    Attendance.leave => const StatusPill('Leave', lightBlue, Color(0xFF293352)),
    Attendance.absent => const StatusPill('Absent', salmon, Color(0xFF48281E)),
    Attendance.notIn => const StatusPill('Not in', muted, line),
  };

  factory StatusPill.visit(VisitStatus status) => switch (status) {
    VisitStatus.pending => const StatusPill(
      'Pending',
      yellow,
      Color(0xFF463418),
    ),
    VisitStatus.approved => const StatusPill(
      'Approved',
      green,
      Color(0xFF163629),
    ),
    VisitStatus.correction => const StatusPill(
      'Correction',
      salmon,
      Color(0xFF48281E),
    ),
    VisitStatus.rejected => const StatusPill(
      'Rejected',
      Color(0xFFCBD0DB),
      Color(0xFF303746),
    ),
    VisitStatus.escalated => const StatusPill(
      'Escalated',
      lightBlue,
      Color(0xFF293352),
    ),
  };

  static const mismatch = StatusPill('Flagged', salmon, Color(0xFF48281E));
  static const submitted = StatusPill('Submitted', green, Color(0xFF163629));
  static const toVerify = StatusPill('To verify', yellow, Color(0xFF463418));

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: fill,
      borderRadius: BorderRadius.circular(30),
    ),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      child: Text(
        label,
        style: TextStyle(
          color: foreground,
          fontSize: 10,
          fontWeight: FontWeight.w700,
        ),
      ),
    ),
  );
}

class Initials extends StatelessWidget {
  const Initials(
    this.value, {
    super.key,
    this.size = 40,
    this.color = const Color(0xFF293655),
  });
  final String value;
  final double size;
  final Color color;
  @override
  Widget build(BuildContext context) => CircleAvatar(
    radius: size / 2,
    backgroundColor: color,
    foregroundColor: lightBlue,
    child: Text(
      value,
      style: TextStyle(fontSize: size * .32, fontWeight: FontWeight.w700),
    ),
  );
}

class TextRow extends StatelessWidget {
  const TextRow(this.label, this.value, {super.key, this.divider = false});
  final String label, value;
  final bool divider;
  @override
  Widget build(BuildContext context) => Column(
    children: [
      if (divider) const Divider(height: 1, color: line),
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 9),
        child: Row(
          children: [
            Expanded(child: Caption(label)),
            const SizedBox(width: 10),
            Flexible(
              child: Text(
                value,
                textAlign: TextAlign.end,
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ),
    ],
  );
}

class Note extends StatelessWidget {
  const Note(this.message, {super.key, this.icon = Icons.lock_outline});
  final String message;
  final IconData icon;
  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Icon(icon, size: 15, color: muted),
      const SizedBox(width: 8),
      Expanded(child: Caption(message)),
    ],
  );
}

class ProgressMetric extends StatelessWidget {
  const ProgressMetric(
    this.label,
    this.value,
    this.fraction, {
    super.key,
    this.color = lightBlue,
  });
  final String label, value;
  final double fraction;
  final Color color;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 11),
    child: Column(
      children: [
        Row(
          children: [
            Expanded(child: Text(label, style: const TextStyle(fontSize: 12))),
            const SizedBox(width: 7),
            Caption(value),
          ],
        ),
        const SizedBox(height: 6),
        LinearProgressIndicator(
          value: fraction.clamp(0.0, 1.0),
          color: color,
          backgroundColor: line,
          minHeight: 6,
          borderRadius: BorderRadius.circular(12),
        ),
      ],
    ),
  );
}

class AttendanceCounts extends StatelessWidget {
  const AttendanceCounts(this.counts, {super.key});
  final List<int> counts;
  @override
  Widget build(BuildContext context) {
    const palette = [green, yellow, lightBlue, salmon, muted];
    return Row(
      children: [
        for (final status in Attendance.values.take(counts.length))
          Expanded(
            child: Column(
              children: [
                Text(
                  counts[status.index].toString(),
                  style: TextStyle(
                    fontSize: 23,
                    fontWeight: FontWeight.w800,
                    color: palette[status.index],
                  ),
                ),
                Caption(status.label),
              ],
            ),
          ),
      ],
    );
  }
}

class MapMarker {
  const MapMarker(this.label, this.x, this.y, this.color);
  final String label;
  final double x, y;
  final Color color;
}

/// Places real coordinates on the schematic map, keeping their relative
/// positions. One point sits in the middle.
List<MapMarker> placeMarkers(
  List<({String label, double lat, double lon, Color color})> points,
) {
  if (points.isEmpty) return const [];
  final lats = points.map((p) => p.lat);
  final lons = points.map((p) => p.lon);
  final minLat = lats.reduce(math.min), maxLat = lats.reduce(math.max);
  final minLon = lons.reduce(math.min), maxLon = lons.reduce(math.max);
  // At least ~1 km across, so close points don't fly to the edges.
  final latSpan = math.max(maxLat - minLat, .01);
  final lonSpan = math.max(maxLon - minLon, .01);
  final midLat = (minLat + maxLat) / 2, midLon = (minLon + maxLon) / 2;
  return [
    for (final p in points)
      MapMarker(
        p.label,
        ((p.lon - midLon) / lonSpan * 1.5).clamp(-.85, .85),
        (-(p.lat - midLat) / latSpan * 1.5).clamp(-.8, .8),
        p.color,
      ),
  ];
}

class SchematicMap extends StatelessWidget {
  const SchematicMap({super.key, required this.markers, this.height = 142});
  final List<MapMarker> markers;
  final double height;

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Location map. ${markers.map((marker) => marker.label).join(', ')}',
    child: ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: SizedBox(
        height: height,
        width: double.infinity,
        child: Stack(
          children: [
            const Positioned.fill(child: CustomPaint(painter: _MapRoads())),
            for (final marker in markers)
              Align(
                alignment: Alignment(marker.x, marker.y),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: marker.color,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: Colors.white, width: 1.3),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    child: Text(
                      marker.label,
                      style: const TextStyle(
                        color: Color(0xFF10141C),
                        fontSize: 10,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    ),
  );
}

class _MapRoads extends CustomPainter {
  const _MapRoads();
  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(
      Offset.zero & size,
      Paint()..color = const Color(0xFF1A2530),
    );
    final roads = Paint()
      ..color = const Color(0xFF334155)
      ..strokeWidth = 6
      ..style = PaintingStyle.stroke;
    canvas.save();
    canvas.scale(size.width / 360, size.height / 220);
    canvas.drawPath(
      Path()
        ..moveTo(-10, 33)
        ..quadraticBezierTo(131, 40, 371, 10),
      roads,
    );
    canvas.drawPath(
      Path()
        ..moveTo(-20, 83)
        ..cubicTo(106, 73, 200, 99, 370, 78),
      roads,
    );
    canvas.drawPath(
      Path()
        ..moveTo(-10, 163)
        ..cubicTo(100, 153, 220, 185, 370, 162),
      roads,
    );
    canvas.drawPath(
      Path()
        ..moveTo(79, -12)
        ..quadraticBezierTo(70, 97, 90, 245),
      roads,
    );
    canvas.drawPath(
      Path()
        ..moveTo(249, -12)
        ..quadraticBezierTo(226, 78, 253, 248),
      roads,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class EmptyMessage extends StatelessWidget {
  const EmptyMessage(this.message, {super.key});
  final String message;
  @override
  Widget build(BuildContext context) => Panel(
    child: Column(
      children: [
        const Icon(Icons.inbox_outlined, color: muted, size: 27),
        const SizedBox(height: 8),
        Caption(message),
      ],
    ),
  );
}

void notify(BuildContext context, String message) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));
}

Future<T?> openPage<T>(BuildContext context, Widget page) =>
    Navigator.of(context).push<T>(MaterialPageRoute(builder: (_) => page));
