import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:smart_vcs_kit/smart_vcs_kit.dart';

import 'dock_toggle.dart';
import 'pane_layout_model.dart';

/// Thin strip beside a dock with a button that hides or shows the whole dock,
/// a separator, and an icon for each of its panes. Open panes have an accented
/// icon.
///
/// Adapted from Smart-SVN-Client's `_CollapsedPaneRail`, extended with
/// drag-and-drop and context-menu moves. For [DockSlot.bottom] it renders the
/// right-aligned controls of the [DockStatusBar], with the button at the end.
class DockRail extends StatelessWidget {
  const DockRail({
    super.key,
    required this.slot,
    required this.panes,
    required this.openPanes,
    required this.onToggle,
    required this.onSelectPane,
    this.onMovePane,
    this.onDragStarted,
    this.onDragEnded,
  });

  static const double thickness = 28;

  final DockSlot slot;
  final List<DockPane> panes;

  /// Those of [panes] that are open as tabs.
  final List<DockPane> openPanes;

  /// Hides or shows the whole dock.
  final VoidCallback onToggle;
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

    final buttonSize = BoxConstraints.tightFor(
      width: isBottom ? 30 : thickness,
      height: isBottom ? thickness : 30,
    );

    Widget paneButton(DockPane pane) {
      final btn = IconButton(
        key: Key('rail_pane_${pane.name}'),
        tooltip: pane.label,
        icon: Icon(
          pane.icon,
          size: 16,
          color: openPanes.contains(pane) ? theme.colorScheme.primary : null,
        ),
        padding: EdgeInsets.zero,
        constraints: buttonSize,
        onPressed: () => onSelectPane(pane),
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

    final open = openPanes.isNotEmpty;
    final toggle = IconButton(
      key: Key('toggle_dock_${slot.name}_button'),
      tooltip: '${open ? 'Hide' : 'Show'} ${slot.label} Dock',
      icon: DockIcon(slot: slot, open: open),
      iconSize: 16,
      padding: EdgeInsets.zero,
      constraints: buttonSize,
      onPressed: onToggle,
    );

    if (isBottom) {
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final pane in panes) paneButton(pane),
          Container(
            key: const Key('dock_separator_bottom'),
            width: 1,
            height: 16,
            margin: const EdgeInsets.symmetric(horizontal: 3),
            color: theme.dividerColor,
          ),
          toggle,
        ],
      );
    }

    return Container(
      width: thickness,
      decoration: BoxDecoration(
        color: theme.cardColor,
        border: Border(
          right: isLeft ? border : BorderSide.none,
          left: slot == DockSlot.right ? border : BorderSide.none,
        ),
      ),
      child: Column(
        children: [
          // As tall as the tab strip, so the separator continues its border.
          SizedBox(
            height: DockPaneTabStrip.height - 1,
            child: Center(child: toggle),
          ),
          Container(
            key: Key('dock_separator_${slot.name}'),
            height: 1,
            color: theme.dividerColor,
          ),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Column(
                children: [for (final pane in panes) paneButton(pane)],
              ),
            ),
          ),
        ],
      ),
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
      height: DockRail.thickness,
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

  static const double thickness = 4;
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
          width: isHorizontal ? thickness : null,
          height: isHorizontal ? null : thickness,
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
  final VoidCallback onDragStarted;
  final VoidCallback onDragEnded;
  final bool isDragging;
  final String Function(DockPane pane)? labelBuilder;

  static const double height = 36;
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
    // In the narrowest docks even one tab can be too wide; shorten its label.
    final shorten =
        visibleIndices.length == 1 &&
        widths[visibleIndices.single] >
            maxWidth - (hidden.isEmpty ? 0 : _overflowButtonWidth);
    Widget fit(Widget tab) => shorten ? Expanded(child: tab) : tab;

    return Row(
      children: [
        for (final i in visibleIndices)
          fit(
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
          ),
        // Pin the overflow button to the panel's right edge, not right after
        // the last tab.
        if (hidden.isNotEmpty && !shorten) const Spacer(),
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
          height: height,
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
          child: LayoutBuilder(
            builder: (context, constraints) =>
                _buildTabRow(context, constraints.maxWidth),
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
          Flexible(
            child: Text(
              widget.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12,
                fontWeight: widget.selected ? FontWeight.w600 : FontWeight.w500,
                color: widget.selected
                    ? cs.primary
                    : cs.onSurface.withValues(alpha: hoverOnly ? 1.0 : 0.85),
              ),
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
/// widget, complete with side rails, splitters, tab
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
    required this.onSetDockSize,
    required this.onToggleDock,
    this.onMinimizePane,
    this.onShowOnlyPane,
    this.labelBuilder,
    this.labelChanges,
    this.statusInfo = const SizedBox.shrink(),
  });

  final PaneLayout layout;
  final Widget center;
  final Widget Function(DockPane pane) paneBuilder;
  final void Function(DockPane pane, DockSlot target, {int? index}) onMovePane;
  final ValueChanged<DockPane> onSelectPane;
  final void Function(DockSlot slot, double size) onSetDockSize;
  final ValueChanged<DockSlot> onToggleDock;
  final ValueChanged<DockPane>? onMinimizePane;
  final ValueChanged<DockPane>? onShowOnlyPane;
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
    if (_resizing != null) return;
    for (final slot in DockSlot.values) {
      _liveSizes[slot]!.value = widget.layout.sizeOf(slot);
    }
  }

  /// What the docks leave for the center when the window gets small, unless
  /// they are at their minimum.
  static const Size _minCenter = Size(320, 200);

  /// Space for the docks, from the last layout.
  double _dockRoomX = double.infinity;
  double _dockRoomY = double.infinity;

  bool _isOpen(DockSlot slot) => widget.layout.shownPanesIn(slot).isNotEmpty;

  void _measureRoom(BoxConstraints box) {
    var x = box.maxWidth - _minCenter.width;
    for (final slot in const [DockSlot.left, DockSlot.right]) {
      if (widget.layout.panesIn(slot).isNotEmpty) x -= DockRail.thickness;
      if (_isOpen(slot)) x -= DockSplitter.thickness;
    }
    _dockRoomX = math.max(0, x);
    _dockRoomY = math.max(
      0,
      box.maxHeight - _minCenter.height - DockSplitter.thickness,
    );
  }

  /// Size [slot] is shown at: its own, unless the window is too small for it.
  /// The right dock gives way before the left one, neither below its minimum.
  double _shownSize(DockSlot slot) {
    final size = _liveSizes[slot]!.value;
    final min = PaneLayout.clampDockSize(slot, 0);
    if (slot == DockSlot.bottom) {
      return math.min(size, math.max(min, _dockRoomY));
    }
    final other = slot == DockSlot.left ? DockSlot.right : DockSlot.left;
    var excess = size - _dockRoomX;
    if (_isOpen(other)) {
      final otherSize = _liveSizes[other]!.value;
      excess += otherSize;
      if (slot == DockSlot.left) {
        excess -= otherSize - PaneLayout.clampDockSize(other, 0);
      }
    }
    return excess <= 0 ? size : math.max(min, size - excess);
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
      // Drag from what is on screen, which a small window may have reduced.
      final shown = {for (final s in DockSlot.values) s: _shownSize(s)};
      shown.forEach((s, size) => _liveSizes[s]!.value = size);
      _rawSize = n.value;
    }
    _rawSize += delta;
    var room = _dockRoomY;
    if (slot != DockSlot.bottom) {
      final other = slot == DockSlot.left ? DockSlot.right : DockSlot.left;
      room = _dockRoomX - (_isOpen(other) ? _liveSizes[other]!.value : 0);
    }
    n.value = PaneLayout.clampDockSize(slot, math.min(_rawSize, room));
  }

  void _endResize(DockSlot slot) {
    _resizing = null;
    widget.onSetDockSize(slot, _liveSizes[slot]!.value);
  }

  Widget _sizedDock(DockSlot slot, Widget dock) => ListenableBuilder(
    listenable: slot == DockSlot.bottom
        ? _liveSizes[slot]!
        : Listenable.merge([
            _liveSizes[DockSlot.left],
            _liveSizes[DockSlot.right],
          ]),
    child: dock,
    builder: (context, child) => slot == DockSlot.bottom
        ? SizedBox(height: _shownSize(slot), child: child)
        : SizedBox(width: _shownSize(slot), child: child),
  );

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

  Widget _buildRail(DockSlot slot) {
    return DockRail(
      key: Key('dock_rail_${slot.name}'),
      slot: slot,
      panes: widget.layout.panesIn(slot),
      openPanes: widget.layout.shownPanesIn(slot),
      onToggle: () => widget.onToggleDock(slot),
      // Like a toggle, but a tab behind another one first comes to the front.
      onSelectPane: (pane) {
        if (widget.layout.activePaneIn(slot) == pane) {
          widget.onMinimizePane?.call(pane);
        } else if (widget.onShowOnlyPane != null) {
          widget.onShowOnlyPane!(pane);
        } else {
          widget.onSelectPane(pane);
        }
      },
      onMovePane: widget.onMovePane,
      onDragStarted: () => _setDragging(true),
      onDragEnded: () => _setDragging(false),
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

    // Built out here so that resizing the window doesn't rebuild the panes.
    final docks = {
      for (final slot in DockSlot.values)
        if (_isOpen(slot))
          slot: RepaintBoundary(
            child: _buildDock(slot, layout.shownPanesIn(slot)),
          ),
    };
    final leftRail = layout.panesIn(DockSlot.left).isEmpty
        ? null
        : _buildRail(DockSlot.left);
    final rightRail = layout.panesIn(DockSlot.right).isEmpty
        ? null
        : _buildRail(DockSlot.right);

    Widget buildBody() => Column(
      children: [
        Expanded(
          child: Row(
            children: [
              ?leftRail,
              if (docks.containsKey(DockSlot.left)) ...[
                _sizedDock(DockSlot.left, docks[DockSlot.left]!),
                DockSplitter(
                  key: const Key('dock_splitter_left'),
                  axis: Axis.horizontal,
                  onDrag: (dx) => _dragResize(DockSlot.left, dx),
                  onDragEnd: () => _endResize(DockSlot.left),
                ),
              ],
              // Keyed so its state survives docks appearing beside it.
              Expanded(key: const ValueKey('dock_center'), child: widget.center),
              if (docks.containsKey(DockSlot.right)) ...[
                DockSplitter(
                  key: const Key('dock_splitter_right'),
                  axis: Axis.horizontal,
                  onDrag: (dx) => _dragResize(DockSlot.right, -dx),
                  onDragEnd: () => _endResize(DockSlot.right),
                ),
                _sizedDock(DockSlot.right, docks[DockSlot.right]!),
              ],
              ?rightRail,
            ],
          ),
        ),
        if (docks.containsKey(DockSlot.bottom)) ...[
          DockSplitter(
            key: const Key('dock_splitter_bottom'),
            axis: Axis.vertical,
            onDrag: (dy) => _dragResize(DockSlot.bottom, -dy),
            onDragEnd: () => _endResize(DockSlot.bottom),
          ),
          _sizedDock(DockSlot.bottom, docks[DockSlot.bottom]!),
        ],
      ],
    );

    return Column(
      children: [
        Expanded(
          child: Stack(
            children: [
              LayoutBuilder(
                builder: (context, box) {
                  _measureRoom(box);
                  return buildBody();
                },
              ),
              if (_dragging)
                for (final slot in DockSlot.values) _buildEdgeDropZone(slot),
            ],
          ),
        ),
        DockStatusBar(
          info: widget.statusInfo,
          controls: layout.panesIn(DockSlot.bottom).isEmpty
              ? null
              : _buildRail(DockSlot.bottom),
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
