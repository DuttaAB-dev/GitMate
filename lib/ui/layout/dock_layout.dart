import 'package:material_ui/material_ui.dart';
import 'package:smart_vcs_kit/smart_vcs_kit.dart';

import 'pane_layout_model.dart';

/// Thin strip shown in place of a collapsed dock: an expand button and
/// quick-open icons for each pane assigned to that dock.
/// Clicking the empty rest of the strip expands the dock too.
///
/// Adapted from Smart-SVN-Client's `_CollapsedPaneRail`, extended to also
/// support a horizontal rail for [DockSlot.bottom].
class CollapsedPaneRail extends StatelessWidget {
  const CollapsedPaneRail({
    super.key,
    required this.slot,
    required this.panes,
    required this.onExpand,
    required this.onSelectPane,
  });

  static const double thickness = 28;

  final DockSlot slot;
  final List<DockPane> panes;
  final VoidCallback onExpand;
  final ValueChanged<DockPane> onSelectPane;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final border = BorderSide(color: theme.dividerColor);
    final isBottom = slot == DockSlot.bottom;
    final isLeft = slot == DockSlot.left;

    Widget button(IconData icon, String tooltip, VoidCallback onPressed) {
      return IconButton(
        tooltip: tooltip,
        icon: Icon(icon, size: 16),
        padding: EdgeInsets.zero,
        constraints: BoxConstraints.tightFor(
          width: isBottom ? 30 : thickness,
          height: isBottom ? thickness : 30,
        ),
        onPressed: onPressed,
      );
    }

    final expandIcon = switch (slot) {
      DockSlot.left => Icons.chevron_right,
      DockSlot.right => Icons.chevron_left,
      DockSlot.bottom => Icons.keyboard_arrow_up,
    };

    final expandTooltip = switch (slot) {
      DockSlot.left => 'Show Left Dock',
      DockSlot.right => 'Show Right Dock',
      DockSlot.bottom => 'Show Bottom Dock',
    };

    final children = <Widget>[
      if (isBottom) const SizedBox(width: 3) else const SizedBox(height: 3),
      button(expandIcon, expandTooltip, onExpand),
      for (final pane in panes)
        button(pane.icon, pane.label, () => onSelectPane(pane)),
      if (isBottom) const SizedBox(width: 6) else const SizedBox(height: 6),
      Expanded(
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onExpand,
        ),
      ),
    ];

    return Container(
      width: isBottom ? null : thickness,
      height: isBottom ? thickness : null,
      decoration: BoxDecoration(
        color: theme.cardColor,
        border: Border(
          right: isLeft ? border : BorderSide.none,
          left: slot == DockSlot.right ? border : BorderSide.none,
          top: isBottom ? border : BorderSide.none,
        ),
      ),
      child: isBottom ? Row(children: children) : Column(children: children),
    );
  }
}

/// Splitter handle between a dock and the center area.
class DockSplitter extends StatelessWidget {
  const DockSplitter({
    super.key,
    required this.axis,
    required this.onDrag,
    this.onDragEnd,
  });

  /// [Axis.horizontal] for left/right docks (resizes width).
  /// [Axis.vertical] for bottom dock (resizes height).
  final Axis axis;
  final ValueChanged<double> onDrag;
  final VoidCallback? onDragEnd;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isHorizontal = axis == Axis.horizontal;
    return MouseRegion(
      cursor: isHorizontal
          ? SystemMouseCursors.resizeLeftRight
          : SystemMouseCursors.resizeUpDown,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onHorizontalDragUpdate:
            isHorizontal ? (d) => onDrag(d.delta.dx) : null,
        onHorizontalDragEnd: isHorizontal && onDragEnd != null
            ? (_) => onDragEnd!()
            : null,
        onVerticalDragUpdate:
            !isHorizontal ? (d) => onDrag(d.delta.dy) : null,
        onVerticalDragEnd: !isHorizontal && onDragEnd != null
            ? (_) => onDragEnd!()
            : null,
        child: Container(
          width: isHorizontal ? 4 : null,
          height: isHorizontal ? null : 4,
          color: theme.dividerColor.withValues(alpha: 0.6),
        ),
      ),
    );
  }
}

/// Pill-tab strip for a dock. Supports clicking to select, right-clicking to
/// move to another dock, and dragging tabs to reorder or move between docks.
class DockPaneTabStrip extends StatelessWidget {
  const DockPaneTabStrip({
    super.key,
    required this.slot,
    required this.panes,
    required this.activePane,
    required this.onSelectPane,
    required this.onMovePane,
    required this.onCollapse,
    required this.onDragStarted,
    required this.onDragEnded,
    this.isDragging = false,
    this.labelBuilder,
  });

  final DockSlot slot;
  final List<DockPane> panes;
  final DockPane? activePane;
  final ValueChanged<DockPane> onSelectPane;
  final void Function(DockPane pane, DockSlot target, {int? index}) onMovePane;
  final VoidCallback onCollapse;
  final VoidCallback onDragStarted;
  final VoidCallback onDragEnded;
  final bool isDragging;
  final String Function(DockPane pane)? labelBuilder;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final collapseIcon = switch (slot) {
      DockSlot.left => Icons.chevron_left,
      DockSlot.right => Icons.chevron_right,
      DockSlot.bottom => Icons.expand_more,
    };
    final collapseButton = IconButton(
      key: Key('collapse_dock_${slot.name}_button'),
      tooltip: 'Hide ${slot.label} Dock',
      icon: Icon(collapseIcon, size: 16),
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints.tightFor(
        width: 26,
        height: 26,
      ),
      onPressed: onCollapse,
    );

    return DragTarget<DockPane>(
      onWillAcceptWithDetails: (_) => true,
      onAcceptWithDetails: (details) {
        onDragEnded();
        onMovePane(details.data, slot);
      },
      builder: (context, candidateData, _) {
        final isDropHover = isDragging && candidateData.isNotEmpty;
        return Container(
          key: Key('dock_tab_strip_${slot.name}'),
          height: 36,
          padding: const EdgeInsets.symmetric(horizontal: 6),
          decoration: BoxDecoration(
            color: isDropHover
                ? cs.primary.withValues(alpha: 0.12)
                : theme.cardColor,
            border: Border(
              bottom: BorderSide(
                color: isDropHover ? cs.primary : theme.dividerColor,
              ),
            ),
          ),
          child: Row(
            children: [
              if (slot == DockSlot.left) ...[
                collapseButton,
                const SizedBox(width: 2),
              ],
              Expanded(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      for (var i = 0; i < panes.length; i++)
                        _DockPaneTab(
                          key: Key('dock_tab_${panes[i].name}'),
                          pane: panes[i],
                          label: labelBuilder?.call(panes[i]) ?? panes[i].label,
                          slot: slot,
                          index: i,
                          selected: panes[i] == activePane,
                          isDragging: isDragging,
                          onSelect: () => onSelectPane(panes[i]),
                          onMove: (target) => onMovePane(panes[i], target),
                          onDropBefore: (dragged) {
                            onDragEnded();
                            onMovePane(dragged, slot, index: i);
                          },
                          onDragStarted: onDragStarted,
                          onDragEnded: onDragEnded,
                        ),
                    ],
                  ),
                ),
              ),
              if (slot != DockSlot.left) collapseButton,
            ],
          ),
        );
      },
    );
  }
}

class _DockPaneTab extends StatelessWidget {
  const _DockPaneTab({
    super.key,
    required this.pane,
    required this.label,
    required this.slot,
    required this.index,
    required this.selected,
    required this.isDragging,
    required this.onSelect,
    required this.onMove,
    required this.onDropBefore,
    required this.onDragStarted,
    required this.onDragEnded,
  });

  final DockPane pane;
  final String label;
  final DockSlot slot;
  final int index;
  final bool selected;
  final bool isDragging;
  final VoidCallback onSelect;
  final ValueChanged<DockSlot> onMove;
  final ValueChanged<DockPane> onDropBefore;
  final VoidCallback onDragStarted;
  final VoidCallback onDragEnded;

  void _showContextMenu(BuildContext context, Offset globalPosition) {
    final host = ContextMenuHost.maybeOf(context);
    if (host == null) return;
    host.show(globalPosition, [
      for (final target in DockSlot.values)
        ContextMenuItem(
          label: 'Move to ${target.label}',
          onPressed: target == slot ? null : () => onMove(target),
        ),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    final pill = Container(
      margin: const EdgeInsets.symmetric(horizontal: 2, vertical: 4),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: selected
            ? cs.primary.withValues(alpha: 0.16)
            : Colors.transparent,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(
          color: selected
              ? cs.primary.withValues(alpha: 0.45)
              : Colors.transparent,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            pane.icon,
            size: 13.5,
            color: selected
                ? cs.primary
                : cs.onSurface.withValues(alpha: 0.72),
          ),
          const SizedBox(width: 4),
          Text(
            label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
              color: selected
                  ? cs.primary
                  : cs.onSurface.withValues(alpha: 0.85),
            ),
          ),
        ],
      ),
    );

    return DragTarget<DockPane>(
      onWillAcceptWithDetails: (details) => details.data != pane,
      onAcceptWithDetails: (details) => onDropBefore(details.data),
      builder: (context, candidates, _) {
        final showInsert = isDragging && candidates.isNotEmpty;
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onSelect,
          onSecondaryTapUp: (d) => _showContextMenu(context, d.globalPosition),
          child: Draggable<DockPane>(
            data: pane,
            onDragStarted: onDragStarted,
            onDragCompleted: onDragEnded,
            onDragEnd: (_) => onDragEnded(),
            onDraggableCanceled: (_, _) => onDragEnded(),
            feedback: Material(
              elevation: 4,
              borderRadius: BorderRadius.circular(8),
              color: theme.cardColor,
              child: pill,
            ),
            childWhenDragging: Opacity(opacity: 0.4, child: pill),
            child: Container(
              decoration: showInsert
                  ? BoxDecoration(
                      border: Border(
                        left: BorderSide(color: cs.primary, width: 2),
                      ),
                    )
                  : null,
              child: pill,
            ),
          ),
        );
      },
    );
  }
}

/// Renders the 3 dock slots (left, right, bottom) around a fixed [center]
/// widget, complete with collapsed rails, splitters, tab strips, and
/// drag-and-drop edge drop zones.
class DockLayoutView extends StatefulWidget {
  const DockLayoutView({
    super.key,
    required this.layout,
    required this.center,
    required this.paneBuilder,
    required this.onMovePane,
    required this.onSelectPane,
    required this.onSetCollapsed,
    required this.onSetDockSize,
    this.labelBuilder,
  });

  final PaneLayout layout;
  final Widget center;
  final Widget Function(DockPane pane) paneBuilder;
  final void Function(DockPane pane, DockSlot target, {int? index}) onMovePane;
  final ValueChanged<DockPane> onSelectPane;
  final void Function(DockSlot slot, bool collapsed) onSetCollapsed;
  final void Function(DockSlot slot, double size) onSetDockSize;
  final String Function(DockPane pane)? labelBuilder;

  @override
  State<DockLayoutView> createState() => _DockLayoutViewState();
}

class _DockLayoutViewState extends State<DockLayoutView> {
  bool _dragging = false;

  void _setDragging(bool value) {
    if (_dragging == value || !mounted) return;
    setState(() => _dragging = value);
  }

  Widget _buildDock(DockSlot slot, List<DockPane> panes) {
    final active = widget.layout.activePaneIn(slot) ?? panes.first;
    final theme = Theme.of(context);
    return Container(
      key: Key('dock_container_${slot.name}'),
      color: theme.cardColor,
      child: Column(
        children: [
          DockPaneTabStrip(
            slot: slot,
            panes: panes,
            activePane: active,
            isDragging: _dragging,
            labelBuilder: widget.labelBuilder,
            onSelectPane: widget.onSelectPane,
            onMovePane: widget.onMovePane,
            onCollapse: () => widget.onSetCollapsed(slot, true),
            onDragStarted: () => _setDragging(true),
            onDragEnded: () => _setDragging(false),
          ),
          Expanded(
            child: widget.paneBuilder(active),
          ),
        ],
      ),
    );
  }

  Widget _buildEdgeDropZone(DockSlot slot) {
    final cs = Theme.of(context).colorScheme;
    final alignment = switch (slot) {
      DockSlot.left => Alignment.centerLeft,
      DockSlot.right => Alignment.centerRight,
      DockSlot.bottom => Alignment.bottomCenter,
    };
    final isBottom = slot == DockSlot.bottom;
    return Align(
      alignment: alignment,
      child: DragTarget<DockPane>(
        onWillAcceptWithDetails: (_) => true,
        onAcceptWithDetails: (details) {
          _setDragging(false);
          widget.onMovePane(details.data, slot);
        },
        builder: (context, candidates, _) {
          final active = candidates.isNotEmpty;
          return Container(
            key: Key('dock_drop_zone_${slot.name}'),
            width: isBottom ? double.infinity : 56,
            height: isBottom ? 48 : double.infinity,
            margin: const EdgeInsets.all(6),
            decoration: BoxDecoration(
              color: cs.primary.withValues(alpha: active ? 0.28 : 0.12),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: cs.primary.withValues(alpha: active ? 0.9 : 0.5),
                width: active ? 2 : 1,
              ),
            ),
            child: Center(
              child: Text(
                slot.label,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: cs.primary,
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final layout = widget.layout;
    final leftPanes = layout.panesIn(DockSlot.left);
    final rightPanes = layout.panesIn(DockSlot.right);
    final bottomPanes = layout.panesIn(DockSlot.bottom);

    final leftCollapsed = layout.isCollapsed(DockSlot.left);
    final rightCollapsed = layout.isCollapsed(DockSlot.right);
    final bottomCollapsed = layout.isCollapsed(DockSlot.bottom);

    final body = Column(
      children: [
        Expanded(
          child: Row(
            children: [
              if (leftPanes.isNotEmpty)
                if (leftCollapsed)
                  CollapsedPaneRail(
                    key: const Key('dock_rail_left'),
                    slot: DockSlot.left,
                    panes: leftPanes,
                    onExpand: () =>
                        widget.onSetCollapsed(DockSlot.left, false),
                    onSelectPane: widget.onSelectPane,
                  )
                else ...[
                  SizedBox(
                    width: layout.sizeOf(DockSlot.left),
                    child: _buildDock(DockSlot.left, leftPanes),
                  ),
                  DockSplitter(
                    key: const Key('dock_splitter_left'),
                    axis: Axis.horizontal,
                    onDrag: (dx) => widget.onSetDockSize(
                      DockSlot.left,
                      layout.sizeOf(DockSlot.left) + dx,
                    ),
                  ),
                ],
              Expanded(child: widget.center),
              if (rightPanes.isNotEmpty)
                if (rightCollapsed)
                  CollapsedPaneRail(
                    key: const Key('dock_rail_right'),
                    slot: DockSlot.right,
                    panes: rightPanes,
                    onExpand: () =>
                        widget.onSetCollapsed(DockSlot.right, false),
                    onSelectPane: widget.onSelectPane,
                  )
                else ...[
                  DockSplitter(
                    key: const Key('dock_splitter_right'),
                    axis: Axis.horizontal,
                    onDrag: (dx) => widget.onSetDockSize(
                      DockSlot.right,
                      layout.sizeOf(DockSlot.right) - dx,
                    ),
                  ),
                  SizedBox(
                    width: layout.sizeOf(DockSlot.right),
                    child: _buildDock(DockSlot.right, rightPanes),
                  ),
                ],
            ],
          ),
        ),
        if (bottomPanes.isNotEmpty)
          if (bottomCollapsed)
            CollapsedPaneRail(
              key: const Key('dock_rail_bottom'),
              slot: DockSlot.bottom,
              panes: bottomPanes,
              onExpand: () => widget.onSetCollapsed(DockSlot.bottom, false),
              onSelectPane: widget.onSelectPane,
            )
          else ...[
            DockSplitter(
              key: const Key('dock_splitter_bottom'),
              axis: Axis.vertical,
              onDrag: (dy) => widget.onSetDockSize(
                DockSlot.bottom,
                layout.sizeOf(DockSlot.bottom) - dy,
              ),
            ),
            SizedBox(
              height: layout.sizeOf(DockSlot.bottom),
              child: _buildDock(DockSlot.bottom, bottomPanes),
            ),
          ],
      ],
    );

    if (!_dragging) return body;
    return Stack(
      children: [
        body,
        _buildEdgeDropZone(DockSlot.left),
        _buildEdgeDropZone(DockSlot.right),
        _buildEdgeDropZone(DockSlot.bottom),
      ],
    );
  }
}
