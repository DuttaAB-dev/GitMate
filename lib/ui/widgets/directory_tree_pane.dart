import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:smart_vcs_kit/smart_vcs_kit.dart';

import '../../state/git_controller.dart';
import '../../state/repo_tree.dart';
import '../dialogs/folder_actions.dart';

class DirectoryTreePane extends StatefulWidget {
  const DirectoryTreePane({
    super.key,
    required this.controller,
    required this.tab,
    this.onCollapse,
  });

  final GitController controller;
  final RepoTabState tab;

  /// Hides the pane; shown as a button at the leading edge of the header.
  final VoidCallback? onCollapse;

  @override
  State<DirectoryTreePane> createState() => _DirectoryTreePaneState();
}

class _DirectoryTreePaneState extends State<DirectoryTreePane> {
  final Set<String> _expandedPaths = {''};
  final TextEditingController _searchCtrl = TextEditingController();
  String _searchQuery = '';
  bool _onlyChangedFolders = false;
  int _expandedVersion = 0;
  final ScrollController _vScroll = ScrollController();
  final ScrollController _hScroll = ScrollController();

  @override
  void dispose() {
    _searchCtrl.dispose();
    _vScroll.dispose();
    _hScroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tree = widget.tab.directoryTree;
    final headerButtonStyle = IconButton.styleFrom(
      hoverColor: hoverFillOf(theme),
      highlightColor: hoverFillOf(theme),
    );

    return Container(
      color: theme.cardColor,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            height: 40,
            padding: EdgeInsets.only(
              left: widget.onCollapse != null ? 4 : 8,
              right: 6,
            ),
            decoration: BoxDecoration(
              border: Border(bottom: BorderSide(color: theme.dividerColor)),
            ),
            child: Row(
              children: [
                if (widget.onCollapse != null) ...[
                  IconButton(
                    key: const Key('collapse_directories_pane_button'),
                    style: headerButtonStyle,
                    tooltip: 'Hide Project Pane',
                    icon: const Icon(Icons.chevron_left, size: 16),
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints.tightFor(
                      width: 26,
                      height: 26,
                    ),
                    onPressed: widget.onCollapse,
                  ),
                  const SizedBox(width: 2),
                ],
                Expanded(
                  child: SizedBox(
                    height: 28,
                    child: TextField(
                      key: const Key('project_tree_search'),
                      controller: _searchCtrl,
                      style: const TextStyle(fontSize: 12),
                      decoration: InputDecoration(
                        fillColor: Theme.of(context).scaffoldBackgroundColor,
                        hintText: 'Search files and folders...',
                        prefixIcon: const Icon(Icons.search, size: 15),
                        suffixIcon: _searchQuery.isEmpty
                            ? null
                            : IconButton(
                                icon: const Icon(Icons.close, size: 14),
                                padding: EdgeInsets.zero,
                                tooltip: 'Clear search',
                                onPressed: () {
                                  _searchCtrl.clear();
                                  setState(() => _searchQuery = '');
                                },
                              ),
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 0,
                        ),
                      ),
                      onChanged: (v) =>
                          setState(() => _searchQuery = v.trim().toLowerCase()),
                    ),
                  ),
                ),
                const SizedBox(width: 4),
                Tooltip(
                  message: _onlyChangedFolders
                      ? 'Showing folders with changes (click for all)'
                      : 'Showing all folders (click for changed only)',
                  child: IconButton(
                    style: headerButtonStyle,
                    icon: Icon(
                      _onlyChangedFolders
                          ? Icons.filter_alt
                          : Icons.filter_alt_outlined,
                      size: 16,
                      color: _onlyChangedFolders
                          ? theme.colorScheme.primary
                          : null,
                    ),
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints.tightFor(
                      width: 26,
                      height: 26,
                    ),
                    onPressed: () {
                      setState(() {
                        _onlyChangedFolders = !_onlyChangedFolders;
                      });
                    },
                  ),
                ),
                Tooltip(
                  message: widget.tab.includeSubdirectories
                      ? 'Including subdirectories (recursive)'
                      : 'Direct children only',
                  child: IconButton(
                    style: headerButtonStyle,
                    icon: Icon(
                      widget.tab.includeSubdirectories
                          ? Icons.subdirectory_arrow_right
                          : Icons.folder_open,
                      size: 16,
                      color: widget.tab.includeSubdirectories
                          ? theme.colorScheme.primary
                          : null,
                    ),
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints.tightFor(
                      width: 26,
                      height: 26,
                    ),
                    onPressed: () =>
                        widget.controller.toggleIncludeSubdirectories(
                          widget.tab,
                        ),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: LayoutBuilder(
              builder: (context, box) {
                final rows = _visibleRows(tree);
                final needed = _contentWidth(context, rows);
                final scrollsSideways = needed > box.maxWidth;
                return Scrollbar(
                  controller: _vScroll,
                  notificationPredicate: (n) => n.depth == 1,
                  child: Scrollbar(
                    controller: _hScroll,
                    child: SingleChildScrollView(
                      key: const Key('project_tree_hscroll'),
                      controller: _hScroll,
                      scrollDirection: Axis.horizontal,
                      child: SizedBox(
                        width: math.max(needed, box.maxWidth),
                        height: box.maxHeight,
                        child: ScrollConfiguration(
                          behavior: ScrollConfiguration.of(
                            context,
                          ).copyWith(scrollbars: false),
                          child: ListView.builder(
                            controller: _vScroll,
                            padding: EdgeInsets.only(
                              top: 4,
                              bottom: scrollsSideways ? 14 : 4,
                            ),
                            itemCount: rows.length,
                            itemExtent: _rowHeight,
                            itemBuilder: (context, i) =>
                                _buildRow(rows[i], theme),
                          ),
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  static const double _rowHeight = 27;

  static const TextStyle _nameStyle = TextStyle(fontSize: 12.5);
  static const TextStyle _pillStyle = TextStyle(
    fontSize: 10.5,
    fontWeight: FontWeight.w600,
  );

  double? _widthCache;
  Object? _widthKey;

  /// Width the widest visible row needs to show its name in full, so the
  /// tree can scroll sideways instead of cutting names off. Mirrors the
  /// layout in [_buildRow]; measured with the bold (selected) weight so a
  /// selected row fits too.
  double _contentWidth(BuildContext context, List<_TreeRow> rows) {
    final base = DefaultTextStyle.of(context).style;
    final scaler = MediaQuery.textScalerOf(context);
    final key = (rows, base, scaler);
    if (_widthCache != null && _widthKey == key) return _widthCache!;
    final painter = TextPainter(
      textDirection: TextDirection.ltr,
      textScaler: scaler,
      maxLines: 1,
    );
    double measure(String text, TextStyle style) {
      painter.text = TextSpan(text: text, style: base.merge(style));
      painter.layout();
      return painter.width;
    }

    double pill(int count) => 4 + 10 + 2 + measure('$count', _pillStyle);
    var widest = 0.0;
    for (final row in rows) {
      final node = row.node;
      var w =
          6 +
          row.depth * 14.0 +
          18 +
          15 +
          6 +
          measure(node.name, _nameStyle.copyWith(fontWeight: FontWeight.w600)) +
          8;
      if (node.conflictCount > 0) w += pill(node.conflictCount);
      if (node.dirtyCount > 0) w += pill(node.dirtyCount);
      widest = math.max(widest, w);
    }
    painter.dispose();
    _widthKey = key;
    // A little slack so the name never ellipsizes on rounding.
    return _widthCache = widest.ceilToDouble() + 2;
  }

  List<_TreeRow>? _rowsCache;
  Object? _rowsKey;

  /// Rows currently visible (expanded ancestors), flattened in display
  /// order. Memoized so only visible rows are built while scrolling.
  List<_TreeRow> _visibleRows(RepoTreeNode tree) {
    final q = _searchQuery;
    final key = (tree, _expandedVersion, _onlyChangedFolders, q);
    if (_rowsCache != null && _rowsKey == key) return _rowsCache!;

    bool matches(RepoTreeNode node) {
      if (q.isEmpty) return true;
      if (node.name.toLowerCase().contains(q)) return true;
      return node.children.any(matches);
    }

    final rows = <_TreeRow>[];
    void walk(RepoTreeNode node, int depth) {
      final children = node.children
          .where((c) => (!_onlyChangedFolders || c.hasChanges) && matches(c))
          .toList();
      final expanded =
          q.isNotEmpty || _expandedPaths.contains(node.relativePath);
      rows.add(_TreeRow(node, depth, children.isNotEmpty, expanded));
      if (expanded) {
        for (final child in children) {
          walk(child, depth + 1);
        }
      }
    }

    walk(tree, 0);
    _rowsCache = rows;
    _rowsKey = key;
    return rows;
  }

  void _toggleExpanded(String path) {
    setState(() {
      if (!_expandedPaths.remove(path)) _expandedPaths.add(path);
      _expandedVersion++;
    });
  }

  /// Opens or closes [node] and every folder below it.
  void _setAllExpanded(RepoTreeNode node, bool expanded) {
    void walk(RepoTreeNode n) {
      if (expanded) {
        if (n.children.isNotEmpty) _expandedPaths.add(n.relativePath);
      } else if (!n.isRoot) {
        _expandedPaths.remove(n.relativePath);
      }
      n.children.forEach(walk);
    }

    setState(() {
      walk(node);
      _expandedVersion++;
    });
  }

  void _showMenu(Offset position, _TreeRow row) {
    ContextMenuItem item(AppMenuCommand c) => ContextMenuItem(
      label: c.label,
      icon: c.icon,
      onPressed: c.onPressed,
    );
    final commands = folderCommands(
      context,
      controller: widget.controller,
      tab: widget.tab,
      dirPath: row.node.relativePath,
    ).where((c) => c.onPressed != null).toList();
    // The last two, reveal and copy, always apply.
    final onChanges = commands.sublist(0, commands.length - 2);
    ContextMenuHost.maybeOf(context)?.show(position, [
      ...onChanges.map(item),
      if (onChanges.isNotEmpty) const MenuSeparator(),
      // Searching shows every match, whatever is open.
      if (row.hasChildren && _searchQuery.isEmpty) ...[
        ContextMenuItem(
          label: 'Expand All',
          icon: Icons.unfold_more,
          onPressed: () => _setAllExpanded(row.node, true),
        ),
        ContextMenuItem(
          label: 'Collapse All',
          icon: Icons.unfold_less,
          onPressed: () => _setAllExpanded(row.node, false),
        ),
        const MenuSeparator(),
      ],
      ...commands.sublist(commands.length - 2).map(item),
    ]);
  }

  Widget _buildRow(_TreeRow row, ThemeData theme) {
    final node = row.node;
    final depth = row.depth;
    final isExpanded = row.isExpanded;
    final hasChildren = row.hasChildren;
    final isSelected = widget.tab.selectedDirPath == node.relativePath;

    return GestureDetector(
      onSecondaryTapDown: (d) => _showMenu(d.globalPosition, row),
      child: HoverSurface(
        onTap: () => widget.controller.selectDirectory(
          widget.tab,
          node.relativePath,
        ),
        borderRadius: BorderRadius.zero,
        color: isSelected
            ? theme.colorScheme.primary.withValues(alpha: 0.16)
            : null,
        child: CustomPaint(
          painter: SubtreeLinesPainter(
            depth: depth,
            color: theme.colorScheme.onSurface.withValues(alpha: 0.2),
          ),
          child: Container(
            height: _rowHeight,
            padding: EdgeInsets.only(left: 6.0 + depth * 14.0, right: 8),
            child: Row(
              children: [
                SizedBox(
                  width: 18,
                  height: 18,
                  child: hasChildren
                      ? GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () => _toggleExpanded(node.relativePath),
                          child: Icon(
                            isExpanded
                                ? Icons.keyboard_arrow_down
                                : Icons.keyboard_arrow_right,
                            size: 16,
                          ),
                        )
                      : const SizedBox.shrink(),
                ),
                Icon(
                  node.isRoot
                      ? Icons.inventory_2_outlined
                      : (isExpanded ? Icons.folder_open : Icons.folder_outlined),
                  size: 15,
                  color: node.conflictCount > 0
                      ? const Color(0xFFD29922)
                      : node.dirtyCount > 0
                      ? theme.colorScheme.primary
                      : theme.textTheme.bodySmall?.color?.withValues(alpha: 0.75),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    node.name,
                    overflow: TextOverflow.ellipsis,
                    style: _nameStyle.copyWith(
                      fontWeight: isSelected ? FontWeight.w600 : FontWeight.normal,
                    ),
                  ),
                ),
                if (node.conflictCount > 0)
                  _CountPill(
                    count: node.conflictCount,
                    color: const Color(0xFFD29922),
                  ),
                if (node.dirtyCount > 0) ...[
                  const SizedBox(width: 4),
                  _CountPill(
                    count: node.dirtyCount,
                    color: theme.colorScheme.primary,
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Draws a row's part of the lines that mark open subtrees: one below the
/// arrow of each folder the row is inside of.
@visibleForTesting
class SubtreeLinesPainter extends CustomPainter {
  const SubtreeLinesPainter({required this.depth, required this.color});

  final int depth;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = color;
    for (var level = 0; level < depth; level++) {
      // The middle of the 18px arrow of the folder at [level].
      final x = 6 + level * 14.0 + 9;
      canvas.drawRect(Rect.fromLTWH(x - 0.5, 0, 1, size.height), paint);
    }
  }

  @override
  bool shouldRepaint(SubtreeLinesPainter old) =>
      old.depth != depth || old.color != color;
}

class _TreeRow {
  const _TreeRow(this.node, this.depth, this.hasChildren, this.isExpanded);

  final RepoTreeNode node;
  final int depth;
  final bool hasChildren;
  final bool isExpanded;
}

class _CountPill extends StatelessWidget {
  const _CountPill({required this.count, required this.color});

  final int count;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withValues(alpha: 0.45)),
      ),
      child: Text(
        '$count',
        style: TextStyle(
          fontSize: 10.5,
          fontWeight: FontWeight.w600,
          color: color,
        ),
      ),
    );
  }
}
