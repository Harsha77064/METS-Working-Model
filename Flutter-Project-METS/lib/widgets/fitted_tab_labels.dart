import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// Keeps every bottom-bar label on one line.
///
/// Five tabs share a phone's width, and a long label such as "Performance"
/// would otherwise break into "Performanc" + "e" on narrow phones or with a
/// large system font. This measures the longest label and shrinks the bar's
/// text just enough to fit. The rest of the app keeps the user's font size.
class FittedTabLabels extends StatelessWidget {
  const FittedTabLabels({
    super.key,
    required this.labels,
    required this.style,
    required this.child,
  });

  /// The labels in the bar.
  final List<String> labels;

  /// The label style the bar uses (the bold, selected one is measured).
  final TextStyle style;

  /// The NavigationBar.
  final Widget child;

  /// Space a destination keeps around its label.
  static const _padding = 8.0;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final slot = constraints.maxWidth / labels.length - _padding;
      final user = MediaQuery.textScalerOf(context);
      var widest = 0.0;
      for (final label in labels) {
        final painter = TextPainter(
          text: TextSpan(
            text: label,
            style: style.copyWith(fontWeight: FontWeight.w600),
          ),
          textDirection: TextDirection.ltr,
          textScaler: user,
          maxLines: 1,
        )..layout();
        widest = math.max(widest, painter.width);
        painter.dispose();
      }
      // The user's size when it fits, otherwise just small enough to fit.
      final shrink = widest <= slot ? 1.0 : slot / widest;
      final base = user.scale(style.fontSize ?? 12) / (style.fontSize ?? 12);
      return MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(base * shrink)),
        child: child,
      );
    },
  );
}
