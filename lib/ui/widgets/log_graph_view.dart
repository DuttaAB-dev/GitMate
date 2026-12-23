import 'dart:math' as math;

import 'package:file_selector/file_selector.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:smart_vcs_kit/smart_vcs_kit.dart';

import '../../models/commit_graph.dart';
import '../../models/git_models.dart';
import '../../services/git_service_advanced.dart';
import '../../state/git_controller.dart';
import '../../state/git_controller_refs_ext.dart';
import '../dialogs/rebase_dialog.dart';
import 'min_width_scroll.dart';
import 'pinned_vertical_scrollbar.dart';

/// Virtualised Log & Commit Graph view with 500-commit paging, full filters
/// (branch, message, author, path, pickaxe `-S`, date range, first-parent,
/// no-merges), horizontal scroll frame, `CustomPainter` lane graph, ref chips,
/// commit context menu, and a resizable details pane.
class LogGraphView extends StatefulWidget {
  const LogGraphView({
    super.key,
    required this.controller,
    required this.tab,
    this.initialCommitSha,
    this.onClose,
  });

  final GitController controller;
  final RepoTabState tab;
  final String? initialCommitSha;
  final VoidCallback? onClose;

  @override
  State<LogGraphView> createState() => _LogGraphViewState();
}

class _LogGraphViewState extends State<LogGraphView> {
  int get _pageSize => widget.controller.logPageSize;
  static const double _rowHeight = 22.0;

  final ScrollController _scrollCtrl = ScrollController();
  final ScrollController _hScrollCtrl = ScrollController();
  final TextEditingController _searchCtrl = TextEditingController();
  final TextEditingController _authorCtrl = TextEditingController();
  final TextEditingController _pathCtrl = TextEditingController();
  final TextEditingController _pickaxeCtrl = TextEditingController();

  List<GitCommit> _commits = [];
  List<GraphRow> _rows = const [];
  bool _loading = false;
  bool _loadingMore = false;
  bool _hasMore = true;
  bool _showMoreFilters = false;
  String? _error;

  String _branchScope = 'all';
  bool _firstParent = false;
  bool _noMerges = false;
  String? _since;
  String? _until;

  double _detailsHeight = 240;

  GitCommit? _selected;
  GitCommit? _compareAnchor;
  List<GitChangedFile> _changedFiles = const [];
  String? _selectedFilePath;
  List<DiffFile> _fileDiff = const [];
  bool _detailsLoading = false;

  static final DateFormat _dateFmt = DateFormat('yyyy-MM-dd HH:mm');

  @override
  void initState() {
    super.initState();
    _scrollCtrl.addListener(_onScroll);
    _load(reset: true);
  }

  @override
  void didUpdateWidget(covariant LogGraphView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.tab != widget.tab) {
      _load(reset: true);
    } else if (widget.initialCommitSha != null &&
        widget.initialCommitSha != oldWidget.initialCommitSha) {
      _jumpToSha(widget.initialCommitSha!);
    }
  }

  @override
  void dispose() {
    _scrollCtrl.dispose();
    _hScrollCtrl.dispose();
    _searchCtrl.dispose();
    _authorCtrl.dispose();
    _pathCtrl.dispose();
    _pickaxeCtrl.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!_hasMore || _loading || _loadingMore) return;
    if (_scrollCtrl.position.pixels >=
        _scrollCtrl.position.maxScrollExtent - 200) {
      _load(reset: false);
    }
  }

  Future<void> _load({required bool reset}) async {
    if (_loading || _loadingMore) return;
    setState(() {
      if (reset) {
        _loading = true;
        _commits = [];
        _rows = const [];
        _hasMore = true;
      } else {
        _loadingMore = true;
      }
      _error = null;
    });

    final skip = reset ? 0 : _commits.length;
    final query = _searchCtrl.text.trim();
    final author = _authorCtrl.text.trim();
    final path = _pathCtrl.text.trim();
    final pickaxe = _pickaxeCtrl.text.trim();
    try {
      final showRemotes = widget.controller.showRemoteBranchesInGraph;
      final isAll = _branchScope == 'all';
      final effectiveAll = isAll && showRemotes;
      final effectiveRefs = isAll
          ? (showRemotes ? const <String>[] : const ['--branches', '--tags'])
          : (_branchScope == 'current' ? const <String>[] : [_branchScope]);
      final pageSize = _pageSize;
      final batch = await widget.controller.searchLogOr(
        widget.tab,
        query: query,
        all: effectiveAll,
        refs: effectiveRefs,
        maxCount: pageSize,
        skip: skip,
        path: path.isEmpty ? null : path,
        author: author.isEmpty ? null : author,
        pickaxe: pickaxe.isEmpty ? null : pickaxe,
        since: _since,
        until: _until,
        firstParent: _firstParent,
        noMerges: _noMerges,
        topoOrder: widget.controller.graphTopoOrder,
      );
      if (!mounted) return;
      final merged = reset ? batch : [..._commits, ...batch];
      setState(() {
        _commits = merged;
        _rows = computeCommitGraph(merged);
        _hasMore = batch.length >= pageSize;
        _loading = false;
        _loadingMore = false;
      });
      if (reset && widget.initialCommitSha != null) {
        _jumpToSha(widget.initialCommitSha!);
      } else if (reset && merged.isNotEmpty && _selected == null) {
        _selectCommit(merged.first);
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = e.toString();
          _loading = false;
          _loadingMore = false;
        });
      }
    }
  }

  void _jumpToSha(String sha) {
    final idx = _rows.indexWhere((r) => r.commit.sha.startsWith(sha));
    if (idx < 0) return;
    _selectCommit(_rows[idx].commit);
    if (_scrollCtrl.hasClients) {
      _scrollCtrl.animateTo(
        (idx * _rowHeight).clamp(0, _scrollCtrl.position.maxScrollExtent),
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOut,
      );
    }
  }

  Future<void> _selectCommit(GitCommit commit) async {
    setState(() {
      _selected = commit;
      _changedFiles = const [];
      _selectedFilePath = null;
      _fileDiff = const [];
      _detailsLoading = true;
    });
    try {
      final files = await widget.controller.gitService.changedFiles(
        widget.tab.repoRoot,
        commit.sha,
      );
      if (mounted && _selected?.sha == commit.sha) {
        setState(() {
          _changedFiles = files;
          _detailsLoading = false;
        });
        if (files.isNotEmpty) await _selectChangedFile(files.first);
      }
    } catch (_) {
      if (mounted && _selected?.sha == commit.sha) {
        setState(() => _detailsLoading = false);
      }
    }
  }

  Future<void> _selectChangedFile(GitChangedFile file) async {
    final commit = _selected;
    if (commit == null) return;
    setState(() {
      _selectedFilePath = file.path;
      _fileDiff = const [];
    });
    try {
      final opts = widget.controller.displayDiffOptions;
      final diff = await widget.controller.gitService.diffCommit(
        widget.tab.repoRoot,
        commit.sha,
        path: file.path,
        ignoreWhitespace: opts.ignoreWhitespace,
        contextLines: opts.contextLines,
        wordDiff: opts.wordDiff,
        renameDetection: opts.renameDetection,
      );
      if (mounted &&
          _selected?.sha == commit.sha &&
          _selectedFilePath == file.path) {
        setState(() => _fileDiff = diff.files);
      }
    } catch (_) {}
  }

  Future<void> _pickDate({required bool isSince}) async {
    final picked = await showDatePicker(
      context: context,
      firstDate: DateTime(1990),
      lastDate: DateTime.now().add(const Duration(days: 1)),
      initialDate: DateTime.now(),
    );
    if (picked == null) return;
    final iso = DateFormat('yyyy-MM-dd').format(picked);
    setState(() {
      if (isSince) {
        _since = iso;
      } else {
        _until = iso;
      }
    });
    await _load(reset: true);
  }

  Future<String?> _promptText(String title, String label) async {
    final ctrl = TextEditingController();
    final res = await showDialog<String>(
      context: context,
      builder: (ctx) => AppDialog(
        title: title,
        icon: Icons.commit_outlined,
        width: 400,
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(ctrl.text.trim()),
            child: const Text('OK'),
          ),
        ],
        child: TextField(
          controller: ctrl,
          autofocus: true,
          style: AppTheme.monoStyle(fontSize: 12.5),
          decoration: InputDecoration(labelText: label),
          onSubmitted: (v) => Navigator.of(ctx).pop(v.trim()),
        ),
      ),
    );
    ctrl.dispose();
    return (res == null || res.isEmpty) ? null : res;
  }

  void _showCommitMenu(Offset pos, GitCommit commit) {
    final host = ContextMenuHost.maybeOf(context);
    if (host == null) return;
    host.show(pos, [
      ContextMenuItem(
        icon: Icons.check,
        label: 'Checkout (detached HEAD)…',
        onPressed: () => _handleCommitAction('checkout', commit),
      ),
      ContextMenuItem(
        icon: Icons.add_road_outlined,
        label: 'Create branch here…',
        onPressed: () => _handleCommitAction('branch', commit),
      ),
      ContextMenuItem(
        icon: Icons.local_offer_outlined,
        label: 'Create tag here…',
        onPressed: () => _handleCommitAction('tag', commit),
      ),
      const MenuSeparator(),
      ContextMenuItem(
        icon: Icons.content_copy,
        label: 'Cherry-pick',
        onPressed: () => _handleCommitAction('cherry_pick', commit),
      ),
      ContextMenuItem(
        icon: Icons.undo,
        label: 'Revert commit',
        onPressed: () => _handleCommitAction('revert', commit),
      ),
      ContextMenuItem(
        icon: Icons.restart_alt,
        label: 'Reset current branch to here…',
        onPressed: () => _handleCommitAction('reset', commit),
      ),
      ContextMenuItem(
        icon: Icons.rebase_edit,
        label: 'Interactive rebase from here…',
        onPressed: commit.parents.isEmpty
            ? null
            : () async {
                final done = await InteractiveRebaseDialog.show(
                  context,
                  controller: widget.controller,
                  tab: widget.tab,
                  baseSha: '${commit.sha}^',
                );
                if (done && mounted) {
                  await _load(reset: true);
                }
              },
      ),
      const MenuSeparator(),
      ContextMenuItem(
        icon: Icons.compare_arrows,
        label: 'Compare with working tree',
        onPressed: () => _handleCommitAction('compare_wt', commit),
      ),
      ContextMenuItem(
        icon: Icons.difference_outlined,
        label: _compareAnchor == null
            ? 'Select for compare…'
            : 'Compare with ${_compareAnchor!.shortSha}',
        onPressed: () => _handleCommitAction('compare_with', commit),
      ),
      const MenuSeparator(),
      ContextMenuItem(
        icon: Icons.copy,
        label: 'Copy SHA',
        onPressed: () => _handleCommitAction('copy_sha', commit),
      ),
      ContextMenuItem(
        icon: Icons.subject,
        label: 'Copy Subject',
        onPressed: () => _handleCommitAction('copy_subject', commit),
      ),
      ContextMenuItem(
        icon: Icons.save_alt,
        label: 'Create patch…',
        onPressed: () => _handleCommitAction('patch', commit),
      ),
      if (widget.tab.hostingProvider != null &&
          widget.tab.remoteUrl != null) ...[
        const MenuSeparator(),
        ContextMenuItem(
          icon: Icons.open_in_browser,
          label: 'Open on ${widget.tab.hostingProvider!.displayName}',
          onPressed: () {
            final url = widget.tab.hostingProvider!.webUrl(
              widget.tab.remoteUrl!.toRepoRef(),
              commit: commit.sha,
            );
            widget.controller.openUrlInBrowser(url);
          },
        ),
      ],
    ]);
  }

  Future<void> _handleCommitAction(String action, GitCommit commit) async {
    final tab = widget.tab;
    final svc = widget.controller.gitService;
    switch (action) {
      case 'checkout':
        final ok = await showAppConfirmDialog(
          context,
          title: 'Detach HEAD?',
          message: 'Checkout ${commit.shortSha} in detached HEAD state?',
          confirmLabel: 'Checkout',
        );
        if (ok) {
          await widget.controller.runCommand(
            tab,
            () => svc.checkout(tab.repoRoot, commit.sha, detach: true),
          );
        }
      case 'branch':
        final name = await _promptText('Create branch', 'Branch name');
        if (name != null) {
          await widget.controller.runCommand(
            tab,
            () => svc.createBranch(
              tab.repoRoot,
              name,
              startPoint: commit.sha,
              checkout: true,
            ),
          );
          await _load(reset: true);
        }
      case 'tag':
        final name = await _promptText('Create tag', 'Tag name');
        if (name != null) {
          await widget.controller.runCommand(
            tab,
            () => svc.createTag(tab.repoRoot, name, sha: commit.sha),
          );
          await _load(reset: true);
        }
      case 'cherry_pick':
        await widget.controller.runCommand(
          tab,
          () => svc.cherryPick(tab.repoRoot, [commit.sha]),
        );
        await _load(reset: true);
      case 'revert':
        await widget.controller.runCommand(
          tab,
          () => svc.revert(tab.repoRoot, [commit.sha]),
        );
        await _load(reset: true);
      case 'reset':
        await _promptReset(commit);
      case 'compare_wt':
        final diff = await svc.diffRange(tab.repoRoot, commit.sha, '');
        if (!mounted) return;
        await _showDiffDialog(
          'Compare ${commit.shortSha} ↔ Working Tree',
          diff.files,
        );
      case 'compare_with':
        if (_compareAnchor == null) {
          setState(() => _compareAnchor = commit);
          DesktopUtils.showToast(
            context,
            'Selected ${commit.shortSha}. Right-click another commit to compare.',
          );
        } else {
          final a = _compareAnchor!;
          setState(() => _compareAnchor = null);
          final diff = await svc.diffRange(tab.repoRoot, a.sha, commit.sha);
          if (!mounted) return;
          await _showDiffDialog(
            'Compare ${a.shortSha}..${commit.shortSha}',
            diff.files,
          );
        }
      case 'copy_sha':
        await Clipboard.setData(ClipboardData(text: commit.sha));
      case 'copy_subject':
        await Clipboard.setData(ClipboardData(text: commit.subject));
      case 'patch':
        final outDir = await getDirectoryPath(
          confirmButtonText: 'Save Patch Here',
        );
        if (outDir != null) {
          await svc.formatPatch(tab.repoRoot, commit.sha, outDir, maxCount: 1);
          if (mounted) {
            DesktopUtils.showToast(context, 'Patch written to $outDir');
          }
        }
    }
  }

  Future<void> _promptReset(GitCommit commit) async {
    ResetMode mode = ResetMode.mixed;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) => AppDialog(
          title: 'Reset to ${commit.shortSha}',
          icon: Icons.restart_alt,
          width: 440,
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Cancel'),
            ),
            if (mode == ResetMode.hard)
              AppDestructiveButton(
                label: 'Hard Reset',
                onPressed: () => Navigator.of(ctx).pop(true),
              )
            else
              FilledButton(
                onPressed: () => Navigator.of(ctx).pop(true),
                child: Text('Reset (${mode.name})'),
              ),
          ],
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(commit.subject, style: const TextStyle(fontSize: 12.5)),
              const SizedBox(height: 10),
              RadioGroup<ResetMode>(
                groupValue: mode,
                onChanged: (v) {
                  if (v != null) setDlgState(() => mode = v);
                },
                child: Column(
                  children: [
                    for (final m in const [
                      ResetMode.soft,
                      ResetMode.mixed,
                      ResetMode.hard,
                    ])
                      RadioListTile<ResetMode>(
                        dense: true,
                        value: m,
                        title: Text(m.name.toUpperCase()),
                        subtitle: Text(switch (m) {
                          ResetMode.soft => 'Keep staged and unstaged changes',
                          ResetMode.mixed =>
                            'Keep working tree changes (unstaged)',
                          ResetMode.hard => 'Discard all uncommitted changes!',
                          ResetMode.keep => 'Keep local changes safely',
                        }),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (confirmed == true) {
      await widget.controller.runCommand(
        widget.tab,
        () => widget.controller.gitService.reset(
          widget.tab.repoRoot,
          commit.sha,
          mode: mode,
        ),
      );
      await _load(reset: true);
    }
  }

  Future<void> _showDiffDialog(String title, List<DiffFile> files) {
    return showDialog<void>(
      context: context,
      builder: (ctx) => AppDialog(
        title: title,
        icon: Icons.compare_arrows,
        width: 860,
        height: 560,
        scrollable: false,
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Close'),
          ),
        ],
        child: SvnDiffViewer(
          diffFiles: files,
          viewMode: widget.controller.diffViewMode,
          onToggleViewMode: widget.controller.setDiffViewMode,
          emptyMessage: 'No differences.',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = graphLanePalette(theme);
    final maxLanes = _rows.fold<int>(
      1,
      (m, r) => r.laneCount > m ? r.laneCount : m,
    );
    // At least wide enough for the column's "Graph" heading.
    final graphWidth = math.max(44.0, maxLanes.clamp(1, 16) * 14.0 + 12.0);
    final minTableWidth = graphWidth + 280 + 140 + 120 + 68 + 16;

    return LayoutBuilder(
      builder: (context, box) {
        // Filters, footer, splitter and a few rows always fit; the details pane
        // takes at most what is left, and drops out when that is unusable.
        final room =
            box.maxHeight - 40 - (_showMoreFilters ? 36 : 0) - 30 - 4 - 80;
        final detailsHeight = math.min(_detailsHeight, room);
        return Column(
          children: [
            _buildFilterBar(theme),
            if (_showMoreFilters) _buildAdvancedFilters(theme),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.all(8),
                child: AppInlineMessage(_error!),
              ),
            Expanded(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final width = constraints.maxWidth < minTableWidth
                      ? minTableWidth
                      : constraints.maxWidth;
                  return Scrollbar(
                    controller: _hScrollCtrl,
                    notificationPredicate: (n) =>
                        n.depth == 0 && n.metrics.axis == Axis.horizontal,
                    child: SingleChildScrollView(
                      controller: _hScrollCtrl,
                      scrollDirection: Axis.horizontal,
                      child: SizedBox(
                        width: width,
                        child: Column(
                          children: [
                            _buildHeader(theme, graphWidth),
                            Expanded(
                              child: _rows.isEmpty && _loading
                                  ? const Center(child: DelayedSpinner())
                                  : PinnedVerticalScrollbar(
                                      vertical: _scrollCtrl,
                                      horizontal: _hScrollCtrl,
                                      contentWidth: width,
                                      viewportWidth: constraints.maxWidth,
                                      child: ListView.builder(
                                        controller: _scrollCtrl,
                                        itemCount: _rows.length,
                                        itemExtent: _rowHeight,
                                        itemBuilder: (context, i) => _buildRow(
                                          theme,
                                          palette,
                                          _rows[i],
                                          graphWidth,
                                        ),
                                      ),
                                    ),
                            ),
                            if (_loadingMore)
                              const LinearProgressIndicator(minHeight: 2),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
            _buildFooter(theme),
            MouseRegion(
              cursor: SystemMouseCursors.resizeUpDown,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onVerticalDragUpdate: (d) => setState(() {
                  // From the height on screen, so the splitter follows the cursor.
                  _detailsHeight = (math.min(_detailsHeight, room) - d.delta.dy)
                      .clamp(120, 520);
                }),
                child: Container(
                  height: 4,
                  color: theme.dividerColor.withValues(alpha: 0.7),
                ),
              ),
            ),
            if (detailsHeight >= 80)
              SizedBox(height: detailsHeight, child: _buildDetailsPane(theme)),
          ],
        );
      },
    );
  }

  static OutlineInputBorder _inputBorder(ThemeData theme, {Color? color}) =>
      OutlineInputBorder(
        borderRadius: BorderRadius.circular(9),
        borderSide: BorderSide(color: color ?? theme.dividerColor),
      );

  Widget _buildFooter(ThemeData theme) {
    final branches = widget.tab.refs
        .where((r) => r.kind == GitRefKind.localBranch)
        .length;
    final tags = widget.tab.refs.where((r) => r.kind == GitRefKind.tag).length;
    return Container(
      height: 30,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: theme.dividerColor)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              '${_commits.length}${_hasMore ? '+' : ''} '
              '${_commits.length == 1 && !_hasMore ? 'commit' : 'commits'} loaded'
              ' · $branches ${branches == 1 ? 'branch' : 'branches'}'
              ' · $tags ${tags == 1 ? 'tag' : 'tags'}',
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11.5,
                color: theme.textTheme.bodySmall?.color?.withValues(
                  alpha: 0.75,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFilterBar(ThemeData theme) {
    final localBranches = widget.tab.refs
        .where((r) => r.kind == GitRefKind.localBranch)
        .map((r) => r.shortName)
        .toList();

    return Container(
      height: 40,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        border: Border(bottom: BorderSide(color: theme.dividerColor)),
      ),
      child: Row(
        children: [
          // The filters scroll when the docks leave little room; refresh and
          // close stay reachable.
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  SizedBox(
                    height: 30,
                    child: AppDropdown<String>(
                      value: _branchScope,
                      dense: true,
                      items: [
                        const AppDropdownItem('all', 'All branches'),
                        const AppDropdownItem('current', 'Current branch'),
                        for (final b in localBranches) AppDropdownItem(b, b),
                      ],
                      onChanged: (v) {
                        setState(() => _branchScope = v);
                        _load(reset: true);
                      },
                    ),
                  ),
                  const SizedBox(width: 8),
                  SizedBox(
                    width: 260,
                    height: 30,
                    child: TextField(
                      controller: _searchCtrl,
                      style: const TextStyle(fontSize: 12.5),
                      decoration: InputDecoration(
                        fillColor: Theme.of(context).scaffoldBackgroundColor,
                        hintText: 'Search message, author, SHA…',
                        prefixIcon: const Icon(Icons.search, size: 15),
                        prefixIconConstraints: const BoxConstraints(
                          minWidth: 30,
                          minHeight: 30,
                        ),
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 6,
                        ),
                        isDense: true,
                        border: _inputBorder(theme),
                        enabledBorder: _inputBorder(theme),
                        focusedBorder: _inputBorder(
                          theme,
                          color: theme.colorScheme.primary,
                        ),
                      ),
                      onSubmitted: (_) => _load(reset: true),
                    ),
                  ),
                  const SizedBox(width: 6),
                  SizedBox(
                    width: 150,
                    height: 30,
                    child: TextField(
                      controller: _pathCtrl,
                      style: const TextStyle(fontSize: 12.5),
                      decoration: InputDecoration(
                        fillColor: Theme.of(context).scaffoldBackgroundColor,
                        hintText: 'Path filter…',
                        prefixIcon: const Icon(Icons.filter_list, size: 15),
                        prefixIconConstraints: const BoxConstraints(
                          minWidth: 30,
                          minHeight: 30,
                        ),
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 6,
                        ),
                        isDense: true,
                        border: _inputBorder(theme),
                        enabledBorder: _inputBorder(theme),
                        focusedBorder: _inputBorder(
                          theme,
                          color: theme.colorScheme.primary,
                        ),
                      ),
                      onSubmitted: (_) => _load(reset: true),
                    ),
                  ),
                  const SizedBox(width: 6),
                  _ToggleChip(
                    label: 'First parent',
                    icon: Icons.linear_scale,
                    tooltip:
                        'Follow only the first parent commit (--first-parent)',
                    selected: _firstParent,
                    onChanged: (v) {
                      setState(() => _firstParent = v);
                      _load(reset: true);
                    },
                  ),
                  const SizedBox(width: 4),
                  _ToggleChip(
                    label: 'No merges',
                    icon: Icons.merge_type,
                    tooltip: 'Hide merge commits (--no-merges)',
                    selected: _noMerges,
                    onChanged: (v) {
                      setState(() => _noMerges = v);
                      _load(reset: true);
                    },
                  ),
                  const SizedBox(width: 4),
                  SizedBox(
                    height: 30,
                    child: TextButton.icon(
                      icon: Icon(
                        _showMoreFilters ? Icons.expand_less : Icons.tune,
                        size: 14,
                      ),
                      label: const Text('More', style: TextStyle(fontSize: 12)),
                      onPressed: () =>
                          setState(() => _showMoreFilters = !_showMoreFilters),
                    ),
                  ),
                ],
              ),
            ),
          ),
          IconButton(
            tooltip: 'Refresh log',
            icon: const Icon(Icons.refresh, size: 16),
            onPressed: () => _load(reset: true),
          ),
          if (widget.onClose != null)
            IconButton(
              tooltip: 'Back to files',
              icon: const Icon(Icons.close, size: 16),
              onPressed: widget.onClose,
            ),
        ],
      ),
    );
  }

  Widget _buildAdvancedFilters(ThemeData theme) {
    return Container(
      height: 36,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest.withValues(
          alpha: 0.25,
        ),
        border: Border(bottom: BorderSide(color: theme.dividerColor)),
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            SizedBox(
              width: 150,
              height: 24,
              child: TextField(
                controller: _authorCtrl,
                style: const TextStyle(fontSize: 11.5),
                decoration: InputDecoration(
                  fillColor: Theme.of(context).scaffoldBackgroundColor,
                  hintText: 'Author…',
                  contentPadding: EdgeInsets.symmetric(horizontal: 6),
                ),
                onSubmitted: (_) => _load(reset: true),
              ),
            ),
            const SizedBox(width: 6),
            SizedBox(
              width: 150,
              height: 24,
              child: TextField(
                controller: _pickaxeCtrl,
                style: const TextStyle(fontSize: 11.5),
                decoration: InputDecoration(
                  fillColor: Theme.of(context).scaffoldBackgroundColor,
                  hintText: 'Pickaxe (-S text)…',
                  contentPadding: EdgeInsets.symmetric(horizontal: 6),
                ),
                onSubmitted: (_) => _load(reset: true),
              ),
            ),
            const SizedBox(width: 8),
            OutlinedButton.icon(
              icon: const Icon(Icons.date_range, size: 13),
              label: Text(
                _since == null ? 'Since…' : 'From $_since',
                style: const TextStyle(fontSize: 11),
              ),
              onPressed: () => _pickDate(isSince: true),
            ),
            const SizedBox(width: 6),
            OutlinedButton.icon(
              icon: const Icon(Icons.date_range, size: 13),
              label: Text(
                _until == null ? 'Until…' : 'To $_until',
                style: const TextStyle(fontSize: 11),
              ),
              onPressed: () => _pickDate(isSince: false),
            ),
            if (_since != null || _until != null)
              IconButton(
                tooltip: 'Clear dates',
                icon: const Icon(Icons.close, size: 14),
                onPressed: () {
                  setState(() {
                    _since = null;
                    _until = null;
                  });
                  _load(reset: true);
                },
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildHeader(ThemeData theme, double graphWidth) {
    return Container(
      height: 26,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.4),
        border: Border(bottom: BorderSide(color: theme.dividerColor)),
      ),
      child: Row(
        children: [
          SizedBox(
            width: graphWidth,
            child: const Text(
              'Graph',
              softWrap: false,
              style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600),
            ),
          ),
          const Expanded(
            child: Text(
              'Subject',
              style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600),
            ),
          ),
          const SizedBox(
            width: 140,
            child: Text(
              'Author',
              style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600),
            ),
          ),
          const SizedBox(
            width: 120,
            child: Text(
              'Date',
              style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600),
            ),
          ),
          const SizedBox(
            width: 68,
            child: Text(
              'SHA',
              style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }

  String _formatDate(DateTime? dt) {
    if (dt == null) return '';
    if (!widget.controller.relativeDates) return _dateFmt.format(dt);
    final diff = DateTime.now().difference(dt);
    if (diff.inSeconds < 60) return 'just now';
    if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
    if (diff.inHours < 24) return '${diff.inHours}h ago';
    if (diff.inDays < 7) {
      return '${diff.inDays} day${diff.inDays == 1 ? '' : 's'} ago';
    }
    if (diff.inDays < 30) {
      final w = diff.inDays ~/ 7;
      return '$w week${w == 1 ? '' : 's'} ago';
    }
    if (diff.inDays < 365) {
      final m = diff.inDays ~/ 30;
      return '$m month${m == 1 ? '' : 's'} ago';
    }
    final y = diff.inDays ~/ 365;
    return '$y year${y == 1 ? '' : 's'} ago';
  }

  Widget _buildRow(
    ThemeData theme,
    List<Color> palette,
    GraphRow row,
    double graphWidth,
  ) {
    final c = row.commit;
    final selected = _selected?.sha == c.sha;
    final primary = theme.colorScheme.primary;
    final dateStr = _formatDate(c.commitTime);
    final showRemotes = widget.controller.showRemoteBranchesInGraph;
    final visibleRefs = showRemotes
        ? c.refs
        : c.refs
              .where(
                (l) =>
                    l.startsWith('tag: ') ||
                    l.startsWith('HEAD') ||
                    !l.contains('/'),
              )
              .toList();

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => _selectCommit(c),
      onSecondaryTapDown: (d) => _showCommitMenu(d.globalPosition, c),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8),
        color: selected ? primary.withValues(alpha: 0.16) : Colors.transparent,
        child: Row(
          children: [
            SizedBox(
              width: graphWidth,
              height: _rowHeight,
              child: CustomPaint(
                painter: _CommitGraphPainter(row: row, palette: palette),
              ),
            ),
            Expanded(
              child: Row(
                children: [
                  for (final refLabel in visibleRefs.take(4))
                    _buildRefChip(theme, refLabel),
                  Expanded(
                    child: Text(
                      c.subject,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: selected
                            ? FontWeight.w600
                            : FontWeight.normal,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            SizedBox(
              width: 140,
              child: Text(
                c.authorName,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12,
                  color: theme.colorScheme.onSurface.withValues(alpha: 0.62),
                ),
              ),
            ),
            SizedBox(
              width: 120,
              child: Text(
                dateStr,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12,
                  color: theme.colorScheme.onSurface.withValues(alpha: 0.62),
                ),
              ),
            ),
            SizedBox(
              width: 68,
              child: Text(
                c.shortSha,
                style: AppTheme.monoStyle(fontSize: 11.5, color: primary),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildRefChip(ThemeData theme, String label) {
    final isTag = label.startsWith('tag: ');
    final isHead = label.startsWith('HEAD -> ') || label == 'HEAD';
    final isRemote = label.contains('/') && !isTag;
    final clean = label.replaceFirst('tag: ', '').replaceFirst('HEAD -> ', '');

    final Color color;
    final IconData icon;
    if (isTag) {
      color = const Color(0xFFD29922);
      icon = Icons.sell_outlined;
    } else if (isRemote) {
      color = const Color(0xFF9E9E9E);
      icon = Icons.cloud_outlined;
    } else {
      color = theme.colorScheme.primary;
      icon = Icons.call_split;
    }

    return Container(
      margin: const EdgeInsets.only(right: 6),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
      decoration: BoxDecoration(
        color: color.withValues(alpha: isHead ? 0.28 : 0.14),
        borderRadius: BorderRadius.circular(9),
        border: Border.all(color: color.withValues(alpha: isHead ? 0.9 : 0.45)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 11, color: color),
          const SizedBox(width: 3),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 160),
            child: Text(
              clean,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11,
                fontWeight: isHead ? FontWeight.w700 : FontWeight.w600,
                color: color,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDetailsPane(ThemeData theme) {
    final c = _selected;
    if (c == null) {
      return const Center(
        child: Text(
          'Select a commit to inspect details.',
          style: TextStyle(fontSize: 12),
        ),
      );
    }

    final muted = theme.textTheme.bodySmall?.color?.withValues(alpha: 0.75);
    final labelStyle = TextStyle(
      fontSize: 11,
      fontWeight: FontWeight.w600,
      color: muted,
      letterSpacing: 0.3,
    );
    final fullMessage = c.body.trim().isEmpty
        ? c.subject
        : '${c.subject}\n\n${c.body.trim()}';

    return LayoutBuilder(
      builder: (context, box) {
        final infoWidth = (box.maxWidth * 0.42).clamp(220.0, 380.0);
        return MinWidthScroll(
          minWidth: infoWidth + 1 + 300,
          child: Row(
            children: [
              SizedBox(
                width: infoWidth,
                child: ListView(
                  padding: const EdgeInsets.all(14),
                  children: [
                    Row(
                      children: [
                        SelectableText(
                          c.shortSha,
                          style: AppTheme.monoStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        IconButton(
                          tooltip: 'Copy full SHA',
                          icon: const Icon(Icons.copy, size: 14),
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints.tightFor(
                            width: 24,
                            height: 24,
                          ),
                          onPressed: () =>
                              Clipboard.setData(ClipboardData(text: c.sha)),
                        ),
                        const SizedBox(width: 4),
                        Expanded(
                          child: Wrap(
                            spacing: 4,
                            runSpacing: 4,
                            children: [
                              for (final refLabel in c.refs.take(4))
                                _buildRefChip(theme, refLabel),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    SelectableText(
                      '${c.authorName} <${c.authorEmail}>'
                      '${c.authorTime != null ? '  ·  ${_dateFmt.format(c.authorTime!)}' : ''}',
                      style: TextStyle(fontSize: 12, color: muted),
                    ),
                    if (c.parents.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Wrap(
                        spacing: 6,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            'Parents:',
                            style: TextStyle(fontSize: 11.5, color: muted),
                          ),
                          for (final pSha in c.parents)
                            InkWell(
                              onTap: () => _jumpToSha(pSha),
                              child: Text(
                                pSha.length >= 7 ? pSha.substring(0, 7) : pSha,
                                style: AppTheme.monoStyle(
                                  fontSize: 11.5,
                                  color: theme.colorScheme.primary,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ],
                    const SizedBox(height: 12),
                    Text('MESSAGE', style: labelStyle),
                    const SizedBox(height: 6),
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: theme.scaffoldBackgroundColor.withValues(
                          alpha: 0.6,
                        ),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: theme.dividerColor),
                      ),
                      child: SelectableText(
                        fullMessage.trim().isEmpty
                            ? '(no commit message)'
                            : fullMessage.trim(),
                        style: const TextStyle(fontSize: 12.5, height: 1.4),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      'CHANGED PATHS (${_changedFiles.length})',
                      style: labelStyle,
                    ),
                    const SizedBox(height: 6),
                    if (_detailsLoading)
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 12),
                        child: Center(child: DelayedSpinner()),
                      )
                    else
                      for (final f in _changedFiles)
                        InkWell(
                          borderRadius: BorderRadius.circular(6),
                          onTap: () => _selectChangedFile(f),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: _selectedFilePath == f.path
                                  ? theme.colorScheme.primary.withValues(
                                      alpha: 0.14,
                                    )
                                  : Colors.transparent,
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Row(
                              children: [
                                _ActionBadge(f.status),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    f.path,
                                    overflow: TextOverflow.ellipsis,
                                    style: AppTheme.monoStyle(fontSize: 11.5),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                  ],
                ),
              ),
              const VerticalDivider(width: 1),
              Expanded(
                child: SvnDiffViewer(
                  diffFiles: _fileDiff,
                  viewMode: widget.controller.diffViewMode,
                  onToggleViewMode: widget.controller.setDiffViewMode,
                  emptyMessage: 'Select a changed file to view its diff.',
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _ToggleChip extends StatelessWidget {
  const _ToggleChip({
    required this.label,
    required this.icon,
    required this.tooltip,
    required this.selected,
    required this.onChanged,
  });

  final String label;
  final IconData icon;
  final String tooltip;
  final bool selected;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: FilterChip(
        label: Text(label, style: const TextStyle(fontSize: 12)),
        avatar: Icon(icon, size: 14),
        selected: selected,
        showCheckmark: false,
        visualDensity: VisualDensity.compact,
        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
        onSelected: onChanged,
      ),
    );
  }
}

class _ActionBadge extends StatelessWidget {
  const _ActionBadge(this.action);

  final String action;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final letter = action.isNotEmpty ? action[0].toUpperCase() : 'M';
    final color = switch (letter) {
      'A' => dark ? const Color(0xFF3FB950) : const Color(0xFF1A7F37),
      'D' => dark ? const Color(0xFFF85149) : const Color(0xFFCF222E),
      'R' => dark ? const Color(0xFFF0883E) : const Color(0xFFBC4C00),
      _ => dark ? const Color(0xFF58A6FF) : const Color(0xFF0969DA),
    };
    return Tooltip(
      message: switch (letter) {
        'A' => 'Added',
        'D' => 'Deleted',
        'R' => 'Renamed',
        'C' => 'Copied',
        _ => 'Modified',
      },
      child: Container(
        width: 18,
        height: 18,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.16),
          borderRadius: BorderRadius.circular(5),
          border: Border.all(color: color.withValues(alpha: 0.5)),
        ),
        child: Text(
          letter,
          style: AppTheme.monoStyle(
            fontSize: 10.5,
            fontWeight: FontWeight.w700,
            color: color,
          ),
        ),
      ),
    );
  }
}

class _CommitGraphPainter extends CustomPainter {
  _CommitGraphPainter({required this.row, required this.palette});

  final GraphRow row;
  final List<Color> palette;

  double _laneX(int col) => 8.0 + col * 14.0;

  @override
  void paint(Canvas canvas, Size size) {
    final midY = size.height / 2;

    for (final edge in row.edges) {
      final paint = Paint()
        ..color = palette[edge.colorIndex % palette.length]
        ..strokeWidth = 1.6
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round;

      final x1 = _laneX(edge.fromCol);
      final x2 = _laneX(edge.toCol);

      switch (edge.kind) {
        case GraphEdgeKind.pass:
          canvas.drawLine(Offset(x1, 0), Offset(x1, size.height), paint);
        case GraphEdgeKind.mergeIn:
          if (edge.fromCol == edge.toCol) {
            canvas.drawLine(Offset(x1, 0), Offset(x2, midY), paint);
          } else {
            final path = Path()
              ..moveTo(x1, 0)
              ..cubicTo(x1, midY * 0.6, x2, midY * 0.4, x2, midY);
            canvas.drawPath(path, paint);
          }
        case GraphEdgeKind.parent:
          canvas.drawLine(Offset(x1, midY), Offset(x1, size.height), paint);
        case GraphEdgeKind.branchOut:
          if (edge.fromCol == edge.toCol) {
            canvas.drawLine(Offset(x1, midY), Offset(x2, size.height), paint);
          } else {
            final path = Path()
              ..moveTo(x1, midY)
              ..cubicTo(
                x1,
                midY + (size.height - midY) * 0.5,
                x2,
                midY + (size.height - midY) * 0.3,
                x2,
                size.height,
              );
            canvas.drawPath(path, paint);
          }
      }
    }

    final nodeColor = palette[row.colorIndex % palette.length];
    final center = Offset(_laneX(row.column), midY);
    canvas.drawCircle(center, 3.6, Paint()..color = nodeColor);
  }

  @override
  bool shouldRepaint(covariant _CommitGraphPainter oldDelegate) =>
      oldDelegate.row != row || oldDelegate.palette != palette;
}
