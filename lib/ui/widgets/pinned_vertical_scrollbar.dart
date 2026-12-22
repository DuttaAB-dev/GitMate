import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// Vertical scrollbar for a list inside a horizontally scrolling table.
///
/// It spans exactly the list (not the table header above it) and stays at the
/// right edge of the visible area while the table scrolls sideways.
class PinnedVerticalScrollbar extends StatelessWidget {
  const PinnedVerticalScrollbar({
    super.key,
    required this.vertical,
    required this.horizontal,
    required this.contentWidth,
    required this.viewportWidth,
    required this.child,
  });

  final ScrollController vertical;
  final ScrollController horizontal;
  final double contentWidth;
  final double viewportWidth;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    // The automatic desktop scrollbar would sit at the table's own, possibly
    // off-screen, right edge.
    final list = MediaQuery(
      data: media,
      child: ScrollConfiguration(
        behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
        child: child,
      ),
    );
    return ListenableBuilder(
      listenable: horizontal,
      child: list,
      builder: (context, list) {
        final offset = horizontal.hasClients ? horizontal.offset : 0.0;
        final hidden = math.max(0.0, contentWidth - viewportWidth - offset);
        // Scrollbar insets its track by the ambient padding.
        return MediaQuery(
          data: media.copyWith(padding: EdgeInsets.only(right: hidden)),
          child: Scrollbar(controller: vertical, child: list!),
        );
      },
    );
  }
}
