import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:smart_vcs_kit/smart_vcs_kit.dart';

import '../../models/git_models.dart';
import '../../services/patch_builder.dart';
import '../../state/git_controller.dart';
import '../dialogs/stage_lines_dialog.dart';

enum _DiffSource { unstaged, staged, head }

/// Right-hand inspector pane with **Diff | Commit | History | Blame** tabs.
class InspectorPane extends StatefulWidget {
  const InspectorPane({
    super.key,
    required this.controller,
    required this.tab,
    this.onJumpToCommit,
  });

  final GitController controller;
  final RepoTabState tab;
  final ValueChanged<String>? onJumpToCommit;

  @override
  State<InspectorPane> createState() => _InspectorPaneState();
}

class _InspectorPaneState extends State<InspectorPane> {
  _DiffSource _diffSource = _DiffSource.unstaged;
  DiffViewMode _viewMode = DiffViewMode.sideBySide;

  String? _loadedKey;
  List<DiffFile> _diffFiles = const [];
  bool _diffLoading = false;
  String? _diffError;
  Uint8List? _oldImageBytes;
  Uint8List? _newImageBytes;

  // Commit tab state
  final TextEditingController _msgCtrl = TextEditingController();
  final TextEditingController _authorCtrl = TextEditingController();
  bool _amend = false;
  bool _signoff = false;
  bool _gpgSign = false;
  bool _noVerify = false;
  bool _commitBusy = false;
  String? _commitError;

  // History tab state
  String? _historyPath;
  List<GitCommit> _history = const [];
  GitCommit? _selectedCommit;
  List<DiffFile> _historyDiff = const [];
  bool _historyLoading = false;

  // Blame tab state
  String? _blamePath;
  List<GitBlameLine> _blame = const [];
  bool _blameLoading = false;

  static const _imageExts = {'.png', '.jpg', '.jpeg', '.gif', '.webp', '.bmp'};

  @override
  void dispose() {
    _msgCtrl.dispose();
    _authorCtrl.dispose();
    super.dispose();
  }

  GitFileStatus? get _focusedFile {
    final path = widget.tab.focusedPath;
    if (path == null) return null;
    for (final f in widget.tab.files) {
      if (f.path == path) return f;
    }
    return null;
  }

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
        try {
          oldBytes = await widget.controller.gitService.catBlobAsBytes(
            tab.repoRoot,
            'HEAD',
            file.path,
          );
        } catch (_) {}
        try {
          newBytes = await widget.controller.gitService.catBlobAsBytes(
            tab.repoRoot,
            ':0',
            file.path,
          );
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

      final result = switch (_diffSource) {
        _DiffSource.unstaged =>
          file.isUntracked
              ? await widget.controller.gitService.diffUntracked(
                  tab.repoRoot,
                  file.path,
                )
              : await widget.controller.gitService.diffWorktree(
                  tab.repoRoot,
                  path: file.path,
                ),
        _DiffSource.staged => await widget.controller.gitService.diffStaged(
          tab.repoRoot,
          path: file.path,
        ),
        _DiffSource.head => await widget.controller.gitService.diffRange(
          tab.repoRoot,
          'HEAD',
          '',
          path: file.path,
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

  Future<void> _ensureHistoryLoaded() async {
    final path = widget.tab.focusedPath;
    if (path == null || path == _historyPath) return;
    _historyPath = path;
    setState(() {
      _historyLoading = true;
      _history = const [];
      _selectedCommit = null;
      _historyDiff = const [];
    });
    try {
      final commits = await widget.controller.gitService.fileHistory(
        widget.tab.repoRoot,
        path,
      );
      if (mounted && _historyPath == path) {
        setState(() {
          _history = commits;
          _historyLoading = false;
        });
      }
    } catch (_) {
      if (mounted && _historyPath == path) {
        setState(() => _historyLoading = false);
      }
    }
  }

  Future<void> _selectHistoryCommit(GitCommit commit) async {
    setState(() {
      _selectedCommit = commit;
      _historyDiff = const [];
    });
    try {
      final diff = await widget.controller.gitService.diffCommit(
        widget.tab.repoRoot,
        commit.sha,
        path: _historyPath,
      );
      if (mounted && _selectedCommit?.sha == commit.sha) {
        setState(() => _historyDiff = diff.files);
      }
    } catch (_) {}
  }

  Future<void> _ensureBlameLoaded() async {
    final path = widget.tab.focusedPath;
    if (path == null || path == _blamePath) return;
    _blamePath = path;
    setState(() {
      _blameLoading = true;
      _blame = const [];
    });
    try {
      final lines = await widget.controller.gitService.blame(
        widget.tab.repoRoot,
        path,
      );
      if (mounted && _blamePath == path) {
        setState(() {
          _blame = lines;
          _blameLoading = false;
        });
      }
    } catch (_) {
      if (mounted && _blamePath == path) {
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
      if (mounted) {
        setState(() => _diffError = e.toString());
      }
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
      if (push) {
        await widget.controller.gitService.push(tab.repoRoot);
      }
      _msgCtrl.clear();
      _amend = false;
      await widget.controller.refreshTab(tab);
    } catch (e) {
      if (mounted) setState(() => _commitError = e.toString());
    } finally {
      if (mounted) setState(() => _commitBusy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final activeTab = widget.controller.inspectorTab;
    if (activeTab == InspectorTab.diff) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _ensureDiffLoaded());
    } else if (activeTab == InspectorTab.history) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _ensureHistoryLoaded(),
      );
    } else if (activeTab == InspectorTab.blame) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _ensureBlameLoaded());
    }

    return Column(
      children: [
        AppTabStrip(
          tabs: const [
            AppTabItem('Diff'),
            AppTabItem('Commit'),
            AppTabItem('History'),
            AppTabItem('Blame'),
          ],
          selectedIndex: activeTab.index,
          onSelected: (i) =>
              widget.controller.setInspectorTab(InspectorTab.values[i]),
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
    );
  }

  Widget _buildDiffTab(BuildContext context) {
    final theme = Theme.of(context);
    final file = _focusedFile;

    return Column(
      children: [
        Container(
          height: 32,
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
              if (file != null &&
                  !file.isUntracked &&
                  _diffFiles.isNotEmpty &&
                  _diffFiles.first.hunks.isNotEmpty)
                TextButton.icon(
                  icon: const Icon(Icons.playlist_add_check, size: 14),
                  label: const Text('Lines…', style: TextStyle(fontSize: 11)),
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
        if (_diffError != null)
          Padding(
            padding: const EdgeInsets.all(8),
            child: AppInlineMessage(_diffError!),
          ),
        if (_diffFiles.isNotEmpty && _diffFiles.first.hunks.isNotEmpty)
          _buildHunkQuickActions(theme, _diffFiles.first),
        Expanded(
          child: _diffLoading
              ? const Center(child: DelayedSpinner())
              : file != null &&
                      _isImage(file.path) &&
                      (_oldImageBytes != null || _newImageBytes != null)
                  ? _buildImagePreview()
                  : SvnDiffViewer(
                      diffFiles: _diffFiles,
                      viewMode: _viewMode,
                      onToggleViewMode: (m) => setState(() => _viewMode = m),
                      emptyMessage: file == null
                          ? 'Select a file to inspect changes.'
                          : 'No differences for ${_diffSource.name}.',
                    ),
        ),
      ],
    );
  }

  Widget _buildHunkQuickActions(ThemeData theme, DiffFile file) {
    final isStaged = _diffSource == _DiffSource.staged;
    return Container(
      constraints: const BoxConstraints(maxHeight: 90),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.3),
        border: Border(bottom: BorderSide(color: theme.dividerColor)),
      ),
      child: ListView.builder(
        shrinkWrap: true,
        itemCount: file.hunks.length,
        itemBuilder: (context, i) {
          final hunk = file.hunks[i];
          return Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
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
                    onPressed: () => _applyHunk(
                      file,
                      hunk,
                      cached: true,
                      reverse: true,
                    ),
                    child: const Text(
                      'Unstage hunk',
                      style: TextStyle(fontSize: 11),
                    ),
                  )
                else ...[
                  TextButton(
                    onPressed: () => _applyHunk(
                      file,
                      hunk,
                      cached: true,
                      reverse: false,
                    ),
                    child: const Text(
                      'Stage hunk',
                      style: TextStyle(fontSize: 11),
                    ),
                  ),
                  TextButton(
                    onPressed: () => _applyHunk(
                      file,
                      hunk,
                      cached: false,
                      reverse: true,
                    ),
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
    final subjectLen = _msgCtrl.text.split('\n').first.length;

    return Padding(
      padding: const EdgeInsets.all(10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Text(
                'Staged (${staged.length})',
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const Spacer(),
              Text(
                '$subjectLen / 50 (72 max)',
                style: TextStyle(
                  fontSize: 11,
                  color: subjectLen > 72
                      ? const Color(0xFFF85149)
                      : subjectLen > 50
                          ? const Color(0xFFD29922)
                          : theme.colorScheme.onSurface.withValues(alpha: 0.6),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          SizedBox(
            height: 90,
            child: staged.isEmpty
                ? Center(
                    child: Text(
                      'No staged files',
                      style: TextStyle(
                        fontSize: 12,
                        color: theme.colorScheme.onSurface.withValues(
                          alpha: 0.5,
                        ),
                      ),
                    ),
                  )
                : ListView.builder(
                    itemCount: staged.length,
                    itemExtent: 24,
                    itemBuilder: (context, i) => Row(
                      children: [
                        StageCheckbox(
                          value: staged[i].stageState,
                          onChanged: (_) => widget.controller.toggleStageFile(
                            widget.tab,
                            staged[i],
                          ),
                        ),
                        const SizedBox(width: 4),
                        Expanded(
                          child: Text(
                            staged[i].path,
                            overflow: TextOverflow.ellipsis,
                            style: AppTheme.monoStyle(fontSize: 11.5),
                          ),
                        ),
                      ],
                    ),
                  ),
          ),
          const SizedBox(height: 8),
          Expanded(
            child: TextField(
              controller: _msgCtrl,
              maxLines: null,
              expands: true,
              textAlignVertical: TextAlignVertical.top,
              style: AppTheme.monoStyle(fontSize: 12.5),
              decoration: const InputDecoration(
                hintText: 'Summary (50 chars)\n\nDescription (wrap at 72 chars)',
                border: OutlineInputBorder(),
              ),
              onChanged: (_) => setState(() {}),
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
                child: FilledButton(
                  onPressed: _commitBusy ? null : () => _doCommit(),
                  child: const Text('Commit'),
                ),
              ),
              const SizedBox(width: 8),
              OutlinedButton(
                onPressed: _commitBusy ? null : () => _doCommit(push: true),
                child: const Text('Commit & Push'),
              ),
            ],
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
    if (_historyLoading) return const Center(child: DelayedSpinner());
    return Column(
      children: [
        Expanded(
          child: ListView.builder(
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
                  '${c.shortSha} • ${c.authorName}',
                  style: AppTheme.monoStyle(
                    fontSize: 11,
                    color: theme.colorScheme.onSurface.withValues(alpha: 0.65),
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
                    width: 60,
                    child: Text(
                      line.shortSha,
                      style: AppTheme.monoStyle(
                        fontSize: 11,
                        color: theme.colorScheme.primary,
                      ),
                    ),
                  ),
                  SizedBox(
                    width: 96,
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
                    width: 36,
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
