import 'package:material_ui/material_ui.dart';

import 'pane_layout_model.dart';

/// The icon of the button that hides or shows [slot]'s dock: a small window
/// whose side is filled while the dock is [open]. Size and colour come from
/// the [IconTheme], like an [Icon]'s.
class DockIcon extends StatelessWidget {
  const DockIcon({super.key, required this.slot, required this.open});

  final DockSlot slot;
  final bool open;

  @override
  Widget build(BuildContext context) {
    final theme = IconTheme.of(context);
    return CustomPaint(
      size: Size.square(theme.size ?? 16),
      painter: DockIconPainter(
        slot: slot,
        open: open,
        color: theme.color ?? Theme.of(context).colorScheme.onSurface,
      ),
    );
  }
}

/// Draws on the 24-unit grid of the Material icons, with their 2-unit strokes,
/// so that it is as large and as bold as the pane icons beside it.
class DockIconPainter extends CustomPainter {
  const DockIconPainter({
    required this.slot,
    required this.open,
    required this.color,
  });

  final DockSlot slot;
  final bool open;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 24, size.height / 24);
    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;
    const frame = Rect.fromLTRB(3, 5, 21, 19);
    final outline = RRect.fromRectAndRadius(frame, const Radius.circular(1.5));
    canvas.drawRRect(outline, stroke);

    final (from, to) = switch (slot) {
      DockSlot.left => (const Offset(9, 5), const Offset(9, 19)),
      DockSlot.right => (const Offset(15, 5), const Offset(15, 19)),
      DockSlot.bottom => (const Offset(3, 14), const Offset(21, 14)),
    };
    canvas.drawLine(from, to, stroke);
    if (!open) return;
    final side = switch (slot) {
      DockSlot.left => const Rect.fromLTRB(3, 5, 9, 19),
      DockSlot.right => const Rect.fromLTRB(15, 5, 21, 19),
      DockSlot.bottom => const Rect.fromLTRB(3, 14, 21, 19),
    };
    canvas.drawRect(side, Paint()..color = color);
  }

  @override
  bool shouldRepaint(DockIconPainter old) =>
      old.slot != slot || old.open != open || old.color != color;
}
