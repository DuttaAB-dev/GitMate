import 'package:material_ui/material_ui.dart';
import 'package:smart_vcs_kit/smart_vcs_kit.dart';

import 'pane_layout_model.dart';

/// Hides or shows [slot]'s dock. The icon is a small window whose side is
/// filled while the dock is [open].
class DockToggle extends StatelessWidget {
  const DockToggle({
    super.key,
    required this.slot,
    required this.open,
    required this.onPressed,
  });

  static const double size = 26;

  final DockSlot slot;
  final bool open;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: '${open ? 'Hide' : 'Show'} ${slot.label} Dock',
      waitDuration: const Duration(milliseconds: 500),
      child: HoverSurface(
        key: Key('toggle_dock_${slot.name}_button'),
        onTap: onPressed,
        child: SizedBox.square(
          dimension: size,
          child: Center(
            child: CustomPaint(
              size: const Size(16, 14),
              painter: DockIconPainter(
                slot: slot,
                open: open,
                color: Theme.of(
                  context,
                ).colorScheme.onSurface.withValues(alpha: 0.85),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A window outline with [slot]'s side filled when [open], else only divided
/// off by a line.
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
    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    // Half-pixel inset keeps the 1px lines sharp.
    final frame = (Offset.zero & size).deflate(0.5);
    final outline = RRect.fromRectAndRadius(frame, const Radius.circular(2.5));
    canvas.drawRRect(outline, stroke);

    final side = switch (slot) {
      DockSlot.left => Rect.fromLTRB(0.5, 0.5, 6.5, frame.bottom),
      DockSlot.right => Rect.fromLTRB(
        size.width - 6.5,
        0.5,
        frame.right,
        frame.bottom,
      ),
      DockSlot.bottom => Rect.fromLTRB(
        0.5,
        size.height - 5.5,
        frame.right,
        frame.bottom,
      ),
    };
    if (open) {
      canvas
        ..save()
        ..clipRRect(outline)
        ..drawRect(side, Paint()..color = color)
        ..restore();
      return;
    }
    final (from, to) = switch (slot) {
      DockSlot.left => (side.topRight, side.bottomRight),
      DockSlot.right => (side.topLeft, side.bottomLeft),
      DockSlot.bottom => (side.topLeft, side.topRight),
    };
    canvas.drawLine(from, to, stroke);
  }

  @override
  bool shouldRepaint(DockIconPainter old) =>
      old.slot != slot || old.open != open || old.color != color;
}
