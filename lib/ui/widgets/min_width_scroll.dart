import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// Lays [child] out at no less than [minWidth], scrolling sideways when the
/// available width is smaller (e.g. the center area between two wide docks).
class MinWidthScroll extends StatefulWidget {
  const MinWidthScroll({
    super.key,
    required this.minWidth,
    required this.child,
  });

  final double minWidth;
  final Widget child;

  @override
  State<MinWidthScroll> createState() => _MinWidthScrollState();
}

class _MinWidthScrollState extends State<MinWidthScroll> {
  final ScrollController _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => Scrollbar(
      controller: _scroll,
      child: SingleChildScrollView(
        controller: _scroll,
        scrollDirection: Axis.horizontal,
        child: SizedBox(
          width: math.max(widget.minWidth, constraints.maxWidth),
          child: widget.child,
        ),
      ),
    ),
  );
}
