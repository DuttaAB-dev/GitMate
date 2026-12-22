import 'dart:io';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:smart_vcs_kit/smart_vcs_kit.dart';

import '../../models/git_models.dart';
import '../../services/patch_builder.dart';
import '../../state/git_controller.dart';
import '../dialogs/export_review_dialog.dart';
import '../dialogs/conflict_resolver_dialog.dart';
import '../dialogs/stage_lines_dialog.dart';

enum _DiffSource { unstaged, staged, head }

/// Full-parity right-hand inspector pane adapted from `Smart-SVN-Client`,
/// with **Diff | Commit | History | Blame** tabs.
class InspectorPane extends StatefulWidget {
  const InspectorPane({
    super.key,
    required this.controller,
    required this.tab,
    this.isDiffExpanded = false,
    this.onToggleDiffExpand,
    this.onCollapse,
    this.onJumpToCommit,
  });

  final GitController controller;
  final RepoTabState tab;
  final bool isDiffExpanded;
  final VoidCallback? onToggleDiffExpand;
  final VoidCallback? onCollapse;
  final ValueChanged<String>? onJumpToCommit;

  @override
  State<InspectorPane> createState() => _InspectorPaneState();
}

class _InspectorPaneState extends State<InspectorPane> {
  _DiffSource _diffSource = _DiffSource.unstaged;

  String? _loadedKey;
  List<DiffFile> _diffFiles = const [];
  bool _diffLoading = false;
  String? _diffError;
  Uint8List? _oldImageBytes;
  Uint8List? _newImageBytes;

  // Commit tab state
  late final TextEditingController _msgCtrl = TextEditingController(
    text: widget.tab.commitMessageDraft,
  )..addListener(_storeDraft);
  final TextEditingController _authorCtrl = TextEditingController();
  bool _amend = false;
  late bool _signoff = widget.controller.signOffDefault;
  bool _gpgSign = false;
  bool _noVerify = false;
  bool _commitBusy = false;
  String? _commitError;

  // History tab state
  String? _historyPath;
  String? _historyError;
  final TextEditingController _historySearchCtrl = TextEditingController();
  List<GitCommit> _history = const [];
  GitCommit? _selectedCommit;
  List<DiffFile> _historyDiff = const [];
  bool _historyLoading = false;

  // Blame tab state
  String? _blameKey;
  List<GitBlameLine> _blame = const [];
  bool _blameLoading = false;

  static const _imageExts = {'.png', '.jpg', '.jpeg', '.gif', '.webp', '.bmp'};

  void _storeDraft() => widget.tab.commitMessageDraft = _msgCtrl.text;

  @override
  void didUpdateWidget(covariant InspectorPane oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.tab, widget.tab)) {
      _msgCtrl.text = widget.tab.commitMessageDraft;
      _loadedKey = null;
      _historyPath = null;
      _historyError = null;
      _blameKey = null;
    }
  }

  @override
  void dispose() {
    _msgCtrl.dispose();
    _authorCtrl.dispose();
    _historySearchCtrl.dispose();
    super.dispose();
  }

  GitFileStatus? get _focusedFile =>
      widget.tab.focusedPath == null
          ? null
          : widget.tab.entryFor(widget.tab.focusedPath!);

  bool _isImage(String path) =>
      _imageExts.contains(p.extension(path).toLowerCase());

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
    final path = widget.tab.focusedPath;
    if (path == null || (!force && path == _historyPath)) return;
    _historyPath = path;
    setState(() {
      _historyLoading = true;
      _historyError = null;
      _history = const [];
      _selectedCommit = null;
      _historyDiff = const [];
    });
    try {
      final q = _historySearchCtrl.text.trim();
      final commits = await widget.controller.gitService.log(
        widget.tab.repoRoot,
        path: path,
        follow: true,
        grep: q.isEmpty ? null : q,
        maxCount: 200,
      );
      if (mounted && _historyPath == path) {
        setState(() {
          _history = commits;
          _historyLoading = false;
        });
      }
    } catch (e) {
      if (mounted && _historyPath == path) {
        setState(() {
          _historyError = e.toString();
          _historyLoading = false;
        });
      }
    }
  }

  Future<void> _selectHistoryCommit(GitCommit commit) async {
    setState(() {
      _selectedCommit = commit;
      _historyDiff = const [];
    });
    try {
      final opts = widget.controller.displayDiffOptions;
      final diff = await widget.controller.gitService.diffCommit(
        widget.tab.repoRoot,
        commit.sha,
        path: _historyPath,
        ignoreWhitespace: opts.ignoreWhitespace,
        contextLines: opts.contextLines,
        wordDiff: opts.wordDiff,
        renameDetection: opts.renameDetection,
      );
      if (mounted && _selectedCommit?.sha == commit.sha) {
        setState(() => _historyDiff = diff.files);
      }
    } catch (_) {}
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
      _blame = const [];
    });
    try {
      final lines = await widget.controller.gitService.blame(
        widget.tab.repoRoot,
        path,
      );
      if (mounted && _blameKey == key) {
        setState(() {
          _blame = lines;
          _blameLoading = false;
        });
      }
    } catch (_) {
      if (mounted && _blameKey == key) {
        setState(() => _blameLoading = false);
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
        _msgCtrl.text = tpl;
        setState(() {});
      }
    } catch (e) {
      if (mounted) DesktopUtils.showToast(context, '$e', isError: true);
    }
  }

  Future<void> _doCommit({bool push = false}) async {
    final tab = widget.tab;
    final msg = _msgCtrl.text.trim();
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
      _msgCtrl.clear();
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

  String _relativeDate(DateTime? dt) {
    if (dt == null) return '';
    final diff = DateTime.now().difference(dt);
    if (diff.inMinutes < 1) return 'now';
    if (diff.inHours < 1) return '${diff.inMinutes}m';
    if (diff.inDays < 1) return '${diff.inHours}h';
    if (diff.inDays < 30) return '${diff.inDays}d';
    if (diff.inDays < 365) return '${diff.inDays ~/ 30}mo';
    return '${diff.inDays ~/ 365}y';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final activeTab = widget.controller.inspectorTab;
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
            selectedIndex: activeTab.index,
            onSelected: (i) =>
                widget.controller.setInspectorTab(InspectorTab.values[i]),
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
          Expanded(
            child: switch (activeTab) {
              InspectorTab.diff => _buildDiffTab(context),
              InspectorTab.commit => _buildCommitTab(context),
              InspectorTab.history => _buildHistoryTab(context),
              InspectorTab.blame => _buildBlameTab(context),
            },
          ),
        ],
      ),
    );
  }

  Widget _buildDiffTab(BuildContext context) {
    final theme = Theme.of(context);
    final file = _focusedFile;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (file != null && file.isConflicted)
          Container(
            padding: const EdgeInsets.fromLTRB(10, 4, 6, 4),
            decoration: BoxDecoration(
              color: AppInlineMessage.colorFor(
                AppMessageKind.warning,
                theme,
              ).withValues(alpha: 0.12),
              border: Border(bottom: BorderSide(color: theme.dividerColor)),
            ),
            child: Row(
              children: [
                Icon(
                  Icons.call_merge,
                  size: 15,
                  color: AppInlineMessage.colorFor(
                    AppMessageKind.warning,
                    theme,
                  ),
                ),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text(
                    'Conflicted file — resolve conflict markers before committing.',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12),
                  ),
                ),
                TextButton(
                  onPressed: () => showConflictResolver(
                    context,
                    controller: widget.controller,
                    tab: widget.tab,
                    focusPath: file.path,
                  ),
                  child: const Text('Resolve…'),
                ),
                TextButton(
                  onPressed: () =>
                      widget.controller.openFileEditor(widget.tab, file.path),
                  child: const Text('Edit'),
                ),
              ],
            ),
          ),
        Container(
          height: 34,
          padding: const EdgeInsets.symmetric(horizontal: 8),
          decoration: BoxDecoration(
            color: theme.colorScheme.surface,
            border: Border(bottom: BorderSide(color: theme.dividerColor)),
          ),
          child: Row(
            children: [
              for (final src in _DiffSource.values)
                Padding(
                  padding: const EdgeInsets.only(right: 4),
                  child: ChoiceChip(
                    label: Text(
                      switch (src) {
                        _DiffSource.unstaged => 'Unstaged',
                        _DiffSource.staged => 'Staged',
                        _DiffSource.head => 'vs HEAD',
                      },
                      style: const TextStyle(fontSize: 11),
                    ),
                    selected: _diffSource == src,
                    visualDensity: VisualDensity.compact,
                    onSelected: (_) {
                      setState(() {
                        _diffSource = src;
                        _loadedKey = null;
                      });
                    },
                  ),
                ),
              const Spacer(),
              if (_diffSource != _DiffSource.head &&
                  file != null &&
                  !file.isUntracked &&
                  _diffFiles.isNotEmpty &&
                  _diffFiles.first.hunks.isNotEmpty)
                TextButton.icon(
                  icon: const Icon(Icons.playlist_add_check, size: 15),
                  label: const Text(
                    'Select Lines…',
                    style: TextStyle(fontSize: 11),
                  ),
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
        if (_diffError != null)
          Padding(
            padding: const EdgeInsets.all(8),
            child: AppInlineMessage(_diffError!),
          ),
        Expanded(
          child: _diffLoading
              ? const Center(child: DelayedSpinner())
              : file != null &&
                      _isImage(file.path) &&
                      (_oldImageBytes != null || _newImageBytes != null)
                  ? _buildImagePreview()
                  : SvnDiffViewer(
                      diffFiles: _diffFiles,
                      viewMode: widget.controller.diffViewMode,
                      onToggleViewMode: widget.controller.setDiffViewMode,
                      isExpanded: widget.isDiffExpanded,
                      onToggleExpand: widget.onToggleDiffExpand,
                      activeFilePath: file?.path,
                      onOpenInNewTab: file == null
                          ? null
                          : () => widget.controller.openWorkingCopyDiffTab(
                              widget.tab,
                              file.path,
                              staged: _diffSource == _DiffSource.staged,
                            ),
                      onRefresh: () {
                        setState(() => _loadedKey = null);
                        _ensureDiffLoaded();
                      },
                      emptyMessage: file == null
                          ? 'Select a file to inspect changes.'
                          : 'No differences for ${_diffSource.name}.',
                    ),
        ),
        if (_diffSource != _DiffSource.head &&
            _diffFiles.isNotEmpty &&
            _diffFiles.first.hunks.isNotEmpty)
          _buildHunkQuickActions(theme, _diffFiles.first),
      ],
    );
  }

  Widget _buildHunkQuickActions(ThemeData theme, DiffFile file) {
    final isStaged = _diffSource == _DiffSource.staged;
    return Container(
      constraints: const BoxConstraints(maxHeight: 84),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.3),
        border: Border(top: BorderSide(color: theme.dividerColor)),
      ),
      child: ListView.builder(
        shrinkWrap: true,
        itemCount: file.hunks.length,
        itemBuilder: (context, i) {
          final hunk = file.hunks[i];
          return Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    hunk.header,
                    overflow: TextOverflow.ellipsis,
                    style: AppTheme.monoStyle(fontSize: 10.5),
                  ),
                ),
                if (isStaged)
                  TextButton(
                    onPressed: () =>
                        _applyHunk(file, hunk, cached: true, reverse: true),
                    child: const Text(
                      'Unstage hunk',
                      style: TextStyle(fontSize: 11),
                    ),
                  )
                else ...[
                  TextButton(
                    onPressed: () =>
                        _applyHunk(file, hunk, cached: true, reverse: false),
                    child: const Text(
                      'Stage hunk',
                      style: TextStyle(fontSize: 11),
                    ),
                  ),
                  TextButton(
                    onPressed: () =>
                        _applyHunk(file, hunk, cached: false, reverse: true),
                    child: const Text(
                      'Discard',
                      style: TextStyle(fontSize: 11, color: Color(0xFFF85149)),
                    ),
                  ),
                ],
              ],
            ),
          );
        },
      ),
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
    final theme = Theme.of(context);
    final staged = widget.tab.files.where((f) => f.isStaged).toList();
    final recentMsgs = widget.controller.recentCommitMessages;
    final subjectLen = _msgCtrl.text.split('\n').first.length;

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
                '$subjectLen / 50 (72 max)',
                style: TextStyle(
                  fontSize: 10.5,
                  color: subjectLen > 72
                      ? const Color(0xFFF85149)
                      : subjectLen > 50
                          ? const Color(0xFFD29922)
                          : theme.hintColor,
                ),
              ),
              const SizedBox(width: 4),
              IconButton(
                tooltip: 'Load commit template',
                icon: const Icon(Icons.description_outlined, size: 16),
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints.tightFor(width: 24, height: 24),
                onPressed: _loadTemplate,
              ),
              if (recentMsgs.isNotEmpty)
                PopupMenuButton<String>(
                  tooltip: 'Insert recent commit message',
                  icon: const Icon(Icons.history_edu, size: 16),
                  onSelected: (msg) {
                    _msgCtrl.text = msg;
                    setState(() {});
                  },
                  itemBuilder: (_) => [
                    for (final m in recentMsgs)
                      PopupMenuItem(
                        height: 30,
                        value: m,
                        child: Text(
                          m,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 12),
                        ),
                      ),
                  ],
                ),
            ],
          ),
          const SizedBox(height: 6),
          TextField(
            controller: _msgCtrl,
            maxLines: 5,
            style: AppTheme.monoStyle(fontSize: 12.5),
            decoration: InputDecoration(
              hintText:
                  'Summary (${widget.controller.subjectLengthGuide} chars)\n\nDescription (wrap at 72 chars)',
            ),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 10),
          Text(
            'Staged Items (${staged.length})',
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
              child: staged.isEmpty
                  ? const Center(
                      child: Padding(
                        padding: EdgeInsets.all(12),
                        child: Text(
                          'Tick files in the center table with the green plus to stage them.',
                          textAlign: TextAlign.center,
                          style: TextStyle(fontSize: 12),
                        ),
                      ),
                    )
                  : ListView.builder(
                      itemCount: staged.length,
                      itemBuilder: (context, i) {
                        final f = staged[i];
                        return ListTile(
                          dense: true,
                          visualDensity: VisualDensity.compact,
                          leading: StageCheckbox(
                            value: f.stageState,
                            onChanged: (_) => widget.controller
                                .toggleStageFile(widget.tab, f),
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
                                tooltip: 'Unstage lines…',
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
                  if (v && _msgCtrl.text.trim().isEmpty) {
                    try {
                      final last = await widget.controller.gitService
                          .lastCommitMessage(widget.tab.repoRoot);
                      if (mounted) {
                        _msgCtrl.text = last;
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
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  icon: const Icon(Icons.publish, size: 16),
                  label: Text('Commit (${staged.length})'),
                  onPressed: _commitBusy ? null : () => _doCommit(),
                ),
              ),
              if (widget.controller.showCommitAndPush) ...[
                const SizedBox(width: 8),
                OutlinedButton(
                  onPressed: _commitBusy ? null : () => _doCommit(push: true),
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

  Widget _buildHistoryTab(BuildContext context) {
    final theme = Theme.of(context);
    if (widget.tab.focusedPath == null) {
      return const Center(
        child: Text(
          'Select a file to view its history.',
          style: TextStyle(fontSize: 12),
        ),
      );
    }
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(6),
          child: SizedBox(
            height: 28,
            child: TextField(
              controller: _historySearchCtrl,
              style: const TextStyle(fontSize: 12),
              decoration: InputDecoration(
                hintText: 'Filter commits…',
                prefixIcon: const Icon(Icons.search, size: 14),
                suffixIcon: IconButton(
                  icon: const Icon(Icons.refresh, size: 14),
                  padding: EdgeInsets.zero,
                  onPressed: () => _ensureHistoryLoaded(force: true),
                ),
                contentPadding: const EdgeInsets.symmetric(horizontal: 8),
              ),
              onSubmitted: (_) => _ensureHistoryLoaded(force: true),
            ),
          ),
        ),
        Expanded(
          child: _historyLoading
              ? const Center(child: DelayedSpinner())
              : _historyError != null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        AppInlineMessage(_historyError!),
                        const SizedBox(height: 8),
                        OutlinedButton.icon(
                          icon: const Icon(Icons.refresh, size: 15),
                          label: const Text('Retry'),
                          onPressed: () => _ensureHistoryLoaded(force: true),
                        ),
                      ],
                    ),
                  ),
                )
              : ListView.builder(
                  itemCount: _history.length,
                  itemBuilder: (context, i) {
                    final c = _history[i];
                    final selected = _selectedCommit?.sha == c.sha;
                    return ListTile(
                      dense: true,
                      selected: selected,
                      title: Text(
                        c.subject,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 12),
                      ),
                      subtitle: Text(
                        '${c.shortSha} • ${c.authorName} • ${_relativeDate(c.commitTime)}',
                        style: AppTheme.monoStyle(
                          fontSize: 11,
                          color: theme.colorScheme.onSurface.withValues(
                            alpha: 0.65,
                          ),
                        ),
                      ),
                      onTap: () => _selectHistoryCommit(c),
                    );
                  },
                ),
        ),
        if (_selectedCommit != null) ...[
          const Divider(height: 1),
          Expanded(
            child: SvnDiffViewer(
              diffFiles: _historyDiff,
              viewMode: DiffViewMode.unified,
              emptyMessage: 'No diff available.',
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildBlameTab(BuildContext context) {
    final theme = Theme.of(context);
    if (widget.tab.focusedPath == null) {
      return const Center(
        child: Text(
          'Select a file to view blame annotations.',
          style: TextStyle(fontSize: 12),
        ),
      );
    }
    if (_blameLoading) return const Center(child: DelayedSpinner());
    return ListView.builder(
      itemCount: _blame.length,
      itemExtent: 20,
      itemBuilder: (context, i) {
        final line = _blame[i];
        return Tooltip(
          message: '${line.shortSha} — ${line.summary}',
          child: InkWell(
            onTap: () => widget.onJumpToCommit?.call(line.sha),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              child: Row(
                children: [
                  SizedBox(
                    width: 58,
                    child: Text(
                      line.shortSha,
                      style: AppTheme.monoStyle(
                        fontSize: 11,
                        color: theme.colorScheme.primary,
                      ),
                    ),
                  ),
                  SizedBox(
                    width: 82,
                    child: Text(
                      line.author,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11,
                        color: theme.colorScheme.onSurface.withValues(
                          alpha: 0.65,
                        ),
                      ),
                    ),
                  ),
                  SizedBox(
                    width: 30,
                    child: Text(
                      _relativeDate(line.authorTime),
                      style: TextStyle(
                        fontSize: 10,
                        color: theme.hintColor,
                      ),
                    ),
                  ),
                  SizedBox(
                    width: 34,
                    child: Text(
                      '${line.lineNumber}',
                      textAlign: TextAlign.right,
                      style: AppTheme.monoStyle(
                        fontSize: 10.5,
                        color: theme.colorScheme.onSurface.withValues(
                          alpha: 0.45,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      line.content,
                      overflow: TextOverflow.ellipsis,
                      style: AppTheme.monoStyle(fontSize: 11.5),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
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
