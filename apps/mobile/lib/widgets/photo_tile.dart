import 'package:material_ui/material_ui.dart';

import '../models/visit.dart';
import '../theme/app_theme.dart';

/// Square photo box used on the New visit form and Visit detail screens.
///
/// Shows the photo just taken on the phone, or the server's copy from its
/// link. Sample visits have neither, so they show a colored box, and so does
/// a link that fails to load.
class PhotoTile extends StatelessWidget {
  const PhotoTile({
    super.key,
    required this.photo,
    required this.index,
    this.onRemove,
  });

  final VisitPhoto photo;
  final int index; // picks a background color so tiles look different
  final VoidCallback? onRemove; // null = no "x" button (read-only)

  static const _colors = [
    Color(0xFF34405E),
    Color(0xFF5A4A3A),
    Color(0xFF3B5249),
    Color(0xFF4E3B5A),
  ];

  ImageProvider? get _image {
    if (photo.bytes != null) return MemoryImage(photo.bytes!);
    final url = photo.url;
    return url == null || url.isEmpty ? null : NetworkImage(url);
  }

  @override
  Widget build(BuildContext context) {
    final image = _image;
    return AspectRatio(
      aspectRatio: 1, // always a square, whatever the width
      child: Container(
        decoration: BoxDecoration(
          color: _colors[index % _colors.length],
          image: image == null
              ? null
              : DecorationImage(
                  image: image,
                  fit: BoxFit.cover,
                  onError: (_, _) {}, // keep the colored box
                ),
          borderRadius: BorderRadius.circular(10),
        ),
        padding: const EdgeInsets.all(6),
        child: Stack(
          children: [
            Align(
              alignment: Alignment.bottomLeft,
              child: Text(
                photo.label,
                style: const TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  shadows: [Shadow(blurRadius: 4)], // readable on any photo
                ),
              ),
            ),
            if (onRemove != null)
              Align(
                alignment: Alignment.topRight,
                child: InkWell(
                  onTap: onRemove,
                  child: const CircleAvatar(
                    radius: 10,
                    backgroundColor: Colors.black54,
                    child: Icon(Icons.close, size: 14, color: Colors.white),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Empty square with a border: either "Needed" (red, on Visit detail when
/// the Team Lead asked for a photo) or "Camera" (tap to add a photo).
class PhotoSlot extends StatelessWidget {
  const PhotoSlot({
    super.key,
    required this.label,
    this.icon,
    this.color,
    this.onTap,
  });

  final String label;
  final IconData? icon;
  final Color? color;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = color ?? AppColors.textSecondary;
    return AspectRatio(
      aspectRatio: 1,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Container(
          decoration: BoxDecoration(
            color: c.withValues(alpha: 0.06),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: c.withValues(alpha: 0.7)),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (icon != null) Icon(icon, color: c),
              if (icon != null) const SizedBox(height: 4),
              Text(
                label,
                style: TextStyle(
                  color: c,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
