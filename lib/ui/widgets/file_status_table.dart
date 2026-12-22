import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart' show kDoubleTapTimeout;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:smart_vcs_kit/smart_vcs_kit.dart';

import '../../models/git_models.dart';
import '../../state/file_author_cache.dart';
import '../../state/git_controller.dart';
import '../dialogs/export_review_dialog.dart';
import 'pinned_vertical_scrollbar.dart';

/// Full-parity Git file status table adapted directly from `Smart-SVN-Client`'s
/// `FileStatusTable`, featuring:
/// - Tri-state green-plus [StageCheckbox] in both header and rows
/// - Two-letter `XY` status badge pill with full tooltip
/// - Responsive [_FilterBar] with debounced search and [AppDropdown]
/// - [_HorizontalScrollFrame] keeping columns readable and vertical scrollbar pinned
/// - Triple-click to edit, double-click to open full-screen diff tab
/// - Non-modal [ContextMenuHost] with row outlining and Ignore submenu
/// - Keyboard `Space` (toggle stage selection) and `Ctrl+A` (select all)
class FileStatusTable extends StatefulWidget {
  const FileStatusTable({
    super.key,
    required this.controller,
    required this.tab,
    this.onStageLines,
    this.onResolveConflict,
    this.onRevertSelected,
    this.onDeleteSelected,
    this.onShowDiffFullScreen,
  });

  final GitController controller;
  final RepoTabState tab;
  final ValueChanged<GitFileStatus>? onStageLines;
  final ValueChanged<List<String>>? onResolveConflict;
  final ValueChanged<List<GitFileStatus>>? onRevertSelected;
  final ValueChanged<List<GitFileStatus>>? onDeleteSelected;
  final ValueChanged<GitFileStatus>? onShowDiffFullScreen;

  static const double _paddingH = 16;
  static const double _checkWidth = 32;
  static const double _statusWidth = 56;
  static const double _handleWidth = 6;

  @override
  State<FileStatusTable> createState() => _FileStatusTableState();
}

class _FileStatusTableState extends State<FileStatusTable> {
  final FileAuthorCache _authorCache = FileAuthorCache();
  bool _authorSortActive = false;
  bool _authorSortAscending = true;
  bool _authorLoadScheduled = false;
  double _nameWidth = 180;
  double _pathWidth = 220;
  double _commitWidth = 220;
  double _authorWidth = 105;

  /// False until the user drags a column handle. Until then Name, Relative
  /// Path and Commit share the visible width so every column fits; after a
  /// manual resize each column keeps its own width and the table scrolls.
  bool _userSized = false;

  void _fitColumns(double viewportWidth) {
    if (_userSized || !viewportWidth.isFinite) return;
    final fixed = _totalTableWidth - _nameWidth - _pathWidth - _commitWidth;
    final avail = viewportWidth - fixed;
    const total = 180.0 + 220.0 + 220.0;
    _nameWidth = math.max(80.0, avail * 180.0 / total);
    _pathWidth = math.max(80.0, avail * 220.0 / total);
    _commitWidth = math.max(90.0, avail * 220.0 / total);
  }

  double get _totalTableWidth =>
      FileStatusTable._paddingH +
      FileStatusTable._checkWidth +
      FileStatusTable._statusWidth +
      _nameWidth +
      _pathWidth +
      _commitWidth +
      _authorWidth +
      (FileStatusTable._handleWidth * 4);

  GitController get controller => widget.controller;
  RepoTabState get tab => widget.tab;
  ValueChanged<GitFileStatus>? get onStageLines => widget.onStageLines;
  ValueChanged<List<String>>? get onResolveConflict => widget.onResolveConflict;
  ValueChanged<List<GitFileStatus>>? get onRevertSelected =>
      widget.onRevertSelected;
  ValueChanged<List<GitFileStatus>>? get onDeleteSelected =>
      widget.onDeleteSelected;
  ValueChanged<GitFileStatus>? get onShowDiffFullScreen =>
      widget.onShowDiffFullScreen;

  @override
  void initState() {
    super.initState();
    _authorCache.addListener(_onAuthorsChanged);
    _scheduleAuthorLoad();
  }

  @override
  void didUpdateWidget(covariant FileStatusTable oldWidget) {
    super.didUpdateWidget(oldWidget);
    _scheduleAuthorLoad();
  }

  @override
  void dispose() {
    _authorCache.removeListener(_onAuthorsChanged);
    _authorCache.dispose();
    super.dispose();
  }

  void _onAuthorsChanged() {
    if (mounted) setState(() {});
  }

  void _scheduleAuthorLoad() {
    if (_authorLoadScheduled) return;
    _authorLoadScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _authorLoadScheduled = false;
      if (!mounted) return;
      final headOid = tab.branchStatus.oid;
      if (headOid.isEmpty) return;
      final paths = tab.filteredFiles
          .where((f) => !f.isUntracked && !f.isIgnored && f.indexStatus != 'A')
          .map((f) => f.path);
      _authorCache.ensureLoaded(
        runner: controller.gitService.runner,
        repoRoot: tab.repoRoot,
        headOid: headOid,
        paths: paths,
      );
    });
  }

  List<GitFileStatus> _sortedFiles() {
    final files = tab.filteredFiles;
    if (_authorSortActive) {
      final copy = List<GitFileStatus>.of(files);
      copy.sort((a, b) {
        final aa = (_authorCache.authorFor(a.path) ?? '').toLowerCase();
        final bb = (_authorCache.authorFor(b.path) ?? '').toLowerCase();
        final cmp = aa.compareTo(bb);
        if (cmp != 0) return _authorSortAscending ? cmp : -cmp;
        return a.path.compareTo(b.path);
      });
      return copy;
    }
    if (tab.sortColumn == FileSortColumn.commit) {
      final copy = List<GitFileStatus>.of(files);
      copy.sort((a, b) {
        final da = _authorCache.commitFor(a.path)?.date;
        final db = _authorCache.commitFor(b.path)?.date;
        if (da == null && db == null) return a.path.compareTo(b.path);
        if (da == null) return 1;
        if (db == null) return -1;
        final cmp = da.compareTo(db);
        if (cmp != 0) return tab.sortAscending ? cmp : -cmp;
        return a.path.compareTo(b.path);
      });
      return copy;
    }
    return files;
  }

  Widget _buildOfflineBanner(ThemeData theme, String message) {
    final color = theme.colorScheme.tertiary;
    return Container(
      key: const Key('offline_banner'),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      color: color.withValues(alpha: 0.12),
      child: Row(
        children: [
          Icon(Icons.cloud_off, size: 16, color: color),
          const SizedBox(width: 8),
          Expanded(
            child: Tooltip(
              message: message,
              child: Text(
                message.split('\n').first,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 12),
              ),
            ),
          ),
          TextButton(
            onPressed: tab.isBusy ? null : () => controller.refreshTab(tab),
            child: const Text('Retry', style: TextStyle(fontSize: 12)),
          ),
        ],
      ),
    );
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

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final files = _sortedFiles();
    final headerState = _headerStageState(files);
    final hasStageable = files.any((f) => !f.isIgnored);
    _scheduleAuthorLoad();

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.space): () {
          if (FocusManager.instance.primaryFocus?.context?.widget
              is! EditableText) {
            controller.toggleStageSelection(tab);
          }
        },
        const SingleActivator(LogicalKeyboardKey.keyA, control: true): () {
          if (FocusManager.instance.primaryFocus?.context?.widget
              is! EditableText) {
            controller.selectAllFiles(tab);
          }
        },
      },
      child: Focus(
        child: Container(
          color: theme.scaffoldBackgroundColor,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (tab.offlineNotice != null)
                _buildOfflineBanner(theme, tab.offlineNotice!),
              _FilterBar(
                controller: controller,
                tab: tab,
                visibleCount: files.length,
              ),
              Expanded(
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    _fitColumns(constraints.maxWidth);
                    return _HorizontalScrollFrame(
                      minWidth: _totalTableWidth,
                      header: _buildTableHeader(
                        context,
                        hasStageable,
                        headerState,
                        files,
                      ),
                      bodyBuilder: (verticalController) =>
                          tab.lastError != null && files.isEmpty
                          ? Center(
                              child: Padding(
                                padding: const EdgeInsets.all(24),
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      Icons.error_outline,
                                      size: 32,
                                      color: theme.colorScheme.error,
                                    ),
                                    const SizedBox(height: 8),
                                    SelectableText(
                                      tab.lastError!,
                                      textAlign: TextAlign.center,
                                      style: TextStyle(
                                        color: theme.colorScheme.error,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            )
                          : files.isEmpty
                          ? Center(
                              child: tab.isRefreshing
                                  ? const DelayedSpinner()
                                  : Text(
                                      tab.filter == GitStatusFilter.all
                                          ? 'No files match the current filter.'
                                          : 'Working tree is clean for the current filter.',
                                      style: TextStyle(
                                        fontSize: 13,
                                        color: theme.textTheme.bodySmall?.color
                                            ?.withValues(alpha: 0.7),
                                      ),
                                    ),
                            )
                          : ListView.builder(
                              controller: verticalController,
                              itemCount: files.length,
                              itemExtent: _FileRow.height,
                              itemBuilder: (context, index) {
                                final entry = files[index];
                                final hideMeta =
                                    entry.isUntracked ||
                                    entry.indexStatus == 'A';
                                final commit = hideMeta
                                    ? null
                                    : _authorCache.commitFor(entry.path);
                                return _FileRow(
                                  repoRoot: tab.repoRoot,
                                  entry: entry,
                                  nameWidth: _nameWidth,
                                  pathWidth: _pathWidth,
                                  commit: commit,
                                  commitWidth: _commitWidth,
                                  author: hideMeta ? null : commit?.author,
                                  authorWidth: _authorWidth,
                                  isAlternate: index.isOdd,
                                  isSelected: tab.selectedPaths.contains(
                                    entry.path,
                                  ),
                                  isContextTarget: tab.contextMenuPaths
                                      .contains(entry.path),
                                  disabled: tab.isBusy,
                                  onTap: () =>
                                      _handleRowTap(context, entry, files),
                                  onToggleStage: () =>
                                      controller.toggleStageFile(tab, entry),
                                  onSecondaryTapDown: (details) =>
                                      _showContextMenu(
                                        context,
                                        details.globalPosition,
                                        entry,
                                      ),
                                );
                              },
                            ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildTableHeader(
    BuildContext context,
    bool hasStageable,
    bool? headerState,
    List<GitFileStatus> visible,
  ) {
    final theme = Theme.of(context);
    return Container(
      height: 28,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      decoration: BoxDecoration(
        color: theme.cardColor.withValues(alpha: 0.7),
        border: Border(bottom: BorderSide(color: theme.dividerColor)),
      ),
      child: Row(
        children: [
          SizedBox(
            width: 32,
            child: hasStageable
                ? Center(
                    child: StageCheckbox(
                      value: headerState,
                      tooltip: headerState == true
                          ? 'Unstage all visible files'
                          : 'Stage all visible files',
                      onChanged: tab.isBusy
                          ? null
                          : (stageAll) {
                              final paths = visible
                                  .where((f) => !f.isIgnored)
                                  .map((f) => f.path)
                                  .toList();
                              if (stageAll) {
                                controller.stageFiles(tab, paths);
                              } else {
                                controller.unstageFiles(tab, paths);
                              }
                            },
                    ),
                  )
                : const SizedBox.shrink(),
          ),
          _HeaderCell(
            label: 'St',
            width: 56,
            column: FileSortColumn.status,
            activeColumn: tab.sortColumn,
            ascending: tab.sortAscending,
            isActiveOverride: _authorSortActive ? false : null,
            onTap: () {
              setState(() => _authorSortActive = false);
              controller.toggleSort(tab, FileSortColumn.status);
            },
          ),
          _HeaderCell(
            key: const Key('col_header_name'),
            label: 'Name',
            width: _nameWidth,
            column: FileSortColumn.name,
            activeColumn: tab.sortColumn,
            ascending: tab.sortAscending,
            isActiveOverride: _authorSortActive ? false : null,
            onTap: () {
              setState(() => _authorSortActive = false);
              controller.toggleSort(tab, FileSortColumn.name);
            },
          ),
          _ResizeHandle(
            key: const Key('col_resize_name'),
            onDrag: (dx) => setState(() {
              _userSized = true;
              _nameWidth = (_nameWidth + dx).clamp(80.0, 600.0);
            }),
          ),
          _HeaderCell(
            key: const Key('col_header_path'),
            label: 'Relative Path',
            width: _pathWidth,
            column: FileSortColumn.path,
            activeColumn: tab.sortColumn,
            ascending: tab.sortAscending,
            isActiveOverride: _authorSortActive ? false : null,
            onTap: () {
              setState(() => _authorSortActive = false);
              controller.toggleSort(tab, FileSortColumn.path);
            },
          ),
          _ResizeHandle(
            key: const Key('col_resize_path'),
            onDrag: (dx) => setState(() {
              _userSized = true;
              _pathWidth = (_pathWidth + dx).clamp(80.0, 800.0);
            }),
          ),
          _HeaderCell(
            key: const Key('col_header_commit'),
            label: 'Commit',
            width: _commitWidth,
            column: FileSortColumn.commit,
            activeColumn: tab.sortColumn,
            ascending: tab.sortAscending,
            isActiveOverride: _authorSortActive ? false : null,
            onTap: () {
              setState(() => _authorSortActive = false);
              controller.toggleSort(tab, FileSortColumn.commit);
            },
          ),
          _ResizeHandle(
            key: const Key('col_resize_commit'),
            onDrag: (dx) => setState(() {
              _userSized = true;
              _commitWidth = (_commitWidth + dx).clamp(90.0, 520.0);
            }),
          ),
          _HeaderCell(
            key: const Key('col_header_author'),
            label: 'Author',
            width: _authorWidth,
            column: FileSortColumn.path,
            activeColumn: tab.sortColumn,
            ascending: _authorSortAscending,
            isActiveOverride: _authorSortActive,
            onTap: () {
              setState(() {
                if (_authorSortActive) {
                  _authorSortAscending = !_authorSortAscending;
                } else {
                  _authorSortActive = true;
                  _authorSortAscending = true;
                }
              });
            },
          ),
          _ResizeHandle(
            key: const Key('col_resize_author'),
            onDrag: (dx) => setState(() {
              _userSized = true;
              _authorWidth = (_authorWidth + dx).clamp(64.0, 320.0);
            }),
          ),
        ],
      ),
    );
  }

  static String? _lastTapPath;
  static DateTime? _lastTapTime;
  static int _tapCount = 0;
  static Timer? _pendingDoubleClick;

  void _showDiff(GitFileStatus entry) {
    final fullScreen = onShowDiffFullScreen;
    if (fullScreen != null) {
      fullScreen(entry);
      return;
    }
    controller.setInspectorPaneVisible(true);
    controller.setInspectorTab(InspectorTab.diff);
    controller.selectFile(tab, entry.path);
  }

  void _handleRowTap(
    BuildContext context,
    GitFileStatus entry,
    List<GitFileStatus> visible,
  ) {
    final now = DateTime.now();
    final continues =
        _lastTapPath == entry.path &&
        _lastTapTime != null &&
        now.difference(_lastTapTime!) <= kDoubleTapTimeout;
    _tapCount = continues ? _tapCount + 1 : 1;
    _lastTapPath = entry.path;
    _lastTapTime = now;
    _pendingDoubleClick?.cancel();
    _pendingDoubleClick = null;

    if (_tapCount >= 3) {
      _tapCount = 0;
      _lastTapPath = null;
      if (GitController.canEditInEditor(entry)) {
        controller.openFileEditor(tab, entry.path);
      } else {
        _showDiff(entry);
      }
      return;
    }
    if (_tapCount == 2 && entry.isConflicted) {
      _tapCount = 0;
      _lastTapPath = null;
      onResolveConflict?.call([entry.path]);
      return;
    }
    if (_tapCount == 2) {
      if (GitController.canEditInEditor(entry)) {
        _pendingDoubleClick = Timer(kDoubleTapTimeout, () {
          _pendingDoubleClick = null;
          _showDiff(entry);
        });
      } else {
        _tapCount = 0;
        _lastTapPath = null;
        _showDiff(entry);
      }
      return;
    }

    final keyboard = HardwareKeyboard.instance;
    final toggle = keyboard.isControlPressed || keyboard.isMetaPressed;
    final range = keyboard.isShiftPressed;
    controller.selectFile(tab, entry.path, toggle: toggle, range: range);
  }

  Future<void> _confirmDiscard(
    BuildContext context,
    List<GitFileStatus> files,
  ) async {
    if (onRevertSelected != null) {
      onRevertSelected!(files);
      return;
    }
    final preview = files.take(8).map((f) => '• ${f.path}').join('\n');
    final extra = files.length > 8 ? '\n…and ${files.length - 8} more.' : '';
    final ok = await showAppConfirmDialog(
      context,
      title: 'Discard changes?',
      message:
          'Permanently discard local changes in '
          '${files.length} file${files.length == 1 ? '' : 's'}:\n\n'
          '$preview$extra',
      confirmLabel: 'Discard',
      destructive: true,
    );
    if (ok) await controller.discardFiles(tab, files);
  }

  Future<void> _promptRename(BuildContext context, GitFileStatus file) async {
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
      await controller.renameFile(tab, file.path, newPath);
    }
  }

  Future<void> _confirmDelete(
    BuildContext context,
    List<GitFileStatus> files,
  ) async {
    if (onDeleteSelected != null) {
      onDeleteSelected!(files);
      return;
    }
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
      await controller.deleteFiles(tab, files.map((f) => f.path).toList());
    }
  }

  void _showContextMenu(
    BuildContext context,
    Offset globalPos,
    GitFileStatus entry,
  ) {
    final host = ContextMenuHost.maybeOf(context);
    if (host == null) return;

    final selectedEntries = tab.selectedPaths.contains(entry.path)
        ? tab.files.where((f) => tab.selectedPaths.contains(f.path)).toList()
        : [entry];
    final selectedPaths = selectedEntries.map((f) => f.path).toList();
    final multi = selectedEntries.length > 1;
    final countSuffix = multi ? ' (${selectedEntries.length})' : '';
    final ext = p.extension(entry.path);
    final dir = p.posix.dirname(entry.path.replaceAll('\\', '/'));
    final fullPath = p.join(tab.repoRoot, entry.path);

    void reveal(InspectorTab view) {
      controller.setInspectorPaneVisible(true);
      controller.setInspectorTab(view);
    }

    ContextMenuItem item(
      IconData icon,
      String label,
      FutureOr<void> Function() action,
    ) => ContextMenuItem(
      icon: icon,
      label: label,
      onPressed: () {
        if (context.mounted) action();
      },
    );

    host.show(
      globalPos,
      onClose: () => controller.setContextMenuPaths(tab, const {}),
      [
        if (entry.isConflicted)
          item(
            Icons.handyman_outlined,
            'Resolve Conflict…',
            () => onResolveConflict?.call([entry.path]),
          ),
        if (!entry.isIgnored)
          item(
            Icons.publish,
            'Commit$countSuffix…',
            () async {
              final toStage = selectedEntries
                  .where((f) => f.stageState != true)
                  .map((f) => f.path)
                  .toList();
              if (toStage.isNotEmpty) {
                await controller.stageFiles(tab, toStage);
              }
              if (context.mounted) reveal(InspectorTab.commit);
            },
          ),
        if (entry.stageState != true)
          item(
            Icons.add_box_outlined,
            'Stage$countSuffix',
            () => controller.stageFiles(tab, selectedPaths),
          ),
        if (entry.isStaged)
          item(
            Icons.indeterminate_check_box_outlined,
            'Unstage$countSuffix',
            () => controller.unstageFiles(tab, selectedPaths),
          ),
        if (!multi && !entry.isUntracked && !entry.isIgnored)
          item(
            Icons.playlist_add_check,
            'Stage Hunks / Lines…',
            () => onStageLines?.call(entry),
          ),
        if (!entry.isIgnored)
          item(
            Icons.undo,
            'Discard Changes$countSuffix…',
            () => _confirmDiscard(context, selectedEntries),
          ),
        if (!entry.isIgnored)
          item(
            Icons.rate_review_outlined,
            'Export Diff for Review$countSuffix…',
            () => showExportReviewDialog(
              context,
              controller: controller,
              tab: tab,
              paths: selectedPaths,
            ),
          ),
        const MenuSeparator(),
        item(
          Icons.difference_outlined,
          multi ? 'Show Combined Diff$countSuffix' : 'Show Diff in Tab',
          () => multi
              ? controller.openCombinedDiffTab(tab, selectedPaths)
              : controller.openWorkingCopyDiffTab(tab, entry.path),
        ),
        if (!multi && GitController.canEditInEditor(entry))
          item(
            Icons.edit_note,
            'Edit in New Tab',
            () => controller.openFileEditor(tab, entry.path),
          ),
        const MenuSeparator(),
        SubmenuButton(
          leadingIcon: const Icon(Icons.visibility_off_outlined),
          menuChildren: [
            item(
              Icons.insert_drive_file_outlined,
              'Ignore ${p.basename(entry.path)} (.gitignore)',
              () => controller.addToGitignore(tab, entry.path),
            ),
            if (ext.isNotEmpty)
              item(
                Icons.filter_alt_outlined,
                'Ignore *$ext (.gitignore)',
                () => controller.addToGitignore(tab, '*$ext'),
              ),
            if (dir != '.' && dir.isNotEmpty)
              item(
                Icons.folder_outlined,
                'Ignore $dir/ (.gitignore)',
                () => controller.addToGitignore(tab, '$dir/'),
              ),
            const MenuSeparator(),
            item(
              Icons.lock_outline,
              'Ignore locally (info/exclude)',
              () => controller.addToGitignore(
                tab,
                entry.path,
                localExclude: true,
              ),
            ),
          ],
          child: const Text('Ignore'),
        ),
        if (!entry.isUntracked && !entry.isIgnored) ...[
          item(
            Icons.link_off,
            'Untrack (keep on disk)$countSuffix',
            () => controller.untrackFiles(tab, selectedPaths),
          ),
          if (!multi)
            item(
              Icons.drive_file_rename_outline,
              'Rename / Move…',
              () => _promptRename(context, entry),
            ),
        ],
        item(
          Icons.delete_outline,
          'Delete$countSuffix…',
          () => _confirmDelete(context, selectedEntries),
        ),
        const MenuSeparator(),
        if (!multi) ...[
          item(Icons.history, 'File History', () {
            controller.selectFile(tab, entry.path);
            reveal(InspectorTab.history);
          }),
          item(Icons.manage_search, 'Blame', () {
            controller.selectFile(tab, entry.path);
            reveal(InspectorTab.blame);
          }),
        ],
        if (tab.hostingProvider != null && tab.remoteUrl != null && !multi)
          item(
            Icons.open_in_browser,
            'Open on ${tab.hostingProvider!.displayName}',
            () {
              final url = tab.hostingProvider!.webUrl(
                tab.remoteUrl!.toRepoRef(),
                branch: tab.branchStatus.head.isEmpty
                    ? null
                    : tab.branchStatus.head,
                path: entry.path,
              );
              controller.openUrlInBrowser(url);
            },
          ),
        item(
          Icons.folder_open_outlined,
          'Reveal in File Manager',
          () => DesktopUtils.revealInFileManager(fullPath),
        ),
        item(
          Icons.copy,
          multi ? 'Copy Relative Paths' : 'Copy Relative Path',
          () async {
            await Clipboard.setData(
              ClipboardData(text: selectedPaths.join('\n')),
            );
            if (context.mounted) {
              DesktopUtils.showToast(
                context,
                multi
                    ? 'Copied ${selectedPaths.length} paths.'
                    : 'Copied: ${entry.path}',
              );
            }
          },
        ),
      ],
    );
    controller.setContextMenuPaths(tab, selectedPaths.toSet());
  }
}

class _ResizeHandle extends StatelessWidget {
  const _ResizeHandle({super.key, required this.onDrag});

  final ValueChanged<double> onDrag;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.resizeColumn,
      child: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onHorizontalDragUpdate: (details) => onDrag(details.delta.dx),
        child: SizedBox(
          width: 6,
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

class _HeaderCell extends StatelessWidget {
  const _HeaderCell({
    super.key,
    required this.label,
    required this.column,
    required this.activeColumn,
    required this.ascending,
    required this.onTap,
    this.isActiveOverride,
    this.width,
  });

  final String label;
  final FileSortColumn column;
  final FileSortColumn activeColumn;
  final bool ascending;
  final VoidCallback onTap;
  final bool? isActiveOverride;
  final double? width;

  @override
  Widget build(BuildContext context) {
    final isActive = isActiveOverride ?? (column == activeColumn);
    final child = InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: Row(
          children: [
            Flexible(
              child: Text(
                label,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: isActive ? FontWeight.w700 : FontWeight.w600,
                ),
              ),
            ),
            if (isActive) ...[
              const SizedBox(width: 2),
              Icon(
                ascending ? Icons.arrow_drop_up : Icons.arrow_drop_down,
                size: 14,
              ),
            ],
          ],
        ),
      ),
    );
    if (width != null) return SizedBox(width: width, child: child);
    return Expanded(child: child);
  }
}

class _FileRow extends StatefulWidget {
  const _FileRow({
    required this.repoRoot,
    required this.entry,
    required this.nameWidth,
    required this.pathWidth,
    required this.commit,
    required this.commitWidth,
    required this.author,
    required this.authorWidth,
    required this.isAlternate,
    required this.isSelected,
    required this.isContextTarget,
    required this.disabled,
    required this.onTap,
    required this.onToggleStage,
    required this.onSecondaryTapDown,
  });

  static const double height = 30;

  final String repoRoot;
  final GitFileStatus entry;
  final double nameWidth;
  final double pathWidth;
  final FileCommitInfo? commit;
  final double commitWidth;
  final String? author;
  final double authorWidth;
  final bool isAlternate;
  final bool isSelected;
  final bool isContextTarget;
  final bool disabled;
  final VoidCallback onTap;
  final VoidCallback onToggleStage;
  final GestureTapDownCallback onSecondaryTapDown;

  @override
  State<_FileRow> createState() => _FileRowState();
}

class _FileRowState extends State<_FileRow> {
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
    final entry = widget.entry;
    final theme = Theme.of(context);
    final status = entry.displayKind;
    final color = status.badgeColor(theme.brightness);
    final name = p.basename(entry.path);
    final dir = p.posix.dirname(entry.path.replaceAll('\\', '/'));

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
            height: _FileRow.height,
            padding: const EdgeInsets.symmetric(horizontal: 8),
            decoration: BoxDecoration(
              color: _background(theme),
              border: widget.isContextTarget
                  ? Border.all(
                      color: theme.colorScheme.primary.withValues(alpha: 0.8),
                    )
                  : Border(
                      bottom: BorderSide(
                        color: theme.dividerColor.withValues(alpha: 0.45),
                      ),
                    ),
            ),
            child: Row(
              children: [
                SizedBox(
                  width: 32,
                  child: Center(
                    child: StageCheckbox(
                      value: entry.stageState,
                      tooltip: entry.statusTooltip,
                      onChanged: widget.disabled || entry.isIgnored
                          ? null
                          : (_) => widget.onToggleStage(),
                    ),
                  ),
                ),
                SizedBox(
                  width: 56,
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Tooltip(
                      message: entry.statusTooltip,
                      waitDuration: const Duration(milliseconds: 400),
                      child: Container(
                        width: 28,
                        height: 18,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: color.withValues(alpha: 0.16),
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(
                            color: color.withValues(alpha: 0.5),
                          ),
                        ),
                        child: Text(
                          entry.xyBadge,
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: color,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                SizedBox(
                  width: widget.nameWidth,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: Row(
                      children: [
                        Icon(
                          entry.isDirectory
                              ? Icons.folder_outlined
                              : Icons.insert_drive_file_outlined,
                          size: 14,
                          color: theme.textTheme.bodySmall?.color?.withValues(
                            alpha: 0.75,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            name,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12.5,
                              color: status == GitStatusKind.deleted
                                  ? color
                                  : null,
                              decoration: status == GitStatusKind.deleted
                                  ? TextDecoration.lineThrough
                                  : null,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: FileStatusTable._handleWidth),
                SizedBox(
                  width: widget.pathWidth,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: Text(
                      entry.origPath != null
                          ? '${entry.origPath} → ${entry.path}'
                          : (dir == '.' ? '.' : dir),
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11.5,
                        color: theme.textTheme.bodySmall?.color?.withValues(
                          alpha: 0.7,
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: FileStatusTable._handleWidth),
                SizedBox(
                  width: widget.commitWidth,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: widget.commit == null
                        ? const Text('-', style: TextStyle(fontSize: 11.5))
                        : Tooltip(
                            message: [
                              widget.commit!.hash,
                              if (widget.commit!.author.isNotEmpty)
                                'Author: ${widget.commit!.author}',
                              if (widget.commit!.date != null)
                                'Date: ${widget.commit!.date!.toLocal()}',
                              if (widget.commit!.subject.isNotEmpty)
                                widget.commit!.subject,
                            ].join('\n'),
                            waitDuration: const Duration(milliseconds: 400),
                            child: Row(
                              children: [
                                Text(
                                  widget.commit!.shortHash,
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontFeatures: const [
                                      FontFeature.tabularFigures(),
                                    ],
                                    color: theme.textTheme.bodySmall?.color
                                        ?.withValues(alpha: 0.8),
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: Text(
                                    widget.commit!.subject,
                                    style: const TextStyle(fontSize: 11.5),
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ],
                            ),
                          ),
                  ),
                ),
                const SizedBox(width: 6),
                SizedBox(
                  width: widget.authorWidth,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: Text(
                      widget.author ?? '-',
                      style: const TextStyle(fontSize: 11.5),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _DebouncedSearchField extends StatefulWidget {
  const _DebouncedSearchField({
    super.key,
    required this.initialText,
    required this.onChanged,
    required this.style,
    required this.decoration,
    this.autofocus = false,
  });

  final String initialText;
  final ValueChanged<String> onChanged;
  final TextStyle style;
  final InputDecoration decoration;
  final bool autofocus;

  @override
  State<_DebouncedSearchField> createState() => _DebouncedSearchFieldState();
}

class _DebouncedSearchFieldState extends State<_DebouncedSearchField> {
  late final TextEditingController _ctrl = TextEditingController(
    text: widget.initialText,
  );
  Timer? _timer;

  @override
  void dispose() {
    _timer?.cancel();
    _ctrl.dispose();
    super.dispose();
  }

  void _onChanged(String value) {
    _timer?.cancel();
    _timer = Timer(
      const Duration(milliseconds: 120),
      () => widget.onChanged(value),
    );
  }

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: _ctrl,
      autofocus: widget.autofocus,
      style: widget.style,
      decoration: widget.decoration,
      onChanged: _onChanged,
    );
  }
}

class _FilterBar extends StatefulWidget {
  const _FilterBar({
    required this.controller,
    required this.tab,
    required this.visibleCount,
  });

  final GitController controller;
  final RepoTabState tab;
  final int visibleCount;

  static const double compactWidth = 380;

  @override
  State<_FilterBar> createState() => _FilterBarState();
}

class _FilterBarState extends State<_FilterBar> {
  bool _searchOpen = false;

  Widget _searchField({bool autofocus = false}) => SizedBox(
    height: 28,
    child: _DebouncedSearchField(
      key: ObjectKey(widget.tab),
      initialText: widget.tab.searchQuery,
      onChanged: (v) => widget.controller.setSearchQuery(widget.tab, v),
      autofocus: autofocus,
      style: const TextStyle(fontSize: 12),
      decoration: const InputDecoration(
        hintText: 'Filter by path…',
        prefixIcon: Icon(Icons.search, size: 15),
        contentPadding: EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tab = widget.tab;
    final mutedStyle = TextStyle(
      fontSize: 11.5,
      color: theme.textTheme.bodySmall?.color?.withValues(alpha: 0.75),
    );
    final statusDropdown = AppDropdown<GitStatusFilter>(
      dense: true,
      tooltip: 'Which files to list',
      value: tab.filter,
      items: [
        for (final f in GitStatusFilter.values) AppDropdownItem(f, f.label),
      ],
      onChanged: (f) => widget.controller.setFilter(tab, f),
    );

    return Container(
      height: 40,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(
        color: theme.cardColor,
        border: Border(bottom: BorderSide(color: theme.dividerColor)),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final compact = constraints.maxWidth < _FilterBar.compactWidth;
          if (!compact) {
            return Row(
              children: [
                Flexible(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 240),
                    child: _searchField(),
                  ),
                ),
                const SizedBox(width: 8),
                statusDropdown,
                const Spacer(),
                const SizedBox(width: 8),
                Text('${widget.visibleCount} item(s)', style: mutedStyle),
              ],
            );
          }

          if (_searchOpen) {
            return Row(
              children: [
                Expanded(child: _searchField(autofocus: true)),
                const SizedBox(width: 4),
                IconButton(
                  tooltip: 'Close search',
                  iconSize: 16,
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(Icons.close),
                  onPressed: () => setState(() => _searchOpen = false),
                ),
              ],
            );
          }

          final query = tab.searchQuery.trim();
          final active = query.isNotEmpty;
          return Row(
            children: [
              IconButton(
                tooltip: active ? 'Filter: "$query"' : 'Filter by path',
                iconSize: 17,
                visualDensity: VisualDensity.compact,
                color: active ? theme.colorScheme.primary : null,
                icon: Icon(active ? Icons.manage_search : Icons.search),
                onPressed: () => setState(() => _searchOpen = true),
              ),
              const SizedBox(width: 4),
              Flexible(child: statusDropdown),
              const Spacer(),
              const SizedBox(width: 6),
              Tooltip(
                message: '${widget.visibleCount} item(s)',
                child: Text('${widget.visibleCount}', style: mutedStyle),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _HorizontalScrollFrame extends StatefulWidget {
  const _HorizontalScrollFrame({
    required this.minWidth,
    required this.header,
    required this.bodyBuilder,
  });

  final double minWidth;
  final Widget header;
  final Widget Function(ScrollController verticalController) bodyBuilder;

  @override
  State<_HorizontalScrollFrame> createState() => _HorizontalScrollFrameState();
}

class _HorizontalScrollFrameState extends State<_HorizontalScrollFrame> {
  final ScrollController _horizontal = ScrollController();
  final ScrollController _vertical = ScrollController();

  @override
  void dispose() {
    _horizontal.dispose();
    _vertical.dispose();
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
                key: const Key('file_table_content'),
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
