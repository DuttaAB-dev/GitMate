import 'package:material_ui/material_ui.dart';
import 'package:smart_vcs_kit/smart_vcs_kit.dart';

import 'pane_layout_model.dart';

/// Thin strip shown for any dock that has at least one minimized pane: an
/// expand-all button and quick-open icons for each minimized pane in that dock.
/// Clicking a pane icon solo-shows that pane; clicking the expand chevron or
/// empty rest of the strip shows all panes in the dock.
///
/// Adapted from Smart-SVN-Client's `_CollapsedPaneRail`, extended with
/// drag-and-drop and context-menu moves for minimized panes. For
/// [DockSlot.bottom] it renders the right-aligned controls of the
/// [DockStatusBar]: pane icons, then the expand (or hide) button.
class CollapsedPaneRail extends StatelessWidget {
  const CollapsedPaneRail({
    super.key,
    required this.slot,
    required this.panes,
    required this.onExpand,
    required this.onSelectPane,
    this.onMovePane,
    this.onDragStarted,
    this.onDragEnded,
    this.dockOpen = false,
    this.onCollapse,
  });

  static const double thickness = 28;

  /// True when the dock beside this rail already shows some panes; the
  /// "show dock" button then gets no tooltip (it only restores the rest).
  final bool dockOpen;

  final DockSlot slot;
  final List<DockPane> panes;
  final VoidCallback onExpand;

  /// Bottom dock only: hides the dock once no pane is left to expand.
  final VoidCallback? onCollapse;
  final ValueChanged<DockPane> onSelectPane;
  final void Function(DockPane pane, DockSlot target, {int? index})? onMovePane;
  final VoidCallback? onDragStarted;
  final VoidCallback? onDragEnded;

  void _showContextMenu(BuildContext context, DockPane pane, Offset globalPos) {
    final onMove = onMovePane;
    final host = ContextMenuHost.maybeOf(context);
    if (onMove == null || host == null) return;
    host.show(globalPos, [
      for (final target in DockSlot.values)
        ContextMenuItem(
          label: 'Move to ${target.label}',
          onPressed: target == slot ? null : () => onMove(pane, target),
        ),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final border = BorderSide(color: theme.dividerColor);
    final isBottom = slot == DockSlot.bottom;
    final isLeft = slot == DockSlot.left;

    Widget iconButton(IconData icon, String? tooltip, VoidCallback onPressed,
        {Key? key}) {
      return IconButton(
        key: key,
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

    Widget paneButton(DockPane pane) {
      final btn = iconButton(
        pane.icon,
        pane.label,
        () => onSelectPane(pane),
        key: Key('rail_pane_${pane.name}'),
      );
      if (onMovePane == null) return btn;
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onSecondaryTapUp: (d) => _showContextMenu(context, pane, d.globalPosition),
        child: Draggable<DockPane>(
          data: pane,
          onDragStarted: onDragStarted,
          onDragCompleted: onDragEnded,
          onDragEnd: (_) => onDragEnded?.call(),
          onDraggableCanceled: (_, _) => onDragEnded?.call(),
          feedback: Material(
            elevation: 4,
            borderRadius: BorderRadius.circular(6),
            color: theme.cardColor,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(pane.icon, size: 14),
                  const SizedBox(width: 4),
                  Text(pane.label, style: const TextStyle(fontSize: 12)),
                ],
              ),
            ),
          ),
          childWhenDragging: Opacity(opacity: 0.4, child: btn),
          child: btn,
        ),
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

    if (isBottom) {
      final canHide = panes.isEmpty && onCollapse != null;
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final pane in panes) paneButton(pane),
          iconButton(
            canHide ? Icons.keyboard_arrow_down : expandIcon,
            canHide
                ? 'Hide Bottom Dock'
                : dockOpen
                ? null
                : expandTooltip,
            canHide ? onCollapse! : onExpand,
            key: const Key('expand_dock_bottom_button'),
          ),
        ],
      );
    }

    final children = <Widget>[
      const SizedBox(height: 3),
      iconButton(
        expandIcon,
        dockOpen ? null : expandTooltip,
        onExpand,
        key: Key('expand_dock_${slot.name}_button'),
      ),
      for (final pane in panes) paneButton(pane),
      const SizedBox(height: 6),
      Expanded(
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onExpand,
        ),
      ),
    ];

    return Container(
      width: thickness,
      decoration: BoxDecoration(
        color: theme.cardColor,
        border: Border(
          right: isLeft ? border : BorderSide.none,
          left: slot == DockSlot.right ? border : BorderSide.none,
        ),
      ),
      child: Column(children: children),
    );
  }
}

/// The window's status bar: [info] on the left, always visible, and the bottom
/// dock's [controls] (if any) at the right edge.
class DockStatusBar extends StatelessWidget {
  const DockStatusBar({super.key, required this.info, this.controls});

  final Widget info;
  final Widget? controls;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      key: const Key('status_bar'),
      height: CollapsedPaneRail.thickness,
      padding: EdgeInsets.only(left: 10, right: controls == null ? 10 : 2),
      decoration: BoxDecoration(
        color: theme.cardColor,
        border: Border(top: BorderSide(color: theme.dividerColor)),
      ),
      child: Row(
        children: [
          Expanded(child: info),
          if (controls != null) ...[const SizedBox(width: 8), controls!],
        ],
      ),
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
/// minimize or move to another dock, dragging tabs to reorder or move between
/// docks, per-tab minimize button, and an overflow menu when narrow.
class DockPaneTabStrip extends StatelessWidget {
  const DockPaneTabStrip({
    super.key,
    required this.slot,
    required this.panes,
    required this.activePane,
    required this.onSelectPane,
    required this.onMinimizePane,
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
  final ValueChanged<DockPane> onMinimizePane;
  final void Function(DockPane pane, DockSlot target, {int? index}) onMovePane;
  final VoidCallback onCollapse;
  final VoidCallback onDragStarted;
  final VoidCallback onDragEnded;
  final bool isDragging;
  final String Function(DockPane pane)? labelBuilder;

  static const double _overflowButtonWidth = 22;

  /// Measures the rendered pixel width of a single [_DockPaneTab].
  double _measureTabWidth(BuildContext context, String label, bool selected) {
    final painter = TextPainter(
      text: TextSpan(
        text: label,
        style: TextStyle(
          fontSize: 12,
          fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
        ),
      ),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
    )..layout();
    // margin(4) + padding(12) + border(2) + icon(13.5) + gap(4) + text + gap(2) + minBtn(16)
    return 4 + 12 + 2 + 13.5 + 4 + painter.width + 2 + 16;
  }

  Future<void> _showOverflowMenu(
    BuildContext context,
    GlobalKey buttonKey,
    List<DockPane> hidden,
  ) async {
    final box = buttonKey.currentContext?.findRenderObject() as RenderBox?;
    final overlay = Overlay.of(context).context.findRenderObject() as RenderBox?;
    if (box == null || overlay == null) return;
    final pos = box.localToGlobal(Offset(0, box.size.height), ancestor: overlay);
    final selected = await showMenu<DockPane>(
      context: context,
      position: RelativeRect.fromLTRB(
        pos.dx,
        pos.dy,
        overlay.size.width - pos.dx,
        overlay.size.height - pos.dy,
      ),
      items: [
        for (final pane in hidden)
          PopupMenuItem<DockPane>(
            value: pane,
            height: 30,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(pane.icon, size: 14),
                const SizedBox(width: 8),
                Text(
                  labelBuilder?.call(pane) ?? pane.label,
                  style: const TextStyle(fontSize: 12.5),
                ),
              ],
            ),
          ),
      ],
    );
    if (selected != null) onSelectPane(selected);
  }

  Widget _buildTabRow(BuildContext context, double maxWidth) {
    if (panes.isEmpty || maxWidth <= 0) return const SizedBox.shrink();

    final widths = [
      for (final p in panes)
        _measureTabWidth(
          context,
          labelBuilder?.call(p) ?? p.label,
          p == activePane,
        ),
    ];

    double total = 0;
    for (final w in widths) {
      total += w;
    }

    List<int> visibleIndices;
    if (total <= maxWidth) {
      visibleIndices = [for (var i = 0; i < panes.length; i++) i];
    } else {
      final avail = maxWidth - _overflowButtonWidth;
      final activeIndex = activePane == null ? -1 : panes.indexOf(activePane!);
      visibleIndices = [];
      double used = 0;
      for (var i = 0; i < panes.length; i++) {
        if (used + widths[i] <= avail) {
          visibleIndices.add(i);
          used += widths[i];
        } else {
          break;
        }
      }
      // Ensure the active tab is always visible (in the last visible slot if needed).
      if (activeIndex >= 0 && !visibleIndices.contains(activeIndex)) {
        final activeW = widths[activeIndex];
        while (visibleIndices.isNotEmpty && used + activeW > avail) {
          final removed = visibleIndices.removeLast();
          used -= widths[removed];
        }
        visibleIndices.add(activeIndex);
      }
    }

    final visibleSet = visibleIndices.toSet();
    final hidden = [
      for (var i = 0; i < panes.length; i++)
        if (!visibleSet.contains(i)) panes[i],
    ];

    final overflowKey = GlobalKey();
    final cs = Theme.of(context).colorScheme;

    return Row(
      children: [
        for (final i in visibleIndices)
          _DockPaneTab(
            key: Key('dock_tab_${panes[i].name}'),
            pane: panes[i],
            label: labelBuilder?.call(panes[i]) ?? panes[i].label,
            slot: slot,
            index: i,
            selected: panes[i] == activePane,
            isDragging: isDragging,
            onSelect: () => onSelectPane(panes[i]),
            onMinimize: () => onMinimizePane(panes[i]),
            onMove: (target) => onMovePane(panes[i], target),
            onDropBefore: (dragged) {
              onDragEnded();
              onMovePane(dragged, slot, index: i);
            },
            onDragStarted: onDragStarted,
            onDragEnded: onDragEnded,
          ),
        // Pin the overflow button to the panel's right edge (before the
        // hide chevron on right/bottom docks), not right after the last tab.
        if (hidden.isNotEmpty) const Spacer(),
        if (hidden.isNotEmpty)
          Tooltip(
            message: '${hidden.length} more tab${hidden.length == 1 ? '' : 's'}',
            child: InkWell(
              key: overflowKey,
              onTap: () => _showOverflowMenu(context, overflowKey, hidden),
              child: SizedBox(
                key: Key('dock_tab_overflow_${slot.name}'),
                width: _overflowButtonWidth,
                height: 26,
                child: Center(
                  child: Icon(
                    Icons.expand_more,
                    size: 14,
                    color: cs.onSurface.withValues(alpha: 0.55),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }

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
                child: LayoutBuilder(
                  builder: (context, constraints) =>
                      _buildTabRow(context, constraints.maxWidth),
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

class _DockPaneTab extends StatefulWidget {
  const _DockPaneTab({
    super.key,
    required this.pane,
    required this.label,
    required this.slot,
    required this.index,
    required this.selected,
    required this.isDragging,
    required this.onSelect,
    required this.onMinimize,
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
  final VoidCallback onMinimize;
  final ValueChanged<DockSlot> onMove;
  final ValueChanged<DockPane> onDropBefore;
  final VoidCallback onDragStarted;
  final VoidCallback onDragEnded;

  @override
  State<_DockPaneTab> createState() => _DockPaneTabState();
}

class _DockPaneTabState extends State<_DockPaneTab> {
  bool _hovered = false;

  void _showContextMenu(BuildContext context, Offset globalPosition) {
    final host = ContextMenuHost.maybeOf(context);
    if (host == null) return;
    host.show(globalPosition, [
      ContextMenuItem(
        label: 'Minimize',
        onPressed: widget.onMinimize,
      ),
      for (final target in DockSlot.values)
        ContextMenuItem(
          label: 'Move to ${target.label}',
          onPressed: target == widget.slot ? null : () => widget.onMove(target),
        ),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final showMinimize = widget.selected || _hovered;
    // Non-selected tabs get a subtle hover highlight; the selected tab keeps
    // its accent pill.
    final hoverOnly = _hovered && !widget.selected;

    final pill = Container(
      margin: const EdgeInsets.symmetric(horizontal: 2, vertical: 4),
      // Less on the right: the minimize button's box already pads its icon,
      // so both icons end up equally far from the pill's edges.
      padding: const EdgeInsets.fromLTRB(8, 3, 4, 3),
      decoration: BoxDecoration(
        color: widget.selected
            ? cs.primary.withValues(alpha: 0.16)
            : hoverOnly
            ? cs.onSurface.withValues(alpha: 0.07)
            : Colors.transparent,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(
          color: widget.selected
              ? cs.primary.withValues(alpha: 0.45)
              : hoverOnly
              ? cs.onSurface.withValues(alpha: 0.12)
              : Colors.transparent,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            widget.pane.icon,
            size: 13.5,
            color: widget.selected
                ? cs.primary
                : cs.onSurface.withValues(alpha: hoverOnly ? 0.92 : 0.72),
          ),
          const SizedBox(width: 4),
          Text(
            widget.label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: widget.selected ? FontWeight.w600 : FontWeight.w500,
              color: widget.selected
                  ? cs.primary
                  : cs.onSurface.withValues(alpha: hoverOnly ? 1.0 : 0.85),
            ),
          ),
          const SizedBox(width: 2),
          Opacity(
            opacity: showMinimize ? 1.0 : 0.0,
            child: Tooltip(
              message: 'Minimize ${widget.pane.label}',
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: widget.onMinimize,
                child: SizedBox(
                  key: Key('minimize_pane_${widget.pane.name}_button'),
                  width: 16,
                  height: 16,
                  child: Center(
                    child: Icon(
                      Icons.remove,
                      size: 12,
                      color: widget.selected
                          ? cs.primary
                          : cs.onSurface.withValues(alpha: 0.7),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );

    return DragTarget<DockPane>(
      onWillAcceptWithDetails: (details) => details.data != widget.pane,
      onAcceptWithDetails: (details) => widget.onDropBefore(details.data),
      builder: (context, candidates, _) {
        final showInsert = widget.isDragging && candidates.isNotEmpty;
        return MouseRegion(
          cursor: SystemMouseCursors.click,
          onEnter: (_) => setState(() => _hovered = true),
          onExit: (_) => setState(() => _hovered = false),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: widget.onSelect,
            onSecondaryTapUp: (d) =>
                _showContextMenu(context, d.globalPosition),
            child: Draggable<DockPane>(
              data: widget.pane,
              onDragStarted: widget.onDragStarted,
              onDragCompleted: widget.onDragEnded,
              onDragEnd: (_) => widget.onDragEnded(),
              onDraggableCanceled: (_, _) => widget.onDragEnded(),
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
          ),
        );
      },
    );
  }
}

/// Renders the 3 dock slots (left, right, bottom) around a fixed [center]
/// widget, complete with side rails for minimized panes, splitters, tab
/// strips, and drag-and-drop edge drop zones. The status bar below them
/// doubles as the bottom dock's rail.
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
    this.onMinimizePane,
    this.onShowOnlyPane,
    this.onShowAllInDock,
    this.labelBuilder,
    this.labelChanges,
    this.statusInfo = const SizedBox.shrink(),
  });

  final PaneLayout layout;
  final Widget center;
  final Widget Function(DockPane pane) paneBuilder;
  final void Function(DockPane pane, DockSlot target, {int? index}) onMovePane;
  final ValueChanged<DockPane> onSelectPane;
  final void Function(DockSlot slot, bool collapsed) onSetCollapsed;
  final void Function(DockSlot slot, double size) onSetDockSize;
  final ValueChanged<DockPane>? onMinimizePane;
  final ValueChanged<DockPane>? onShowOnlyPane;
  final ValueChanged<DockSlot>? onShowAllInDock;
  final String Function(DockPane pane)? labelBuilder;

  /// Fires when [labelBuilder] results change; rebuilds only the tab strips.
  final Listenable? labelChanges;

  /// Left part of the status bar (see [DockStatusBar.info]).
  final Widget statusInfo;

  @override
  State<DockLayoutView> createState() => _DockLayoutViewState();
}

class _DockLayoutViewState extends State<DockLayoutView> {
  bool _dragging = false;

  /// Live dock sizes while a splitter is being dragged. Only the sized boxes
  /// listen to these, so a drag relayouts the docks without rebuilding pane
  /// contents or touching the controller; the final size is committed once
  /// on drag end (as SVN does with its `_paneWidths` notifier).
  late final Map<DockSlot, ValueNotifier<double>> _liveSizes = {
    for (final slot in DockSlot.values)
      slot: ValueNotifier<double>(widget.layout.sizeOf(slot)),
  };
  DockSlot? _resizing;

  @override
  void didUpdateWidget(covariant DockLayoutView oldWidget) {
    super.didUpdateWidget(oldWidget);
    for (final slot in DockSlot.values) {
      if (slot != _resizing) {
        _liveSizes[slot]!.value = widget.layout.sizeOf(slot);
      }
    }
  }

  @override
  void dispose() {
    for (final n in _liveSizes.values) {
      n.dispose();
    }
    super.dispose();
  }

  /// Unclamped running size for the current drag, so the splitter stays
  /// under the cursor after it is pushed past a min/max and comes back.
  double _rawSize = 0;

  void _dragResize(DockSlot slot, double delta) {
    final n = _liveSizes[slot]!;
    if (_resizing != slot) {
      _resizing = slot;
      _rawSize = n.value;
    }
    _rawSize += delta;
    n.value = PaneLayout.clampDockSize(slot, _rawSize);
  }

  void _endResize(DockSlot slot) {
    _resizing = null;
    widget.onSetDockSize(slot, _liveSizes[slot]!.value);
  }

  Widget _sizedDock(DockSlot slot, List<DockPane> shown) {
    final dock = RepaintBoundary(child: _buildDock(slot, shown));
    return ValueListenableBuilder<double>(
      valueListenable: _liveSizes[slot]!,
      child: dock,
      builder: (context, size, child) => slot == DockSlot.bottom
          ? SizedBox(height: size, child: child)
          : SizedBox(width: size, child: child),
    );
  }

  void _setDragging(bool value) {
    if (_dragging == value || !mounted) return;
    setState(() => _dragging = value);
  }

  Widget _buildDock(DockSlot slot, List<DockPane> shownPanes) {
    final active = widget.layout.activePaneIn(slot) ?? shownPanes.first;
    final theme = Theme.of(context);
    return Container(
      key: Key('dock_container_${slot.name}'),
      color: theme.cardColor,
      child: Column(
        children: [
          ListenableBuilder(
            listenable: widget.labelChanges ?? const _NeverChanges(),
            builder: (context, _) => DockPaneTabStrip(
              slot: slot,
              panes: shownPanes,
              activePane: active,
              isDragging: _dragging,
              labelBuilder: widget.labelBuilder,
              onSelectPane: widget.onSelectPane,
              onMinimizePane: (pane) =>
                  widget.onMinimizePane?.call(pane),
              // The strip only knows shown panes; translate its index to one in
              // the full dock list, which also holds the minimized panes.
              onMovePane: (pane, target, {index}) => widget.onMovePane(
                pane,
                target,
                index: index == null
                    ? null
                    : widget.layout.panesIn(slot).indexOf(shownPanes[index]),
              ),
              onCollapse: () => widget.onSetCollapsed(slot, true),
              onDragStarted: () => _setDragging(true),
              onDragEnded: () => _setDragging(false),
            ),
          ),
          Expanded(
            child: widget.paneBuilder(active),
          ),
        ],
      ),
    );
  }

  Widget _buildRail(DockSlot slot, List<DockPane> minimizedPanes) {
    return CollapsedPaneRail(
      key: Key('dock_rail_${slot.name}'),
      slot: slot,
      panes: minimizedPanes,
      onExpand: () {
        if (widget.onShowAllInDock != null) {
          widget.onShowAllInDock!(slot);
        } else {
          widget.onSetCollapsed(slot, false);
        }
      },
      onSelectPane: (pane) {
        if (widget.onShowOnlyPane != null) {
          widget.onShowOnlyPane!(pane);
        } else {
          widget.onSelectPane(pane);
        }
      },
      onMovePane: widget.onMovePane,
      onDragStarted: () => _setDragging(true),
      onDragEnded: () => _setDragging(false),
      dockOpen: widget.layout.shownPanesIn(slot).isNotEmpty,
      onCollapse: () => widget.onSetCollapsed(slot, true),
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
    final leftShown = layout.shownPanesIn(DockSlot.left);
    final leftMin = layout.minimizedPanesIn(DockSlot.left);
    final rightShown = layout.shownPanesIn(DockSlot.right);
    final rightMin = layout.minimizedPanesIn(DockSlot.right);
    final bottomShown = layout.shownPanesIn(DockSlot.bottom);
    final bottomMin = layout.minimizedPanesIn(DockSlot.bottom);

    final body = Column(
      children: [
        Expanded(
          child: Row(
            children: [
              if (leftMin.isNotEmpty) _buildRail(DockSlot.left, leftMin),
              if (leftShown.isNotEmpty) ...[
                _sizedDock(DockSlot.left, leftShown),
                DockSplitter(
                  key: const Key('dock_splitter_left'),
                  axis: Axis.horizontal,
                  onDrag: (dx) => _dragResize(DockSlot.left, dx),
                  onDragEnd: () => _endResize(DockSlot.left),
                ),
              ],
              // Keyed so its state survives docks appearing beside it.
              Expanded(key: const ValueKey('dock_center'), child: widget.center),
              if (rightShown.isNotEmpty) ...[
                DockSplitter(
                  key: const Key('dock_splitter_right'),
                  axis: Axis.horizontal,
                  onDrag: (dx) => _dragResize(DockSlot.right, -dx),
                  onDragEnd: () => _endResize(DockSlot.right),
                ),
                _sizedDock(DockSlot.right, rightShown),
              ],
              if (rightMin.isNotEmpty) _buildRail(DockSlot.right, rightMin),
            ],
          ),
        ),
        if (bottomShown.isNotEmpty) ...[
          DockSplitter(
            key: const Key('dock_splitter_bottom'),
            axis: Axis.vertical,
            onDrag: (dy) => _dragResize(DockSlot.bottom, -dy),
            onDragEnd: () => _endResize(DockSlot.bottom),
          ),
          _sizedDock(DockSlot.bottom, bottomShown),
        ],
      ],
    );

    return Column(
      children: [
        Expanded(
          child: Stack(
            children: [
              body,
              if (_dragging)
                for (final slot in DockSlot.values) _buildEdgeDropZone(slot),
            ],
          ),
        ),
        DockStatusBar(
          info: widget.statusInfo,
          controls: layout.panesIn(DockSlot.bottom).isEmpty
              ? null
              : _buildRail(DockSlot.bottom, bottomMin),
        ),
      ],
    );
  }
}

class _NeverChanges implements Listenable {
  const _NeverChanges();

  @override
  void addListener(VoidCallback listener) {}

  @override
  void removeListener(VoidCallback listener) {}
}
