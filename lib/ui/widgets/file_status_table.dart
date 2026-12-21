import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:smart_vcs_kit/smart_vcs_kit.dart';

import '../../models/git_models.dart';
import '../../state/git_controller.dart';

/// Centre file status table with green-plus [StageCheckbox], two-letter `XY`
/// status badges, search/filter toolbar, sortable columns, keyboard navigation,
/// and right-click context menu.
class FileStatusTable extends StatefulWidget {
  const FileStatusTable({
    super.key,
    required this.controller,
    required this.tab,
    this.onStageLines,
    this.onOpenHistory,
    this.onOpenBlame,
    this.onOpenInEditor,
    this.onResolveConflict,
  });

  final GitController controller;
  final RepoTabState tab;
  final void Function(GitFileStatus file)? onStageLines;
  final void Function(GitFileStatus file)? onOpenHistory;
  final void Function(GitFileStatus file)? onOpenBlame;
  final void Function(GitFileStatus file)? onOpenInEditor;
  final void Function(GitFileStatus file)? onResolveConflict;

  @override
  State<FileStatusTable> createState() => _FileStatusTableState();
}

class _FileStatusTableState extends State<FileStatusTable> {
  final TextEditingController _searchCtrl = TextEditingController();
  final FocusNode _tableFocus = FocusNode();
  String? _contextTargetPath;

  @override
  void initState() {
    super.initState();
    _searchCtrl.text = widget.tab.searchQuery;
  }

  @override
  void didUpdateWidget(covariant FileStatusTable oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.tab != widget.tab &&
        _searchCtrl.text != widget.tab.searchQuery) {
      _searchCtrl.text = widget.tab.searchQuery;
    }
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    _tableFocus.dispose();
    super.dispose();
  }

  bool? _headerStageState(List<GitFileStatus> files) {
    final stageable = files.where((f) => !f.isIgnored).toList();
    if (stageable.isEmpty) return false;
    var staged = 0;
    var partial = 0;
    for (final f in stageable) {
      final s = f.stageState;
      if (s == true) staged++;
      if (s == null) partial++;
    }
    if (staged == stageable.length) return true;
    if (staged > 0 || partial > 0) return null;
    return false;
  }

  Future<void> _onHeaderCheckbox(bool stageAll) async {
    final files = widget.tab.filteredFiles
        .where((f) => !f.isIgnored)
        .map((f) => f.path)
        .toList();
    if (files.isEmpty) return;
    if (stageAll) {
      await widget.controller.stageFiles(widget.tab, files);
    } else {
      await widget.controller.unstageFiles(widget.tab, files);
    }
  }

  Future<void> _confirmDiscard(List<GitFileStatus> files) async {
    if (files.isEmpty) return;
    final preview = files.take(8).map((f) => '• ${f.path}').join('\n');
    final extra = files.length > 8 ? '\n…and ${files.length - 8} more.' : '';
    final ok = await showAppConfirmDialog(
      context,
      title: 'Discard changes?',
      message:
          'This will permanently discard local changes in '
          '${files.length} file${files.length == 1 ? '' : 's'}:\n\n'
          '$preview$extra',
      confirmLabel: 'Discard',
      destructive: true,
    );
    if (ok) {
      await widget.controller.discardFiles(widget.tab, files);
    }
  }

  Future<void> _promptRename(GitFileStatus file) async {
    final ctrl = TextEditingController(text: file.path);
    final newPath = await showDialog<String>(
      context: context,
      builder: (ctx) => AppDialog(
        title: 'Rename / Move',
        icon: Icons.drive_file_rename_outline,
        width: 440,
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(ctrl.text.trim()),
            child: const Text('Rename'),
          ),
        ],
        child: TextField(
          controller: ctrl,
          autofocus: true,
          style: AppTheme.monoStyle(fontSize: 12.5),
          decoration: const InputDecoration(labelText: 'New path'),
          onSubmitted: (v) => Navigator.of(ctx).pop(v.trim()),
        ),
      ),
    );
    ctrl.dispose();
    if (newPath != null && newPath.isNotEmpty && newPath != file.path) {
      await widget.controller.renameFile(widget.tab, file.path, newPath);
    }
  }

  Future<void> _confirmDelete(List<GitFileStatus> files) async {
    if (files.isEmpty) return;
    final ok = await showAppConfirmDialog(
      context,
      title: 'Delete files?',
      message:
          'Delete ${files.length} file${files.length == 1 ? '' : 's'} from disk?\n\n'
          '${files.take(8).map((f) => '• ${f.path}').join('\n')}',
      confirmLabel: 'Delete',
      destructive: true,
    );
    if (ok) {
      await widget.controller.deleteFiles(
        widget.tab,
        files.map((f) => f.path).toList(),
      );
    }
  }

  List<PopupMenuEntry<String>> _buildMenu(GitFileStatus file) {
    final tab = widget.tab;
    final selected = tab.selectedPaths.contains(file.path)
        ? tab.files.where((f) => tab.selectedPaths.contains(f.path)).toList()
        : [file];
    final ext = p.extension(file.path);
    final dir = p.posix.dirname(file.path.replaceAll('\\', '/'));

    return [
      if (file.isConflicted)
        const PopupMenuItem(value: 'resolve', child: Text('Resolve conflict…')),
      if (file.stageState != true)
        const PopupMenuItem(value: 'stage', child: Text('Stage')),
      if (file.isStaged)
        const PopupMenuItem(value: 'unstage', child: Text('Unstage')),
      if (!file.isUntracked && !file.isIgnored)
        const PopupMenuItem(
          value: 'stage_lines',
          child: Text('Stage hunks / lines…'),
        ),
      if (!file.isIgnored)
        const PopupMenuItem(value: 'discard', child: Text('Discard changes…')),
      const PopupMenuDivider(),
      const PopupMenuItem(
        value: 'ignore_file',
        child: Text('Ignore file (.gitignore)'),
      ),
      if (ext.isNotEmpty)
        PopupMenuItem(
          value: 'ignore_ext',
          child: Text('Ignore *$ext (.gitignore)'),
        ),
      if (dir != '.' && dir.isNotEmpty)
        PopupMenuItem(
          value: 'ignore_dir',
          child: Text('Ignore $dir/ (.gitignore)'),
        ),
      const PopupMenuItem(
        value: 'ignore_local',
        child: Text('Ignore locally (info/exclude)'),
      ),
      const PopupMenuDivider(),
      if (!file.isUntracked && !file.isIgnored) ...[
        const PopupMenuItem(
          value: 'untrack',
          child: Text('Untrack (keep on disk)'),
        ),
        const PopupMenuItem(value: 'rename', child: Text('Rename / Move…')),
      ],
      PopupMenuItem(
        value: 'delete',
        child: Text(
          selected.length > 1 ? 'Delete ${selected.length} files…' : 'Delete…',
        ),
      ),
      const PopupMenuDivider(),
      const PopupMenuItem(value: 'history', child: Text('File History')),
      const PopupMenuItem(value: 'blame', child: Text('Blame')),
      const PopupMenuItem(value: 'open', child: Text('Open in Editor')),
      const PopupMenuItem(value: 'reveal', child: Text('Reveal in File Manager')),
      const PopupMenuItem(value: 'copy_path', child: Text('Copy Relative Path')),
    ];
  }

  Future<void> _handleMenuAction(String value, GitFileStatus file) async {
    final tab = widget.tab;
    final selected = tab.selectedPaths.contains(file.path)
        ? tab.files.where((f) => tab.selectedPaths.contains(f.path)).toList()
        : [file];
    final paths = selected.map((f) => f.path).toList();
    final fullPath = p.join(tab.repoRoot, file.path);

    switch (value) {
      case 'resolve':
        widget.onResolveConflict?.call(file);
      case 'stage':
        await widget.controller.stageFiles(tab, paths);
      case 'unstage':
        await widget.controller.unstageFiles(tab, paths);
      case 'stage_lines':
        widget.onStageLines?.call(file);
      case 'discard':
        await _confirmDiscard(selected);
      case 'ignore_file':
        await widget.controller.addToGitignore(tab, file.path);
      case 'ignore_ext':
        await widget.controller.addToGitignore(tab, '*${p.extension(file.path)}');
      case 'ignore_dir':
        final dir = p.posix.dirname(file.path.replaceAll('\\', '/'));
        await widget.controller.addToGitignore(tab, '$dir/');
      case 'ignore_local':
        await widget.controller.addToGitignore(
          tab,
          file.path,
          localExclude: true,
        );
      case 'untrack':
        await widget.controller.untrackFiles(tab, paths);
      case 'rename':
        await _promptRename(file);
      case 'delete':
        await _confirmDelete(selected);
      case 'history':
        widget.onOpenHistory?.call(file);
      case 'blame':
        widget.onOpenBlame?.call(file);
      case 'open':
        widget.onOpenInEditor?.call(file);
      case 'reveal':
        await DesktopUtils.revealInFileManager(fullPath);
      case 'copy_path':
        await Clipboard.setData(ClipboardData(text: paths.join('\n')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tab = widget.tab;
    final files = tab.filteredFiles;
    final headerState = _headerStageState(files);

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.space): () {
          if (_tableFocus.hasFocus) {
            widget.controller.toggleStageSelection(tab);
          }
        },
        const SingleActivator(LogicalKeyboardKey.keyA, control: true): () =>
            widget.controller.selectAllFiles(tab),
      },
      child: Focus(
        focusNode: _tableFocus,
        child: Column(
          children: [
            _buildToolbar(theme, tab, files.length),
            _buildHeader(theme, tab, headerState),
            Expanded(
              child: files.isEmpty
                  ? Center(
                      child: tab.isRefreshing
                          ? const DelayedSpinner()
                          : Text(
                              tab.files.isEmpty
                                  ? 'Working tree clean'
                                  : 'No files match the current filter',
                              style: TextStyle(
                                fontSize: 12.5,
                                color: theme.colorScheme.onSurface.withValues(
                                  alpha: 0.6,
                                ),
                              ),
                            ),
                    )
                  : ListView.builder(
                      itemCount: files.length,
                      itemExtent: 26,
                      itemBuilder: (context, i) => _FileRow(
                        file: files[i],
                        selected: tab.selectedPaths.contains(files[i].path),
                        isContextTarget: _contextTargetPath == files[i].path,
                        disabled: tab.isBusy,
                        onToggleStage: () =>
                            widget.controller.toggleStageFile(tab, files[i]),
                        onTap: () {
                          _tableFocus.requestFocus();
                          final keys = HardwareKeyboard.instance;
                          widget.controller.selectFile(
                            tab,
                            files[i].path,
                            toggle: keys.isControlPressed || keys.isMetaPressed,
                            range: keys.isShiftPressed,
                          );
                        },
                        onDoubleTap: () =>
                            widget.onOpenInEditor?.call(files[i]),
                        menuBuilder: () => _buildMenu(files[i]),
                        onMenuSelected: (v) => _handleMenuAction(v, files[i]),
                        onContextOpen: (open) {
                          setState(
                            () => _contextTargetPath = open
                                ? files[i].path
                                : null,
                          );
                        },
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildToolbar(ThemeData theme, RepoTabState tab, int count) {
    return Container(
      height: 36,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        border: Border(bottom: BorderSide(color: theme.dividerColor)),
      ),
      child: Row(
        children: [
          SizedBox(
            width: 220,
            height: 26,
            child: TextField(
              controller: _searchCtrl,
              style: const TextStyle(fontSize: 12),
              decoration: InputDecoration(
                hintText: 'Filter files…',
                prefixIcon: const Icon(Icons.search, size: 14),
                suffixIcon: _searchCtrl.text.isEmpty
                    ? null
                    : IconButton(
                        icon: const Icon(Icons.close, size: 13),
                        padding: EdgeInsets.zero,
                        onPressed: () {
                          _searchCtrl.clear();
                          widget.controller.setSearchQuery(tab, '');
                        },
                      ),
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 8,
                  vertical: 0,
                ),
                isDense: true,
              ),
              onChanged: (v) => widget.controller.setSearchQuery(tab, v),
            ),
          ),
          const SizedBox(width: 8),
          AppDropdown<GitStatusFilter>(
            value: tab.filter,
            dense: true,
            items: [
              for (final f in GitStatusFilter.values)
                AppDropdownItem(f, f.label),
            ],
            onChanged: (f) => widget.controller.setFilter(tab, f),
          ),
          const Spacer(),
          Text(
            '$count item${count == 1 ? '' : 's'}',
            style: TextStyle(
              fontSize: 11.5,
              color: theme.colorScheme.onSurface.withValues(alpha: 0.6),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildHeader(
    ThemeData theme,
    RepoTabState tab,
    bool? headerState,
  ) {
    Widget sortCol(String label, FileSortColumn col, {double? width}) {
      final active = tab.sortColumn == col;
      final content = InkWell(
        onTap: () => widget.controller.toggleSort(tab, col),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6),
          child: Row(
            children: [
              Text(
                label,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: active
                      ? theme.colorScheme.primary
                      : theme.colorScheme.onSurface.withValues(alpha: 0.75),
                ),
              ),
              if (active) ...[
                const SizedBox(width: 2),
                Icon(
                  tab.sortAscending
                      ? Icons.arrow_drop_up
                      : Icons.arrow_drop_down,
                  size: 14,
                  color: theme.colorScheme.primary,
                ),
              ],
            ],
          ),
        ),
      );
      return width != null
          ? SizedBox(width: width, child: content)
          : Expanded(child: content);
    }

    return Container(
      height: 28,
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.4),
        border: Border(bottom: BorderSide(color: theme.dividerColor)),
      ),
      child: Row(
        children: [
          SizedBox(
            width: 34,
            child: Center(
              child: StageCheckbox(
                value: headerState,
                onChanged: tab.isBusy ? null : _onHeaderCheckbox,
                tooltip: headerState == true
                    ? 'Unstage all visible files'
                    : 'Stage all visible files',
              ),
            ),
          ),
          sortCol('St', FileSortColumn.status, width: 46),
          sortCol('Name', FileSortColumn.name, width: 180),
          sortCol('Path', FileSortColumn.path),
        ],
      ),
    );
  }
}

class _FileRow extends StatefulWidget {
  const _FileRow({
    required this.file,
    required this.selected,
    required this.isContextTarget,
    required this.disabled,
    required this.onToggleStage,
    required this.onTap,
    required this.onDoubleTap,
    required this.menuBuilder,
    required this.onMenuSelected,
    required this.onContextOpen,
  });

  final GitFileStatus file;
  final bool selected;
  final bool isContextTarget;
  final bool disabled;
  final VoidCallback onToggleStage;
  final VoidCallback onTap;
  final VoidCallback onDoubleTap;
  final List<PopupMenuEntry<String>> Function() menuBuilder;
  final void Function(String value) onMenuSelected;
  final ValueChanged<bool> onContextOpen;

  @override
  State<_FileRow> createState() => _FileRowState();
}

class _FileRowState extends State<_FileRow> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final primary = theme.colorScheme.primary;
    final file = widget.file;
    final name = p.basename(file.path);
    final dir = p.posix.dirname(file.path.replaceAll('\\', '/'));
    final displayPath = dir == '.' ? '' : dir;
    final statusColor = file.displayKind.badgeColor(theme.brightness);

    Color bg = Colors.transparent;
    if (widget.selected && _hovered) {
      bg = primary.withValues(alpha: 0.22);
    } else if (widget.selected) {
      bg = primary.withValues(alpha: 0.16);
    } else if (_hovered) {
      bg = primary.withValues(alpha: 0.08);
    }

    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        onDoubleTap: widget.onDoubleTap,
        onSecondaryTapDown: (details) async {
          widget.onTap();
          widget.onContextOpen(true);
          final selected = await showMenu<String>(
            context: context,
            position: RelativeRect.fromLTRB(
              details.globalPosition.dx,
              details.globalPosition.dy,
              details.globalPosition.dx,
              details.globalPosition.dy,
            ),
            items: widget.menuBuilder(),
          );
          widget.onContextOpen(false);
          if (selected != null) widget.onMenuSelected(selected);
        },
        child: Container(
          decoration: BoxDecoration(
            color: bg,
            border: widget.isContextTarget
                ? Border.all(color: primary.withValues(alpha: 0.8))
                : Border(
                    bottom: BorderSide(
                      color: theme.dividerColor.withValues(alpha: 0.25),
                    ),
                  ),
          ),
          child: Row(
            children: [
              SizedBox(
                width: 34,
                child: Center(
                  child: StageCheckbox(
                    value: file.stageState,
                    onChanged: widget.disabled || file.isIgnored
                        ? null
                        : (_) => widget.onToggleStage(),
                    tooltip: file.statusTooltip,
                  ),
                ),
              ),
              SizedBox(
                width: 46,
                child: Tooltip(
                  message: file.statusTooltip,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    child: Text(
                      file.xyBadge,
                      style: AppTheme.monoStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: statusColor,
                      ),
                    ),
                  ),
                ),
              ),
              SizedBox(
                width: 180,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  child: Text(
                    name,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 12),
                  ),
                ),
              ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  child: Text(
                    file.origPath != null
                        ? '${file.origPath} → ${file.path}'
                        : displayPath,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11.5,
                      color: theme.colorScheme.onSurface.withValues(alpha: 0.65),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
