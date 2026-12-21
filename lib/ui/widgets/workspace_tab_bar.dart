import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:smart_vcs_kit/smart_vcs_kit.dart';

import '../../state/git_controller.dart';

/// Browser-style strip of open tabs (repositories, editors, diffs, and
/// "New Tab" start pages) with a trailing "+" button, overflow scroll arrows,
/// mouse-wheel scrolling, drag-to-reorder, middle-click close, and a full
/// right-click tab context menu.
class WorkspaceTabBar extends StatefulWidget {
  const WorkspaceTabBar({
    super.key,
    required this.controller,
    this.newTabShortcutLabel = 'Ctrl+T',
  });

  final GitController controller;
  final String newTabShortcutLabel;

  static const double height = 34;

  @override
  State<WorkspaceTabBar> createState() => _WorkspaceTabBarState();
}

class _WorkspaceTabBarState extends State<WorkspaceTabBar> {
  final ScrollController _scroll = ScrollController();
  final Map<Object, GlobalKey> _tabKeys = {};

  bool _overflowing = false;
  bool _canScrollBack = false;
  bool _canScrollForward = false;
  Object? _lastActiveKey;
  int _lastTabCount = 0;

  GitController get controller => widget.controller;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_updateScrollState);
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _updateScrollState() {
    if (!_scroll.hasClients || !_scroll.position.hasContentDimensions) return;
    final pos = _scroll.position;
    final overflowing = pos.maxScrollExtent > 0.5;
    final back = overflowing && pos.pixels > pos.minScrollExtent + 0.5;
    final forward = overflowing && pos.pixels < pos.maxScrollExtent - 0.5;
    if (overflowing != _overflowing ||
        back != _canScrollBack ||
        forward != _canScrollForward) {
      setState(() {
        _overflowing = overflowing;
        _canScrollBack = back;
        _canScrollForward = forward;
      });
    }
  }

  void _scrollBy(double delta) {
    if (!_scroll.hasClients) return;
    final pos = _scroll.position;
    final target = (pos.pixels + delta).clamp(
      pos.minScrollExtent,
      pos.maxScrollExtent,
    );
    _scroll.animateTo(
      target,
      duration: const Duration(milliseconds: 160),
      curve: Curves.easeOut,
    );
  }

  void _page(int direction) {
    if (!_scroll.hasClients) return;
    _scrollBy(direction * _scroll.position.viewportDimension * 0.7);
  }

  void _onPointerSignal(PointerSignalEvent event) {
    if (event is! PointerScrollEvent || !_overflowing) return;
    final d = event.scrollDelta;
    final delta = d.dx.abs() > d.dy.abs() ? d.dx : d.dy;
    if (delta == 0) return;
    GestureBinding.instance.pointerSignalResolver.register(event, (_) {
      if (!_scroll.hasClients) return;
      final pos = _scroll.position;
      _scroll.jumpTo(
        (pos.pixels + delta).clamp(pos.minScrollExtent, pos.maxScrollExtent),
      );
    });
  }

  void _scheduleRevealActive() {
    final idx = controller.activeTabIndex;
    final count = controller.entries.length;
    final activeKey = idx >= 0 && idx < count ? controller.tabKey(idx) : null;
    final changed = activeKey != _lastActiveKey || count != _lastTabCount;
    _lastActiveKey = activeKey;
    _lastTabCount = count;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _updateScrollState();
      if (changed && activeKey != null) _revealTab(activeKey, attempt: 0);
    });
  }

  void _revealTab(Object tabKey, {required int attempt}) {
    if (!mounted || !_scroll.hasClients) return;
    final pos = _scroll.position;
    final ro = _tabKeys[tabKey]?.currentContext?.findRenderObject();
    if (ro == null || !ro.attached) {
      final index = [
        for (var i = 0; i < controller.entries.length; i++)
          controller.tabKey(i),
      ].indexOf(tabKey);
      if (index == -1 || attempt >= 3) return;
      final count = controller.entries.length;
      final total = pos.maxScrollExtent + pos.viewportDimension;
      final estimate =
          total * (index + 0.5) / count - pos.viewportDimension / 2;
      _scroll.jumpTo(estimate.clamp(pos.minScrollExtent, pos.maxScrollExtent));
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _revealTab(tabKey, attempt: attempt + 1),
      );
      return;
    }
    final viewport = RenderAbstractViewport.maybeOf(ro);
    if (viewport == null) return;
    final atEnd = viewport.getOffsetToReveal(ro, 1.0).offset;
    final atStart = viewport.getOffsetToReveal(ro, 0.0).offset;
    final lo = atEnd < atStart ? atEnd : atStart;
    final hi = atEnd < atStart ? atStart : atEnd;
    final target = pos.pixels
        .clamp(lo, hi)
        .clamp(pos.minScrollExtent, pos.maxScrollExtent);
    if ((target - pos.pixels).abs() <= 0.5) return;
    if (attempt > 0) {
      _scroll.jumpTo(target);
    } else {
      _scroll.animateTo(
        target,
        duration: const Duration(milliseconds: 160),
        curve: Curves.easeOut,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final entries = controller.entries;

    final live = {for (var i = 0; i < entries.length; i++) controller.tabKey(i)};
    _tabKeys.removeWhere((k, _) => !live.contains(k));
    _scheduleRevealActive();

    return Container(
      height: WorkspaceTabBar.height,
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
      decoration: BoxDecoration(
        color: theme.scaffoldBackgroundColor,
        border: Border(bottom: BorderSide(color: theme.dividerColor)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_overflowing)
            _ScrollArrow(
              key: const Key('tabs_scroll_back'),
              icon: Icons.chevron_left,
              tooltip: 'Scroll Tabs Left',
              onPressed: _canScrollBack ? () => _page(-1) : null,
            ),
          Flexible(
            child: NotificationListener<ScrollMetricsNotification>(
              onNotification: (_) {
                _updateScrollState();
                return false;
              },
              child: Listener(
                onPointerSignal: _onPointerSignal,
                child: ScrollConfiguration(
                  behavior: ScrollConfiguration.of(
                    context,
                  ).copyWith(scrollbars: false),
                  child: ReorderableListView.builder(
                    scrollController: _scroll,
                    shrinkWrap: true,
                    scrollDirection: Axis.horizontal,
                    buildDefaultDragHandles: false,
                    itemCount: entries.length,
                    onReorderItem: controller.moveTab,
                    proxyDecorator: (child, index, animation) => Material(
                      type: MaterialType.transparency,
                      child: Opacity(opacity: 0.85, child: child),
                    ),
                    itemBuilder: (context, index) {
                      final repo = controller.repoTabAt(index);
                      final editor = controller.editorAt(index);
                      final diff = controller.diffTabAt(index);
                      final key = controller.tabKey(index);
                      final dirtyCount = repo == null
                          ? 0
                          : repo.files.where((f) => !f.isIgnored).length;
                      return ReorderableDragStartListener(
                        key: ValueKey(key),
                        index: index,
                        child: KeyedSubtree(
                          key: _tabKeys.putIfAbsent(key, GlobalKey.new),
                          child: _WorkspaceTab(
                            title: controller.tabTitle(index),
                            tooltip:
                                controller.tabTooltip(index) ?? 'Start page',
                            icon: editor != null
                                ? Icons.edit_note
                                : diff != null
                                    ? Icons.difference_outlined
                                    : repo == null
                                        ? Icons.home_outlined
                                        : Icons.folder_special_outlined,
                            dirtyCount: dirtyCount,
                            unsaved: editor?.isDirty ?? false,
                            isBusy: repo?.isBusy ?? false,
                            isActive: index == controller.activeTabIndex,
                            onSelect: () => controller.setActiveTab(index),
                            onClose: () => controller.closeTab(index),
                            onContextMenu: (pos) =>
                                _showTabMenu(context, index, pos),
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ),
            ),
          ),
          if (_overflowing)
            _ScrollArrow(
              key: const Key('tabs_scroll_forward'),
              icon: Icons.chevron_right,
              tooltip: 'Scroll Tabs Right',
              onPressed: _canScrollForward ? () => _page(1) : null,
            ),
          Padding(
            padding: const EdgeInsets.only(left: 2),
            child: Tooltip(
              message: 'New Tab (${widget.newTabShortcutLabel})',
              child: InkWell(
                key: const Key('new_tab_button'),
                onTap: controller.openNewTab,
                customBorder: RoundedSuperellipseBorder(
                  borderRadius: BorderRadius.circular(9),
                ),
                child: SizedBox(
                  width: 26,
                  child: Icon(
                    Icons.add,
                    size: 16,
                    color: theme.colorScheme.onSurface.withValues(alpha: 0.7),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _showTabMenu(BuildContext context, int index, Offset position) {
    final count = controller.entries.length;
    final repo = controller.repoTabAt(index);
    final editor = controller.editorAt(index);
    final path = repo?.repoRoot ?? editor?.fullPath;

    ContextMenuHost.maybeOf(context)?.show(position, [
      ContextMenuItem(
        icon: Icons.first_page,
        label: 'Bring to Front',
        onPressed: index > 0 ? () => controller.bringTabToFront(index) : null,
      ),
      ContextMenuItem(
        icon: Icons.last_page,
        label: 'Send to Back',
        onPressed:
            index < count - 1 ? () => controller.sendTabToBack(index) : null,
      ),
      ContextMenuItem(
        icon: Icons.chevron_left,
        label: 'Move Left',
        onPressed: index > 0 ? () => controller.moveTab(index, index - 1) : null,
      ),
      ContextMenuItem(
        icon: Icons.chevron_right,
        label: 'Move Right',
        onPressed:
            index < count - 1 ? () => controller.moveTab(index, index + 1) : null,
      ),
      if (path != null) ...[
        const MenuSeparator(),
        ContextMenuItem(
          icon: Icons.copy,
          label: 'Copy Path',
          onPressed: () => Clipboard.setData(ClipboardData(text: path)),
        ),
        ContextMenuItem(
          icon: Icons.folder_open_outlined,
          label: 'Reveal in File Manager',
          onPressed: () => DesktopUtils.revealInFileManager(path),
        ),
      ],
      const MenuSeparator(),
      ContextMenuItem(
        icon: Icons.add,
        label: 'New Tab',
        onPressed: controller.openNewTab,
      ),
      const MenuSeparator(),
      ContextMenuItem(
        icon: Icons.close,
        label: 'Close Tab',
        onPressed: () => controller.closeTab(index),
      ),
      ContextMenuItem(
        label: 'Close Other Tabs',
        icon: Icons.tab_unselected,
        onPressed: count > 1 ? () => controller.closeOtherTabs(index) : null,
      ),
      ContextMenuItem(
        label: 'Close Tabs to the Right',
        icon: Icons.keyboard_tab,
        onPressed:
            index < count - 1 ? () => controller.closeTabsToRight(index) : null,
      ),
    ]);
  }
}

class _ScrollArrow extends StatelessWidget {
  const _ScrollArrow({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final onSurface = Theme.of(context).colorScheme.onSurface;
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onPressed,
        customBorder: RoundedSuperellipseBorder(
          borderRadius: BorderRadius.circular(9),
        ),
        child: SizedBox(
          width: 22,
          child: Icon(
            icon,
            size: 16,
            color: onSurface.withValues(alpha: onPressed == null ? 0.25 : 0.75),
          ),
        ),
      ),
    );
  }
}

class _WorkspaceTab extends StatefulWidget {
  const _WorkspaceTab({
    required this.title,
    required this.tooltip,
    required this.icon,
    required this.dirtyCount,
    this.unsaved = false,
    required this.isBusy,
    required this.isActive,
    required this.onSelect,
    required this.onClose,
    required this.onContextMenu,
  });

  final String title;
  final String tooltip;
  final IconData icon;
  final int dirtyCount;
  final bool unsaved;
  final bool isBusy;
  final bool isActive;
  final VoidCallback onSelect;
  final VoidCallback onClose;
  final ValueChanged<Offset> onContextMenu;

  @override
  State<_WorkspaceTab> createState() => _WorkspaceTabState();
}

class _WorkspaceTabState extends State<_WorkspaceTab> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final onSurface = theme.colorScheme.onSurface;
    final active = widget.isActive;
    final primary = theme.colorScheme.primary;
    final Color background;
    final Color foreground;
    final Color borderColor;
    if (active) {
      background = Color.alphaBlend(
        primary.withValues(alpha: _hovered ? 0.10 : 0.07),
        theme.cardColor,
      );
      foreground = onSurface;
      borderColor = primary.withValues(alpha: 0.45);
    } else {
      background = onSurface.withValues(alpha: _hovered ? 0.09 : 0.045);
      foreground = onSurface.withValues(alpha: _hovered ? 0.78 : 0.55);
      borderColor = Colors.transparent;
    }

    return Padding(
      padding: const EdgeInsets.only(right: 4),
      child: MouseRegion(
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: Listener(
          onPointerDown: (e) {
            if (e.buttons == kMiddleMouseButton) widget.onClose();
          },
          child: Tooltip(
            message: widget.tooltip,
            waitDuration: const Duration(milliseconds: 700),
            child: GestureDetector(
              onTap: widget.onSelect,
              onSecondaryTapDown: (d) => widget.onContextMenu(d.globalPosition),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 120),
                constraints: const BoxConstraints(minWidth: 90, maxWidth: 230),
                padding: const EdgeInsets.only(left: 11, right: 4),
                decoration: ShapeDecoration(
                  color: background,
                  shape: RoundedSuperellipseBorder(
                    borderRadius: BorderRadius.circular(9),
                    side: BorderSide(color: borderColor),
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (widget.isBusy)
                      SizedBox(
                        width: 12,
                        height: 12,
                        child: CircularProgressIndicator(
                          strokeWidth: 1.5,
                          color: foreground,
                        ),
                      )
                    else
                      Icon(
                        widget.icon,
                        size: 13,
                        color: active ? primary : foreground,
                      ),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        widget.title,
                        key: const Key('tab_title'),
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          color: foreground,
                          fontWeight: widget.unsaved
                              ? FontWeight.bold
                              : FontWeight.normal,
                        ),
                      ),
                    ),
                    if (widget.dirtyCount > 0) ...[
                      const SizedBox(width: 5),
                      Text(
                        '${widget.dirtyCount}',
                        style: TextStyle(
                          fontSize: 10.5,
                          color: active ? primary : foreground,
                        ),
                      ),
                    ],
                    const SizedBox(width: 4),
                    if (widget.unsaved && !_hovered)
                      SizedBox(
                        key: const Key('tab_unsaved_marker'),
                        width: 18,
                        height: 18,
                        child: Tooltip(
                          message: 'Unsaved changes',
                          child: Icon(
                            Icons.circle,
                            size: 8,
                            color: active ? primary : foreground,
                          ),
                        ),
                      )
                    else
                      _TabCloseButton(
                        visible: active || _hovered,
                        color: foreground,
                        onPressed: widget.onClose,
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _TabCloseButton extends StatelessWidget {
  const _TabCloseButton({
    required this.visible,
    required this.color,
    required this.onPressed,
  });

  final bool visible;
  final Color color;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: 'Close Tab',
      child: InkWell(
        onTap: onPressed,
        borderRadius: BorderRadius.circular(99),
        child: SizedBox(
          width: 18,
          height: 18,
          child: Opacity(
            opacity: visible ? 1 : 0,
            child: Icon(Icons.close, size: 13, color: color),
          ),
        ),
      ),
    );
  }
}
