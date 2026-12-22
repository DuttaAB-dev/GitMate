import 'dart:io';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:smart_vcs_kit/smart_vcs_kit.dart';

import '../../models/git_models.dart';
import '../../services/patch_builder.dart';
import '../../state/git_controller.dart';
import '../dialogs/conflict_resolver_dialog.dart';
import '../dialogs/export_review_dialog.dart';
import '../dialogs/stage_lines_dialog.dart';

enum _DiffSource { unstaged, staged, head }

/// Standalone Diff pane usable in any dock.
class DiffPane extends StatelessWidget {
  const DiffPane({
    super.key,
    required this.controller,
    required this.tab,
    this.isDiffExpanded = false,
    this.onToggleDiffExpand,
  });

  final GitController controller;
  final RepoTabState tab;
  final bool isDiffExpanded;
  final VoidCallback? onToggleDiffExpand;

  @override
  Widget build(BuildContext context) => InspectorPane(
    controller: controller,
    tab: tab,
    fixedTab: InspectorTab.diff,
    isDiffExpanded: isDiffExpanded,
    onToggleDiffExpand: onToggleDiffExpand,
  );
}

/// Standalone Commit pane usable in any dock.
class CommitPane extends StatelessWidget {
  const CommitPane({
    super.key,
    required this.controller,
    required this.tab,
  });

  final GitController controller;
  final RepoTabState tab;

  @override
  Widget build(BuildContext context) => InspectorPane(
    controller: controller,
    tab: tab,
    fixedTab: InspectorTab.commit,
  );
}

/// Standalone History pane usable in any dock.
class HistoryPane extends StatelessWidget {
  const HistoryPane({
    super.key,
    required this.controller,
    required this.tab,
  });

  final GitController controller;
  final RepoTabState tab;

  @override
  Widget build(BuildContext context) => InspectorPane(
    controller: controller,
    tab: tab,
    fixedTab: InspectorTab.history,
  );
}

/// Standalone Blame pane usable in any dock.
class BlamePane extends StatelessWidget {
  const BlamePane({
    super.key,
    required this.controller,
    required this.tab,
    this.onJumpToCommit,
  });

  final GitController controller;
  final RepoTabState tab;
  final ValueChanged<String>? onJumpToCommit;

  @override
  Widget build(BuildContext context) => InspectorPane(
    controller: controller,
    tab: tab,
    fixedTab: InspectorTab.blame,
    onJumpToCommit: onJumpToCommit,
  );
}

/// Right-hand inspector pane ported from `Smart-SVN-Client`,
/// with **Diff | Commit | History | Blame** tabs.
class InspectorPane extends StatefulWidget {
  const InspectorPane({
    super.key,
    required this.controller,
    required this.tab,
    this.fixedTab,
    this.isDiffExpanded = false,
    this.onToggleDiffExpand,
    this.onCollapse,
    this.onJumpToCommit,
  });

  final GitController controller;
  final RepoTabState tab;

  /// When non-null, renders only this tab's body without the tab strip
  /// (used when each tab is its own dock pane).
  final InspectorTab? fixedTab;
  final bool isDiffExpanded;
  final VoidCallback? onToggleDiffExpand;

  /// Hides the inspector pane; shows a collapse button in the header when set.
  final VoidCallback? onCollapse;

  /// Called when the user clicks a blame line to jump to its commit in the log.
  final ValueChanged<String>? onJumpToCommit;

  @override
  State<InspectorPane> createState() => _InspectorPaneState();
}

/// Inspector tabs in the order they appear in the tab strip.
const _inspectorTabs = [
  InspectorTab.diff,
  InspectorTab.commit,
  InspectorTab.history,
  InspectorTab.blame,
];

class _InspectorPaneState extends State<InspectorPane> {
  _DiffSource _diffSource = _DiffSource.unstaged;

  String? _loadedKey;
  List<DiffFile> _diffFiles = const [];
  bool _diffLoading = false;
  String? _diffError;
  Uint8List? _oldImageBytes;
  Uint8List? _newImageBytes;

  // Commit tab state
  late final TextEditingController _commitMsgCtrl = TextEditingController(
    text: widget.tab.commitMessageDraft,
  )..addListener(_storeCommitDraft);
  final TextEditingController _authorCtrl = TextEditingController();
  bool _amend = false;
  late bool _signoff = widget.controller.signOffDefault;
  bool _gpgSign = false;
  bool _noVerify = false;
  bool _commitBusy = false;
  String? _commitError;

  // History tab state
  final TextEditingController _logSearchCtrl = TextEditingController();
  bool _historyScopeToFile = false;
  String? _historyKey;
  String? _logError;
  bool _logLoading = false;
  List<GitCommit> _logEntries = const [];
  GitCommit? _selectedLogEntry;
  List<DiffFile> _selectedLogDiffFiles = const [];
  bool _selectedLogDiffLoading = false;
  String? _selectedLogDiffError;

  // Blame tab state
  String? _blameKey;
  List<GitBlameLine> _blameLines = const [];
  bool _blameLoading = false;
  String? _blameError;

  static const _imageExts = {'.png', '.jpg', '.jpeg', '.gif', '.webp', '.bmp'};

  /// The draft lives on the tab so it survives this pane being rebuilt,
  /// e.g. while an editor tab is shown.
  void _storeCommitDraft() =>
      widget.tab.commitMessageDraft = _commitMsgCtrl.text;

  GitFileStatus? get _focusedFile =>
      widget.tab.focusedPath == null
          ? null
          : widget.tab.entryFor(widget.tab.focusedPath!);

  bool _isImage(String path) =>
      _imageExts.contains(p.extension(path).toLowerCase());

  @override
  void didUpdateWidget(covariant InspectorPane oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.tab, widget.tab)) {
      _commitMsgCtrl.text = widget.tab.commitMessageDraft;
      _loadedKey = null;
      _historyKey = null;
      _logError = null;
      _blameKey = null;
      _blameError = null;
    }
  }

  @override
  void dispose() {
    _commitMsgCtrl.dispose();
    _authorCtrl.dispose();
    _logSearchCtrl.dispose();
    super.dispose();
  }

  Future<void> _ensureDiffLoaded() async {
    final file = _focusedFile;
    final tab = widget.tab;
    final key =
        '${tab.repoRoot}|${file?.path}|${file?.xyBadge}|${_diffSource.name}';
    if (key == _loadedKey) return;
    _loadedKey = key;

    if (file == null) {
      setState(() {
        _diffFiles = const [];
        _diffError = null;
        _oldImageBytes = null;
        _newImageBytes = null;
        _diffLoading = false;
      });
      return;
    }

    setState(() {
      _diffLoading = true;
      _diffError = null;
      _oldImageBytes = null;
      _newImageBytes = null;
    });

    try {
      if (_isImage(file.path)) {
        Uint8List? oldBytes;
        Uint8List? newBytes;
        if (!file.isUntracked) {
          try {
            oldBytes = await widget.controller.gitService.catBlobAsBytes(
              tab.repoRoot,
              'HEAD',
              file.path,
            );
          } catch (_) {}
        }
        try {
          final wtFile = File(p.join(tab.repoRoot, file.path));
          if (await wtFile.exists()) {
            newBytes = await wtFile.readAsBytes();
          }
        } catch (_) {}
        if (mounted && _loadedKey == key) {
          setState(() {
            _oldImageBytes = oldBytes;
            _newImageBytes = newBytes;
            _diffFiles = const [];
            _diffLoading = false;
          });
        }
        return;
      }

      final opts = widget.controller.displayDiffOptions;
      final plainContext = opts.contextLines >= 1 ? opts.contextLines : 3;
      final result = switch (_diffSource) {
        _DiffSource.unstaged =>
          file.isUntracked
              ? await widget.controller.gitService.diffUntracked(
                  tab.repoRoot,
                  file.path,
                  contextLines: plainContext,
                )
              : await widget.controller.gitService.diffWorktree(
                  tab.repoRoot,
                  path: file.path,
                  ignoreWhitespace: false,
                  contextLines: plainContext,
                  wordDiff: false,
                ),
        _DiffSource.staged => await widget.controller.gitService.diffStaged(
          tab.repoRoot,
          path: file.path,
          ignoreWhitespace: false,
          contextLines: plainContext,
          wordDiff: false,
        ),
        _DiffSource.head => await widget.controller.gitService.diffRange(
          tab.repoRoot,
          'HEAD',
          '',
          path: file.path,
          ignoreWhitespace: opts.ignoreWhitespace,
          contextLines: opts.contextLines,
          wordDiff: opts.wordDiff,
          renameDetection: opts.renameDetection,
        ),
      };
      if (mounted && _loadedKey == key) {
        setState(() {
          _diffFiles = result.files;
          _diffLoading = false;
        });
      }
    } catch (e) {
      if (mounted && _loadedKey == key) {
        setState(() {
          _diffError = e.toString();
          _diffLoading = false;
        });
      }
    }
  }

  Future<void> _ensureHistoryLoaded({bool force = false}) async {
    final tab = widget.tab;
    final path = _historyScopeToFile ? tab.focusedPath : null;
    final q = _logSearchCtrl.text.trim();
    final key = '${tab.repoRoot}|${path ?? '*'}|$q';
    if (!force && key == _historyKey) return;
    _historyKey = key;

    setState(() {
      _logLoading = true;
      _logError = null;
      _logEntries = const [];
      _selectedLogEntry = null;
      _selectedLogDiffFiles = const [];
      _selectedLogDiffError = null;
    });

    try {
      final commits = await widget.controller.gitService.log(
        tab.repoRoot,
        path: path,
        follow: path != null,
        grep: q.isEmpty ? null : q,
        maxCount: 200,
      );
      if (mounted && _historyKey == key) {
        setState(() {
          _logEntries = commits;
          _logLoading = false;
        });
        if (commits.isNotEmpty) {
          _selectLogEntry(commits.first);
        }
      }
    } catch (e) {
      if (mounted && _historyKey == key) {
        setState(() {
          _logError = e.toString();
          _logLoading = false;
        });
      }
    }
  }

  Future<void> _selectLogEntry(GitCommit entry) async {
    setState(() {
      _selectedLogEntry = entry;
      _selectedLogDiffFiles = const [];
      _selectedLogDiffError = null;
      _selectedLogDiffLoading = true;
    });
    try {
      final opts = widget.controller.displayDiffOptions;
      final scopePath = _historyScopeToFile ? widget.tab.focusedPath : null;
      final diff = await widget.controller.gitService.diffCommit(
        widget.tab.repoRoot,
        entry.sha,
        path: scopePath,
        ignoreWhitespace: opts.ignoreWhitespace,
        contextLines: opts.contextLines,
        wordDiff: opts.wordDiff,
        renameDetection: opts.renameDetection,
      );
      if (mounted && _selectedLogEntry?.sha == entry.sha) {
        setState(() {
          _selectedLogDiffFiles = diff.files;
          _selectedLogDiffLoading = false;
        });
      }
    } catch (e) {
      if (mounted && _selectedLogEntry?.sha == entry.sha) {
        setState(() {
          _selectedLogDiffError = e.toString();
          _selectedLogDiffLoading = false;
        });
      }
    }
  }

  Future<void> _ensureBlameLoaded() async {
    final path = widget.tab.focusedPath;
    if (path == null) return;
    final file = widget.tab.entryFor(path);
    final key =
        '${widget.tab.repoRoot}|$path|${widget.tab.branchStatus.oid}|${file?.xyBadge}';
    if (key == _blameKey) return;
    _blameKey = key;
    setState(() {
      _blameLoading = true;
      _blameError = null;
      _blameLines = const [];
    });
    try {
      final lines = await widget.controller.gitService.blame(
        widget.tab.repoRoot,
        path,
      );
      if (mounted && _blameKey == key) {
        setState(() {
          _blameLines = lines;
          _blameLoading = false;
        });
      }
    } catch (e) {
      if (mounted && _blameKey == key) {
        setState(() {
          _blameError = e.toString();
          _blameLoading = false;
        });
      }
    }
  }

  Future<void> _applyHunk(
    DiffFile file,
    DiffHunk hunk, {
    required bool cached,
    required bool reverse,
  }) async {
    final patch = PatchBuilder.buildHunkPatch(file, hunk);
    if (patch == null) return;
    try {
      await widget.controller.gitService.applyPatch(
        widget.tab.repoRoot,
        patch,
        cached: cached,
        reverse: reverse,
      );
      _loadedKey = null;
      await widget.controller.refreshTab(widget.tab);
    } catch (e) {
      if (mounted) setState(() => _diffError = e.toString());
    }
  }

  Future<void> _loadTemplate() async {
    try {
      final tpl = await widget.controller.gitService.commitTemplate(
        widget.tab.repoRoot,
      );
      if (!mounted) return;
      if (tpl == null || tpl.trim().isEmpty) {
        DesktopUtils.showToast(context, 'No commit.template configured.');
      } else {
        _commitMsgCtrl.text = tpl;
        setState(() {});
      }
    } catch (e) {
      if (mounted) DesktopUtils.showToast(context, '$e', isError: true);
    }
  }

  Future<void> _doCommit({bool push = false}) async {
    final tab = widget.tab;
    final msg = _commitMsgCtrl.text.trim();
    if (msg.isEmpty) {
      setState(() => _commitError = 'Enter a commit message.');
      return;
    }

    final stagedFiles = tab.files.where((f) => f.isStaged).toList();
    if (stagedFiles.isEmpty && !_amend) {
      final stageAll = await showAppConfirmDialog(
        context,
        title: 'Nothing staged',
        message: 'No files are staged. Stage all changes and commit?',
        confirmLabel: 'Stage all & commit',
      );
      if (!stageAll) return;
      await widget.controller.stageAll(tab);
    }

    setState(() {
      _commitBusy = true;
      _commitError = null;
    });
    try {
      var shouldPush = push;
      if (shouldPush && widget.controller.confirmBeforePush && mounted) {
        shouldPush = await showAppConfirmDialog(
          context,
          title: 'Commit & Push',
          message:
              'Commit and push "${tab.branchStatus.displayBranch}" to remote?',
          confirmLabel: 'Commit & Push',
        );
      }
      await widget.controller.runCommand(
        tab,
        () async {
          await widget.controller.gitService.commit(
            tab.repoRoot,
            message: msg,
            amend: _amend,
            signoff: _signoff,
            gpgSign: _gpgSign,
            noVerify: _noVerify,
            author: _authorCtrl.text.trim().isEmpty
                ? null
                : _authorCtrl.text.trim(),
          );
          await widget.controller.recordCommitMessage(msg);
        },
        refreshAfter: !shouldPush,
      );
      if (tab.lastError != null) {
        throw Exception(tab.lastError);
      }
      if (shouldPush) {
        await widget.controller.pushTab(tab);
      }
      _commitMsgCtrl.clear();
      _amend = false;
      if (mounted) {
        DesktopUtils.showToast(
          context,
          shouldPush ? 'Committed and pushed.' : 'Committed successfully.',
        );
      }
    } catch (e) {
      if (mounted) setState(() => _commitError = e.toString());
    } finally {
      if (mounted) setState(() => _commitBusy = false);
    }
  }

  Color _statusLetterColor(GitFileStatus f, Brightness brightness) {
    final code = f.indexStatus.trim().isNotEmpty
        ? f.indexStatus.trim()
        : f.worktreeStatus.trim();
    final isDark = brightness == Brightness.dark;
    return switch (code) {
      'A' || '?' => isDark ? const Color(0xFF3FB950) : const Color(0xFF1A7F37),
      'D' => isDark ? const Color(0xFFF85149) : const Color(0xFFCF222E),
      'R' || 'C' => isDark ? const Color(0xFFBC8CFF) : const Color(0xFF8250DF),
      'U' => isDark ? const Color(0xFFD29922) : const Color(0xFF9A6700),
      _ => isDark ? const Color(0xFF58A6FF) : const Color(0xFF0969DA),
    };
  }

  String _statusLetter(GitFileStatus f) {
    final idx = f.indexStatus.trim();
    if (idx.isNotEmpty) return idx;
    final wt = f.worktreeStatus.trim();
    return wt.isNotEmpty ? wt : 'M';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final activeTab = widget.fixedTab ?? widget.controller.inspectorTab;
    final stagedCount = widget.tab.files.where((f) => f.isStaged).length;

    if (activeTab == InspectorTab.diff) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _ensureDiffLoaded());
    } else if (activeTab == InspectorTab.history) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _ensureHistoryLoaded(),
      );
    } else if (activeTab == InspectorTab.blame) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _ensureBlameLoaded());
    }

    final body = switch (activeTab) {
      InspectorTab.diff => _buildDiffTab(),
      InspectorTab.commit => _buildCommitTab(context),
      InspectorTab.history => _buildHistoryTab(context),
      InspectorTab.blame => _buildBlameTab(context),
    };

    if (widget.fixedTab != null) {
      return Container(color: theme.cardColor, child: body);
    }

    return Container(
      color: theme.cardColor,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppTabStrip(
            tabs: [
              const AppTabItem('Diff', icon: Icons.difference_outlined),
              AppTabItem(
                'Commit ($stagedCount)',
                icon: Icons.publish_outlined,
              ),
              const AppTabItem('History', icon: Icons.history),
              const AppTabItem('Blame', icon: Icons.manage_search),
            ],
            selectedIndex: _inspectorTabs.indexOf(activeTab),
            onSelected: (i) =>
                widget.controller.setInspectorTab(_inspectorTabs[i]),
            trailing: widget.onCollapse == null
                ? null
                : IconButton(
                    key: const Key('collapse_inspector_pane_button'),
                    tooltip: 'Hide Inspector Pane',
                    icon: const Icon(Icons.chevron_right, size: 16),
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints.tightFor(
                      width: 26,
                      height: 26,
                    ),
                    onPressed: widget.onCollapse,
                  ),
          ),
          Expanded(child: body),
        ],
      ),
    );
  }

  /// The diff, with a notice on top for a conflicted file: its diff shows
  /// the conflict markers against HEAD, which is rarely what is wanted.
  Widget _buildDiffTab() {
    final file = _focusedFile;
    if (file == null || !file.isConflicted) return _buildDiffBody();
    final theme = Theme.of(context);
    final color = AppInlineMessage.colorFor(AppMessageKind.warning, theme);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          key: const Key('inspector_conflict_notice'),
          padding: const EdgeInsets.fromLTRB(10, 4, 6, 4),
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.12),
            border: Border(bottom: BorderSide(color: theme.dividerColor)),
          ),
          child: Row(
            children: [
              Icon(Icons.call_merge, size: 15, color: color),
              const SizedBox(width: 8),
              const Expanded(
                child: Tooltip(
                  message:
                      'Conflicted file — resolve conflict markers before committing.',
                  child: Text(
                    'Conflicted file — resolve conflict markers before committing.',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12),
                  ),
                ),
              ),
              const SizedBox(width: 6),
              FilledButton(
                onPressed: widget.tab.isBusy
                    ? null
                    : () => showConflictResolver(
                        context,
                        controller: widget.controller,
                        tab: widget.tab,
                        focusPath: file.path,
                      ),
                child: const Text('Resolve…'),
              ),
              const SizedBox(width: 4),
              TextButton(
                onPressed: () =>
                    widget.controller.openFileEditor(widget.tab, file.path),
                child: const Text('Edit'),
              ),
            ],
          ),
        ),
        Expanded(child: _buildDiffBody()),
      ],
    );
  }

  Widget _buildDiffBody() {
    final theme = Theme.of(context);
    final file = _focusedFile;
    final stats = SbsLayout.stats(_diffFiles);
    final viewMode = widget.controller.diffViewMode;
    final fileCount = _diffFiles.length;
    final countLabel = fileCount == 1 ? '1 file changed' : '$fileCount files changed';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Single SVN-style summary row with inline source dropdown
        Container(
          key: const Key('diff_summary_row'),
          height: 36,
          padding: const EdgeInsets.symmetric(horizontal: 8),
          decoration: BoxDecoration(
            color: theme.colorScheme.surface,
            border: Border(bottom: BorderSide(color: theme.dividerColor)),
          ),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                Text(
                  countLabel,
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const SizedBox(width: 8),
                AppDropdown<_DiffSource>(
                  key: const Key('diff_source_dropdown'),
                  value: _diffSource,
                  dense: true,
                  items: const [
                    AppDropdownItem(_DiffSource.unstaged, 'Unstaged'),
                    AppDropdownItem(_DiffSource.staged, 'Staged'),
                    AppDropdownItem(_DiffSource.head, 'vs HEAD'),
                  ],
                  onChanged: (src) {
                    setState(() {
                      _diffSource = src;
                      _loadedKey = null;
                    });
                  },
                ),
                const SizedBox(width: 10),
                if (fileCount > 0) ...[
                  Text(
                    '+${stats.added}',
                    style: const TextStyle(
                      fontSize: 11.5,
                      color: Color(0xFF3FB950),
                    ),
                  ),
                  const SizedBox(width: 5),
                  Text(
                    '-${stats.removed}',
                    style: const TextStyle(
                      fontSize: 11.5,
                      color: Color(0xFFF85149),
                    ),
                  ),
                  const SizedBox(width: 5),
                  Text(
                    '~${stats.modified}',
                    style: const TextStyle(
                      fontSize: 11.5,
                      color: Color(0xFFD29922),
                    ),
                  ),
                  const SizedBox(width: 10),
                ],
                _DiffModeTextButton(
                  label: 'Unified',
                  selected: viewMode == DiffViewMode.unified,
                  onTap: () => widget.controller.setDiffViewMode(
                    DiffViewMode.unified,
                  ),
                ),
                const SizedBox(width: 8),
                _DiffModeTextButton(
                  label: 'Side by Side',
                  selected: viewMode == DiffViewMode.sideBySide,
                  onTap: () => widget.controller.setDiffViewMode(
                    DiffViewMode.sideBySide,
                  ),
                ),
                if (widget.onToggleDiffExpand != null) ...[
                  const SizedBox(width: 4),
                  IconButton(
                    tooltip: widget.isDiffExpanded
                        ? 'Exit Expanded Diff'
                        : 'Expand Diff',
                    icon: Icon(
                      widget.isDiffExpanded
                          ? Icons.close_fullscreen
                          : Icons.open_in_full,
                      size: 15,
                    ),
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints.tightFor(
                      width: 24,
                      height: 24,
                    ),
                    onPressed: widget.onToggleDiffExpand,
                  ),
                ],
                if (file != null)
                  IconButton(
                    tooltip: 'Open diff in new tab',
                    icon: const Icon(Icons.open_in_new, size: 15),
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints.tightFor(
                      width: 24,
                      height: 24,
                    ),
                    onPressed: () => widget.controller.openWorkingCopyDiffTab(
                      widget.tab,
                      file.path,
                      staged: _diffSource == _DiffSource.staged,
                    ),
                  ),
              ],
            ),
          ),
        ),
        if (_diffSource != _DiffSource.head &&
            (widget.controller.displayDiffOptions.ignoreWhitespace ||
                widget.controller.displayDiffOptions.wordDiff))
          const Padding(
            padding: EdgeInsets.fromLTRB(8, 6, 8, 0),
            child: AppInlineMessage(
              'Whitespace / word-diff display options are not applied here so hunks can be staged.',
              kind: AppMessageKind.info,
            ),
          ),
        Expanded(child: _buildDiffContent(theme, file)),
        // SVN-style bottom bar for partial / line staging
        if (_diffSource != _DiffSource.head &&
            file != null &&
            !file.isUntracked &&
            _diffFiles.isNotEmpty &&
            _diffFiles.first.hunks.isNotEmpty)
          Container(
            decoration: BoxDecoration(
              border: Border(
                top: BorderSide(color: theme.dividerColor),
              ),
            ),
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            child: Row(
              children: [
                const Expanded(
                  child: Text(
                    'Commit only some of these changes?',
                    style: TextStyle(fontSize: 11.5),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                TextButton.icon(
                  icon: const Icon(Icons.playlist_add_check, size: 16),
                  label: const Text('Select Lines…'),
                  onPressed: () => StageLinesDialog.show(
                    context,
                    controller: widget.controller,
                    tab: widget.tab,
                    diffFile: _diffFiles.first,
                    staged: _diffSource == _DiffSource.staged,
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _buildDiffContent(ThemeData theme, GitFileStatus? file) {
    if (file == null) {
      return const Center(
        child: Text(
          'Select a modified file to inspect changes.',
          style: TextStyle(fontSize: 12.5),
        ),
      );
    }
    if (_diffLoading) {
      return const DelayedSpinner();
    }
    if (_diffError != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: SelectableText(_diffError!),
        ),
      );
    }
    if (_isImage(file.path) &&
        (_oldImageBytes != null || _newImageBytes != null)) {
      return _buildImagePreview();
    }
    if (_diffFiles.isEmpty) {
      return Center(
        child: Text(
          'No differences for ${_diffSource.name}.',
          style: const TextStyle(fontSize: 12.5),
        ),
      );
    }
    return SvnDiffViewer(
      diffFiles: _diffFiles,
      viewMode: widget.controller.diffViewMode,
      isExpanded: widget.isDiffExpanded,
      activeFilePath: file.path,
      emptyMessage: 'No differences for ${_diffSource.name}.',
      hunkHeaderTrailingBuilder: _diffSource == _DiffSource.head
          ? null
          : _buildHunkTrailingActions,
    );
  }

  Widget _buildHunkTrailingActions(DiffFile file, DiffHunk hunk) {
    final isStaged = _diffSource == _DiffSource.staged;
    final compactStyle = TextButton.styleFrom(
      visualDensity: VisualDensity.compact,
      padding: const EdgeInsets.symmetric(horizontal: 6),
      minimumSize: const Size(0, 20),
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
    );
    if (isStaged) {
      return TextButton(
        style: compactStyle,
        onPressed: () => _applyHunk(file, hunk, cached: true, reverse: true),
        child: const Text('Unstage hunk', style: TextStyle(fontSize: 11)),
      );
    }
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        TextButton(
          style: compactStyle,
          onPressed: () => _applyHunk(file, hunk, cached: true, reverse: false),
          child: const Text('Stage hunk', style: TextStyle(fontSize: 11)),
        ),
        TextButton(
          style: compactStyle,
          onPressed: () async {
            final ok = await showAppConfirmDialog(
              context,
              title: 'Discard hunk',
              message: 'Discard this hunk? This cannot be undone.',
              confirmLabel: 'Discard',
              destructive: true,
            );
            if (ok) {
              await _applyHunk(file, hunk, cached: false, reverse: true);
            }
          },
          child: const Text(
            'Discard',
            style: TextStyle(fontSize: 11, color: Color(0xFFF85149)),
          ),
        ),
      ],
    );
  }

  Widget _buildImagePreview() {
    return Row(
      children: [
        Expanded(
          child: Column(
            children: [
              const Padding(
                padding: EdgeInsets.all(6),
                child: Text('HEAD', style: TextStyle(fontSize: 11.5)),
              ),
              Expanded(
                child: _oldImageBytes == null
                    ? const Center(child: Text('No previous image'))
                    : Center(child: Image.memory(_oldImageBytes!)),
              ),
            ],
          ),
        ),
        const VerticalDivider(width: 1),
        Expanded(
          child: Column(
            children: [
              const Padding(
                padding: EdgeInsets.all(6),
                child: Text('Current', style: TextStyle(fontSize: 11.5)),
              ),
              Expanded(
                child: _newImageBytes == null
                    ? const Center(child: Text('Deleted'))
                    : Center(child: Image.memory(_newImageBytes!)),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildCommitTab(BuildContext context) {
    final stagedFiles = widget.tab.files.where((f) => f.isStaged).toList();
    final recentMsgs = widget.controller.recentCommitMessages;
    final theme = Theme.of(context);
    final subjectLen = _commitMsgCtrl.text.split('\n').first.length;

    return Padding(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Text(
                'Commit Message',
                style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
              ),
              const Spacer(),
              Text(
                '$subjectLen / ${widget.controller.subjectLengthGuide} (72 max)',
                style: TextStyle(
                  fontSize: 10.5,
                  color: subjectLen > 72
                      ? const Color(0xFFF85149)
                      : subjectLen > widget.controller.subjectLengthGuide
                          ? const Color(0xFFD29922)
                          : theme.hintColor,
                ),
              ),
              const SizedBox(width: 4),
              IconButton(
                tooltip: 'Load commit template',
                icon: const Icon(Icons.description_outlined, size: 16),
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints.tightFor(
                  width: 24,
                  height: 24,
                ),
                onPressed: _loadTemplate,
              ),
              if (recentMsgs.isNotEmpty)
                PopupMenuButton<String>(
                  tooltip: 'Insert recent commit message',
                  icon: const Icon(Icons.history_edu, size: 17),
                  onSelected: (msg) {
                    _commitMsgCtrl.text = msg;
                    setState(() {});
                  },
                  itemBuilder: (_) => recentMsgs
                      .map(
                        (m) => PopupMenuItem(
                          height: 30,
                          value: m,
                          child: Text(
                            m,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 12),
                          ),
                        ),
                      )
                      .toList(),
                ),
            ],
          ),
          const SizedBox(height: 6),
          TextField(
            controller: _commitMsgCtrl,
            maxLines: 5,
            style: AppTheme.monoStyle(fontSize: 12.5),
            decoration: InputDecoration(
              hintText:
                  'Summary (${widget.controller.subjectLengthGuide} chars)\n\nDescription (wrap at 72 chars)',
            ),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 12),
          Text(
            'Staged Items (${stagedFiles.length})',
            style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 6),
          Expanded(
            child: Container(
              decoration: BoxDecoration(
                border: Border.all(color: theme.dividerColor),
                borderRadius: BorderRadius.circular(12),
                color: theme.scaffoldBackgroundColor,
              ),
              child: stagedFiles.isEmpty
                  ? const Center(
                      child: Padding(
                        padding: EdgeInsets.all(12),
                        child: Text(
                          'Tick files in the center table to stage them for commit.',
                          textAlign: TextAlign.center,
                          style: TextStyle(fontSize: 12),
                        ),
                      ),
                    )
                  : ListView.builder(
                      itemCount: stagedFiles.length,
                      itemBuilder: (context, i) {
                        final f = stagedFiles[i];
                        final color = _statusLetterColor(f, theme.brightness);
                        return ListTile(
                          dense: true,
                          visualDensity: VisualDensity.compact,
                          leading: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              StageCheckbox(
                                value: f.stageState,
                                onChanged: (_) => widget.controller
                                    .toggleStageFile(widget.tab, f),
                              ),
                              const SizedBox(width: 4),
                              SizedBox(
                                width: 14,
                                child: Text(
                                  _statusLetter(f),
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    fontWeight: FontWeight.w700,
                                    color: color,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          title: Text(
                            f.path,
                            style: AppTheme.monoStyle(fontSize: 11.5),
                            overflow: TextOverflow.ellipsis,
                          ),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (GitController.canEditInEditor(f))
                                IconButton(
                                  key: ValueKey(('commit_edit_file', f.path)),
                                  icon: const Icon(
                                    Icons.edit_outlined,
                                    size: 15,
                                  ),
                                  tooltip: 'Edit in new tab',
                                  onPressed: () => widget.controller
                                      .openFileEditor(widget.tab, f.path),
                                ),
                              IconButton(
                                icon: const Icon(
                                  Icons.playlist_add_check,
                                  size: 16,
                                ),
                                tooltip: 'Choose lines to unstage',
                                onPressed: () async {
                                  final diff = await widget.controller
                                      .gitService
                                      .diffStaged(
                                        widget.tab.repoRoot,
                                        path: f.path,
                                      );
                                  if (context.mounted &&
                                      diff.files.isNotEmpty) {
                                    await StageLinesDialog.show(
                                      context,
                                      controller: widget.controller,
                                      tab: widget.tab,
                                      diffFile: diff.files.first,
                                      staged: true,
                                    );
                                  }
                                },
                              ),
                              IconButton(
                                icon: const Icon(Icons.close, size: 15),
                                tooltip: 'Unstage file',
                                onPressed: () => widget.controller
                                    .toggleStageFile(widget.tab, f),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 10,
            runSpacing: 2,
            children: [
              _OptionCheck(
                label: 'Amend',
                value: _amend,
                onChanged: (v) async {
                  setState(() => _amend = v);
                  if (v && _commitMsgCtrl.text.trim().isEmpty) {
                    try {
                      final last = await widget.controller.gitService
                          .lastCommitMessage(widget.tab.repoRoot);
                      if (mounted) {
                        _commitMsgCtrl.text = last;
                        setState(() {});
                      }
                    } catch (_) {}
                  }
                },
              ),
              _OptionCheck(
                label: 'Sign-off',
                value: _signoff,
                onChanged: (v) => setState(() => _signoff = v),
              ),
              _OptionCheck(
                label: 'Sign',
                value: _gpgSign,
                onChanged: (v) => setState(() => _gpgSign = v),
              ),
              _OptionCheck(
                label: 'Bypass hooks',
                value: _noVerify,
                onChanged: (v) => setState(() => _noVerify = v),
              ),
            ],
          ),
          const SizedBox(height: 6),
          TextField(
            controller: _authorCtrl,
            style: const TextStyle(fontSize: 12),
            decoration: const InputDecoration(
              labelText: 'Author override (optional)',
              hintText: 'Name <email@example.com>',
              isDense: true,
            ),
          ),
          if (_commitError != null) ...[
            const SizedBox(height: 6),
            AppInlineMessage(_commitError!),
          ],
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  icon: const Icon(Icons.publish, size: 16),
                  label: Text('Commit ${stagedFiles.length} Item(s)'),
                  onPressed: _commitBusy || widget.tab.isBusy
                      ? null
                      : () => _doCommit(),
                ),
              ),
              if (widget.controller.showCommitAndPush) ...[
                const SizedBox(width: 8),
                OutlinedButton(
                  onPressed: _commitBusy || widget.tab.isBusy
                      ? null
                      : () => _doCommit(push: true),
                  child: const Text('Commit & Push'),
                ),
              ],
            ],
          ),
          const SizedBox(height: 6),
          OutlinedButton.icon(
            icon: const Icon(Icons.rate_review_outlined, size: 16),
            label: const Text('Export for Review…'),
            onPressed: widget.tab.isBusy
                ? null
                : () => showExportReviewDialog(
                    context,
                    controller: widget.controller,
                    tab: widget.tab,
                  ),
          ),
        ],
      ),
    );
  }

  /// Shown in the history pane when fetching the log failed.
  Widget _buildLogError(ThemeData theme, String message) {
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.error_outline, size: 28, color: theme.colorScheme.error),
          const SizedBox(height: 8),
          SelectableText(
            message.trim(),
            textAlign: TextAlign.center,
            maxLines: 6,
            style: TextStyle(fontSize: 12, color: theme.colorScheme.error),
          ),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            icon: const Icon(Icons.refresh, size: 14),
            label: const Text('Retry', style: TextStyle(fontSize: 12)),
            onPressed: () => _ensureHistoryLoaded(force: true),
          ),
        ],
      ),
    );
  }

  Widget _buildHistoryTab(BuildContext context) {
    final theme = Theme.of(context);
    final focusedPath = widget.tab.focusedPath;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: theme.dividerColor)),
          ),
          child: Row(
            children: [
              Expanded(
                child: SizedBox(
                  height: 30,
                  child: TextField(
                    controller: _logSearchCtrl,
                    style: const TextStyle(fontSize: 12),
                    decoration: const InputDecoration(
                      hintText: 'Search commit messages / authors…',
                      prefixIcon: Icon(Icons.search, size: 15),
                    ),
                    onSubmitted: (_) => _ensureHistoryLoaded(force: true),
                  ),
                ),
              ),
              const SizedBox(width: 6),
              FilterChip(
                label: const Text('File', style: TextStyle(fontSize: 11)),
                tooltip: focusedPath == null
                    ? 'Select a file to filter history to it'
                    : 'Filter history to $focusedPath',
                selected: _historyScopeToFile,
                visualDensity: VisualDensity.compact,
                onSelected: focusedPath == null
                    ? null
                    : (v) {
                        setState(() {
                          _historyScopeToFile = v;
                          _historyKey = null;
                        });
                        _ensureHistoryLoaded(force: true);
                      },
              ),
              const SizedBox(width: 6),
              OutlinedButton.icon(
                icon: const Icon(Icons.refresh, size: 14),
                label: const Text('Refresh', style: TextStyle(fontSize: 12)),
                style: OutlinedButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                ),
                onPressed: _logLoading
                    ? null
                    : () => _ensureHistoryLoaded(force: true),
              ),
            ],
          ),
        ),
        if (_logLoading) const LinearProgressIndicator(minHeight: 2),
        Expanded(
          flex: 5,
          child: _logEntries.isEmpty && !_logLoading
              ? Center(
                  child: _logError != null
                      ? _buildLogError(theme, _logError!)
                      : TextButton.icon(
                          icon: const Icon(Icons.history),
                          label: const Text('Load Repository History'),
                          onPressed: () => _ensureHistoryLoaded(force: true),
                        ),
                )
              : ListView.separated(
                  itemCount: _logEntries.length,
                  separatorBuilder: (_, _) =>
                      Divider(height: 1, color: theme.dividerColor),
                  itemBuilder: (context, index) {
                    final entry = _logEntries[index];
                    final isSelected = _selectedLogEntry?.sha == entry.sha;
                    return InkWell(
                      onTap: () => _selectLogEntry(entry),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 7,
                        ),
                        color: isSelected
                            ? theme.colorScheme.primary.withValues(alpha: 0.16)
                            : null,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                    vertical: 1,
                                  ),
                                  decoration: BoxDecoration(
                                    color: theme.colorScheme.primary.withValues(
                                      alpha: 0.16,
                                    ),
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: Text(
                                    entry.shortSha,
                                    style: AppTheme.monoStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w700,
                                      color: theme.colorScheme.primary,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    entry.authorName,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  entry.commitTime != null
                                      ? DesktopUtils.formatDate(
                                          entry.commitTime!,
                                        )
                                      : '',
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: theme.textTheme.bodySmall?.color
                                        ?.withValues(alpha: 0.7),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 4),
                            Text(
                              entry.subject,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 12),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
        ),
        if (_selectedLogEntry != null) ...[
          Divider(height: 1, color: theme.dividerColor),
          Expanded(
            flex: 6,
            child: _SelectedCommitDetails(
              controller: widget.controller,
              tab: widget.tab,
              entry: _selectedLogEntry!,
              diffFiles: _selectedLogDiffFiles,
              diffLoading: _selectedLogDiffLoading,
              diffError: _selectedLogDiffError,
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildBlameTab(BuildContext context) {
    final tab = widget.tab;
    final focusedPath = tab.focusedPath;
    if (focusedPath == null) {
      return const Center(
        child: Text(
          'Select a versioned file to view Git Blame.',
          style: TextStyle(fontSize: 12.5),
        ),
      );
    }

    final theme = Theme.of(context);
    if (_blameLoading) {
      return const Center(child: DelayedSpinner());
    }
    if (_blameError != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Text(_blameError!, style: const TextStyle(fontSize: 12)),
        ),
      );
    }
    if (_blameLines.isEmpty) {
      return const Center(
        child: Text('No blame data available.', style: TextStyle(fontSize: 12)),
      );
    }

    final shaStyle = AppTheme.monoStyle(
      fontSize: 11,
      color: theme.colorScheme.primary,
    );
    final authorStyle = AppTheme.monoStyle(
      fontSize: 11,
      color: theme.textTheme.bodySmall?.color?.withValues(alpha: 0.75),
    );
    final numberStyle = AppTheme.monoStyle(
      fontSize: 11,
      color: theme.textTheme.bodySmall?.color?.withValues(alpha: 0.55),
    );
    final codeStyle = AppTheme.monoStyle(fontSize: 12, height: 1.38);

    return SelectionArea(
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: SizedBox(
          width: 1400,
          child: ListView.builder(
            padding: const EdgeInsets.symmetric(vertical: 4),
            itemCount: _blameLines.length,
            addAutomaticKeepAlives: false,
            itemBuilder: (context, i) {
              final line = _blameLines[i];
              return Tooltip(
                message: '${line.shortSha} — ${line.summary}',
                child: InkWell(
                  onTap: () => widget.onJumpToCommit?.call(line.sha),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 1,
                    ),
                    child: Row(
                      children: [
                        SelectionContainer.disabled(
                          child: Row(
                            children: [
                              SizedBox(
                                width: 58,
                                child: Text(
                                  line.shortSha,
                                  maxLines: 1,
                                  softWrap: false,
                                  overflow: TextOverflow.clip,
                                  style: shaStyle,
                                ),
                              ),
                              SizedBox(
                                width: 82,
                                child: Text(
                                  line.author,
                                  maxLines: 1,
                                  softWrap: false,
                                  overflow: TextOverflow.ellipsis,
                                  style: authorStyle,
                                ),
                              ),
                              SizedBox(
                                width: 34,
                                child: Text(
                                  '${line.lineNumber}',
                                  textAlign: TextAlign.right,
                                  maxLines: 1,
                                  softWrap: false,
                                  style: numberStyle,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            line.content,
                            maxLines: 1,
                            softWrap: false,
                            overflow: TextOverflow.ellipsis,
                            style: codeStyle,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

class _DiffModeTextButton extends StatelessWidget {
  const _DiffModeTextButton({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = selected
        ? theme.colorScheme.onSurface
        : theme.colorScheme.onSurface.withValues(alpha: 0.6);
    return InkWell(
      borderRadius: BorderRadius.circular(4),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 2),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: selected ? FontWeight.w600 : FontWeight.normal,
            color: color,
            decoration: selected ? TextDecoration.underline : null,
            decorationColor: color,
          ),
        ),
      ),
    );
  }
}

class _OptionCheck extends StatelessWidget {
  const _OptionCheck({
    required this.label,
    required this.value,
    required this.onChanged,
  });

  final String label;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: () => onChanged(!value),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: 22,
            height: 22,
            child: Checkbox(
              value: value,
              onChanged: (v) => onChanged(v ?? false),
            ),
          ),
          const SizedBox(width: 2),
          Text(label, style: const TextStyle(fontSize: 11.5)),
        ],
      ),
    );
  }
}

class _SelectedCommitDetails extends StatelessWidget {
  const _SelectedCommitDetails({
    required this.controller,
    required this.tab,
    required this.entry,
    required this.diffFiles,
    required this.diffLoading,
    required this.diffError,
  });

  final GitController controller;
  final RepoTabState tab;
  final GitCommit entry;
  final List<DiffFile> diffFiles;
  final bool diffLoading;
  final String? diffError;

  void _openCommitDiffInTab() {
    controller.openDiffTab(
      DiffTabState(
        key: 'commit:${tab.repoRoot}:${entry.sha}',
        title: entry.shortSha,
        description: '${entry.shortSha} — ${entry.subject}',
        repoRoot: tab.repoRoot,
        content: (
          files: diffFiles,
          newFileText: null,
          unversionedPreview: null,
          error: diffError,
        ),
      ),
    );
  }

  void _openCommitDiffFullscreen(BuildContext context) {
    showDialog<void>(
      context: context,
      builder: (ctx) => Dialog.fullscreen(
        child: Scaffold(
          appBar: PreferredSize(
            preferredSize: const Size.fromHeight(44),
            child: Builder(
              builder: (context) {
                final theme = Theme.of(context);
                return Container(
                  height: 44,
                  padding: const EdgeInsets.only(left: 14, right: 8),
                  decoration: BoxDecoration(
                    color: theme.cardColor,
                    border: Border(
                      bottom: BorderSide(color: theme.dividerColor),
                    ),
                  ),
                  child: Row(
                    children: [
                      const AppIconBadge(
                        icon: Icons.difference_outlined,
                        size: 26,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          '${entry.shortSha} — ${entry.subject}',
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.close, size: 16),
                        tooltip: 'Close (Esc)',
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints.tightFor(
                          width: 28,
                          height: 28,
                        ),
                        onPressed: () => Navigator.pop(ctx),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
          body: ListenableBuilder(
            listenable: controller,
            builder: (context, _) => diffLoading
                ? const Center(child: CircularProgressIndicator(strokeWidth: 2))
                : SvnDiffViewer(
                    diffFiles: diffFiles,
                    viewMode: controller.diffViewMode,
                    onToggleViewMode: controller.setDiffViewMode,
                    isExpanded: true,
                    onToggleExpand: () => Navigator.pop(ctx),
                    onOpenInNewTab: diffFiles.isEmpty
                        ? null
                        : () {
                            Navigator.pop(ctx);
                            _openCommitDiffInTab();
                          },
                    emptyMessage:
                        'No text diff available for ${entry.shortSha}.',
                  ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final viewMode = controller.diffViewMode;
    final onToggleViewMode = controller.setDiffViewMode;
    return DefaultTabController(
      length: 2,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            child: SelectableText(
              '${entry.shortSha} — ${entry.subject.trim().isEmpty ? "(no commit message)" : entry.subject.trim()}',
              style: const TextStyle(fontSize: 12),
              maxLines: 3,
            ),
          ),
          const SizedBox(
            height: 30,
            child: TabBar(
              isScrollable: true,
              labelStyle: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
              ),
              unselectedLabelStyle: TextStyle(fontSize: 11.5),
              tabs: [
                Tab(text: 'Changed Paths'),
                Tab(text: 'Commit Diff'),
              ],
            ),
          ),
          Expanded(
            child: TabBarView(
              children: [
                ListView.builder(
                  itemCount: diffFiles.length,
                  itemBuilder: (context, i) {
                    final df = diffFiles[i];
                    return Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 3,
                      ),
                      child: Row(
                        children: [
                          SizedBox(
                            width: 18,
                            child: Text(
                              'M',
                              style: AppTheme.monoStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                                color: const Color(0xFF58A6FF),
                              ),
                            ),
                          ),
                          Expanded(
                            child: SelectableText(
                              df.newPath ?? df.oldPath ?? '',
                              style: AppTheme.monoStyle(fontSize: 11.5),
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
                diffLoading
                    ? const Center(
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : SvnDiffViewer(
                        diffFiles: diffFiles,
                        viewMode: viewMode,
                        onToggleViewMode: onToggleViewMode,
                        onToggleExpand: () =>
                            _openCommitDiffFullscreen(context),
                        onOpenInNewTab: diffFiles.isEmpty
                            ? null
                            : _openCommitDiffInTab,
                        emptyMessage:
                            diffError ??
                            'No text diff available for ${entry.shortSha}.',
                      ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
