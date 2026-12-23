import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'pinned_vertical_scrollbar.dart';

/// Parts shared by the file table and the commit graph, so that both look and
/// behave the same.

/// Row background and pointer handling: alternating colour, hover, selection,
/// and an outline while the row's context menu is open.
class TableRowSurface extends StatefulWidget {
  const TableRowSurface({
    super.key,
    required this.height,
    required this.isAlternate,
    required this.isSelected,
    required this.isContextTarget,
    required this.onTap,
    required this.onSecondaryTapDown,
    required this.child,
    this.divider = true,
  });

  final double height;
  final bool isAlternate;
  final bool isSelected;
  final bool isContextTarget;
  final VoidCallback onTap;
  final GestureTapDownCallback onSecondaryTapDown;

  /// Whether a line separates the row from the next one.
  final bool divider;
  final Widget child;

  @override
  State<TableRowSurface> createState() => _TableRowSurfaceState();
}

class _TableRowSurfaceState extends State<TableRowSurface> {
  bool _hovered = false;

  Color? _background(ThemeData theme) {
    final primary = theme.colorScheme.primary;
    final onSurface = theme.colorScheme.onSurface;
    if (widget.isSelected) {
      return primary.withValues(alpha: _hovered ? 0.22 : 0.16);
    }
    if (_hovered) return primary.withValues(alpha: 0.08);
    if (widget.isAlternate) return onSurface.withValues(alpha: 0.03);
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        onSecondaryTapDown: widget.onSecondaryTapDown,
        child: InkWell(
          onTap: widget.onTap,
          hoverColor: Colors.transparent,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 90),
            height: widget.height,
            padding: const EdgeInsets.symmetric(horizontal: 8),
            decoration: BoxDecoration(
              color: _background(theme),
              border: widget.divider
                  ? Border(
                      bottom: BorderSide(
                        color: theme.dividerColor.withValues(alpha: 0.45),
                      ),
                    )
                  : null,
            ),
            // In front, so that it does not move the row's contents.
            foregroundDecoration: widget.isContextTarget
                ? BoxDecoration(
                    border: Border.all(
                      color: theme.colorScheme.primary.withValues(alpha: 0.8),
                    ),
                  )
                : null,
            child: widget.child,
          ),
        ),
      ),
    );
  }
}

/// Drag handle between two column headers.
class TableResizeHandle extends StatelessWidget {
  const TableResizeHandle({super.key, required this.onDrag});

  static const double width = 6;

  final ValueChanged<double> onDrag;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.resizeColumn,
      child: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onHorizontalDragUpdate: (details) => onDrag(details.delta.dx),
        child: SizedBox(
          width: width,
          height: double.infinity,
          child: Center(
            child: Container(
              width: 1,
              height: 14,
              color: Theme.of(context).dividerColor.withValues(alpha: 0.7),
            ),
          ),
        ),
      ),
    );
  }
}

/// Lays a table out at no less than [minWidth], scrolling the header and the
/// rows sideways together, with the vertical scrollbar at the visible edge.
class TableScrollFrame extends StatefulWidget {
  const TableScrollFrame({
    super.key,
    this.contentKey,
    this.verticalController,
    required this.minWidth,
    required this.header,
    required this.bodyBuilder,
  });

  final Key? contentKey;

  /// Scrolls the rows; the frame has its own by default.
  final ScrollController? verticalController;
  final double minWidth;
  final Widget header;
  final Widget Function(ScrollController verticalController) bodyBuilder;

  @override
  State<TableScrollFrame> createState() => _TableScrollFrameState();
}

class _TableScrollFrameState extends State<TableScrollFrame> {
  final ScrollController _horizontal = ScrollController();
  final ScrollController _ownVertical = ScrollController();
  ScrollController get _vertical => widget.verticalController ?? _ownVertical;

  @override
  void dispose() {
    _horizontal.dispose();
    _ownVertical.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final scrollsHorizontally = constraints.maxWidth < widget.minWidth;
        final contentWidth = math.max(widget.minWidth, constraints.maxWidth);
        return ScrollConfiguration(
          behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
          child: Scrollbar(
            controller: _horizontal,
            thumbVisibility: scrollsHorizontally,
            trackVisibility: scrollsHorizontally,
            notificationPredicate: (n) =>
                n.depth == 0 && n.metrics.axis == Axis.horizontal,
            child: SingleChildScrollView(
              controller: _horizontal,
              scrollDirection: Axis.horizontal,
              child: SizedBox(
                key: widget.contentKey,
                width: contentWidth,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    widget.header,
                    Expanded(
                      child: PinnedVerticalScrollbar(
                        vertical: _vertical,
                        horizontal: _horizontal,
                        contentWidth: contentWidth,
                        viewportWidth: constraints.maxWidth,
                        child: widget.bodyBuilder(_vertical),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
