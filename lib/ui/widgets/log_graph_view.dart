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
import 'table_parts.dart';

/// Virtualised Log & Commit Graph view with 500-commit paging, full filters
/// (branch, message, author, path, pickaxe `-S`, date range, first-parent,
/// no-merges), `CustomPainter` lane graph, ref chips, the file table's rows,
/// resizable columns and scrolling,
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

  /// The commit whose context menu is open.
  String? _contextSha;

  /// Null until the user resizes it: as wide as the lanes need.
  double? _graphWidth;
  double _subjectWidth = 280;
  double _authorWidth = 140;
  double _dateWidth = 120;
  double _shaWidth = 68;

  /// False until the user drags a column handle. Until then the columns share
  /// the visible width; afterwards each keeps its own and the table scrolls.
  bool _userSized = false;

  static const double _rowPadding = 16;

  void _fitColumns(double viewportWidth, double graphWidth) {
    if (_userSized || !viewportWidth.isFinite) return;
    final avail =
        viewportWidth -
        _rowPadding -
        graphWidth -
        _shaWidth -
        TableResizeHandle.width * 5;
    // Author and Date give way first, down to a readable width.
    final t = ((avail - 306) / 154).clamp(0.0, 1.0);
    _authorWidth = 90 + 50 * t;
    _dateWidth = 96 + 24 * t;
    _subjectWidth = math.max(120, avail - _authorWidth - _dateWidth);
  }

  double _tableWidth(double graphWidth) =>
      _rowPadding +
      graphWidth +
      _subjectWidth +
      _authorWidth +
      _dateWidth +
      _shaWidth +
      TableResizeHandle.width * 5;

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
    host.show(pos, onClose: () {
      if (mounted) setState(() => _contextSha = null);
    }, [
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
    setState(() => _contextSha = commit.sha);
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
    final graphWidth =
        _graphWidth ?? math.max(48.0, maxLanes.clamp(1, 16) * 14.0 + 12.0);

    return LayoutBuilder(
      builder: (context, box) => Column(
        children: [
          _buildFilterBar(theme, box.maxWidth),
          if (_showMoreFilters)
            ConstrainedBox(
              // Leaves room for the table's header and a row, and the footer.
              constraints: BoxConstraints(
                maxHeight: math.max(0, box.maxHeight - 40 - 34 - 50),
              ),
              child: _buildMoreFilters(theme, box.maxWidth),
            ),
          Expanded(child: _buildContent(theme, palette, graphWidth)),
        ],
      ),
    );
  }

  Widget _buildContent(ThemeData theme, List<Color> palette, double graphWidth) {
    return LayoutBuilder(
      builder: (context, box) {
        // Footer, splitter and a few rows always fit; the details pane takes at
        // most what is left, and drops out when that is unusable.
        final room = box.maxHeight - 30 - 4 - 80;
        final detailsHeight = math.min(_detailsHeight, room);
        return Column(
          children: [
            if (_error != null)
              Padding(
                padding: const EdgeInsets.all(8),
                child: AppInlineMessage(_error!),
              ),
            Expanded(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  _fitColumns(constraints.maxWidth, graphWidth);
                  return TableScrollFrame(
                    contentKey: const Key('graph_table_content'),
                    verticalController: _scrollCtrl,
                    minWidth: _tableWidth(graphWidth),
                    header: _buildHeader(theme, graphWidth),
                    bodyBuilder: (vertical) => _rows.isEmpty && _loading
                        ? const Center(child: DelayedSpinner())
                        : ListView.builder(
                            controller: vertical,
                            itemCount: _rows.length,
                            itemExtent: _rowHeight,
                            itemBuilder: (context, i) => _buildRow(
                              theme,
                              palette,
                              _rows[i],
                              graphWidth,
                              isAlternate: i.isOdd,
                            ),
                          ),
                  );
                },
              ),
            ),
            if (_loadingMore) const LinearProgressIndicator(minHeight: 2),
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

  /// Below this width the path filter and the toggles move to the "More" row.
  static const double _compactWidth = 640;

  /// Below this width the toggles are icons without a label.
  static const double _labelWidth = 900;

  Widget _filterField(
    ThemeData theme, {
    required TextEditingController controller,
    required String hint,
    required IconData icon,
  }) => SizedBox(
    height: 30,
    child: TextField(
      controller: controller,
      style: const TextStyle(fontSize: 12.5),
      decoration: InputDecoration(
        fillColor: theme.scaffoldBackgroundColor,
        hintText: hint,
        prefixIcon: Icon(icon, size: 15),
        prefixIconConstraints: const BoxConstraints(
          minWidth: 30,
          minHeight: 30,
        ),
        contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        isDense: true,
        border: _inputBorder(theme),
        enabledBorder: _inputBorder(theme),
        focusedBorder: _inputBorder(theme, color: theme.colorScheme.primary),
      ),
      onSubmitted: (_) => _load(reset: true),
    ),
  );

  Widget _pathField(ThemeData theme) => _filterField(
    theme,
    controller: _pathCtrl,
    hint: 'Path filter…',
    icon: Icons.filter_list,
  );

  List<Widget> _toggles({required bool showLabels}) => [
    _ToggleChip(
      label: 'First parent',
      icon: Icons.linear_scale,
      tooltip: 'Follow only the first parent commit (--first-parent)',
      showLabel: showLabels,
      selected: _firstParent,
      onChanged: (v) {
        setState(() => _firstParent = v);
        _load(reset: true);
      },
    ),
    _ToggleChip(
      label: 'No merges',
      icon: Icons.merge_type,
      tooltip: 'Hide merge commits (--no-merges)',
      showLabel: showLabels,
      selected: _noMerges,
      onChanged: (v) {
        setState(() => _noMerges = v);
        _load(reset: true);
      },
    ),
  ];

  /// Whether a filter that is only in the "More" row is set.
  bool _hasHiddenFilter(bool compact) =>
      _authorCtrl.text.trim().isNotEmpty ||
      _pickaxeCtrl.text.trim().isNotEmpty ||
      _since != null ||
      _until != null ||
      (compact &&
          (_pathCtrl.text.trim().isNotEmpty || _firstParent || _noMerges));

  Widget _buildFilterBar(ThemeData theme, double width) {
    final localBranches = widget.tab.refs
        .where((r) => r.kind == GitRefKind.localBranch)
        .map((r) => r.shortName)
        .toList();
    final compact = width < _compactWidth;
    final showLabels = width >= _labelWidth;
    final moreIcon = _showMoreFilters ? Icons.expand_less : Icons.tune;
    final moreColor = _hasHiddenFilter(compact)
        ? theme.colorScheme.primary
        : null;
    void toggleMore() => setState(() => _showMoreFilters = !_showMoreFilters);

    const buttonSize = BoxConstraints.tightFor(width: 30, height: 30);
    final search = _filterField(
      theme,
      controller: _searchCtrl,
      hint: 'Search message, author, SHA…',
      icon: Icons.search,
    );

    return Container(
      height: 40,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        border: Border(bottom: BorderSide(color: theme.dividerColor)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Row(
              children: [
                ConstrainedBox(
                  // Branch names can be long.
                  constraints: BoxConstraints(
                    maxWidth: compact ? math.min(130, width * 0.3) : 180,
                  ),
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
                if (compact)
                  Expanded(child: search)
                else ...[
                  Flexible(
                    flex: 26,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 260),
                      child: search,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Flexible(
                    flex: 15,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 150),
                      child: _pathField(theme),
                    ),
                  ),
                  for (final toggle in _toggles(showLabels: showLabels)) ...[
                    const SizedBox(width: 4),
                    toggle,
                  ],
                ],
                const SizedBox(width: 4),
                if (showLabels)
                  SizedBox(
                    height: 30,
                    child: TextButton.icon(
                      key: const Key('graph_more_filters'),
                      style: TextButton.styleFrom(
                        foregroundColor:
                            moreColor ?? theme.colorScheme.onSurface,
                      ),
                      icon: Icon(moreIcon, size: 14),
                      label: const Text('More', style: TextStyle(fontSize: 12)),
                      onPressed: toggleMore,
                    ),
                  )
                else
                  IconButton(
                    key: const Key('graph_more_filters'),
                    tooltip: 'More filters',
                    icon: Icon(moreIcon, size: 16, color: moreColor),
                    padding: EdgeInsets.zero,
                    constraints: buttonSize,
                    onPressed: toggleMore,
                  ),
              ],
            ),
          ),
          IconButton(
            tooltip: 'Refresh log',
            icon: const Icon(Icons.refresh, size: 16),
            padding: EdgeInsets.zero,
            constraints: buttonSize,
            onPressed: () => _load(reset: true),
          ),
          if (widget.onClose != null)
            IconButton(
              tooltip: 'Back to files',
              icon: const Icon(Icons.close, size: 16),
              padding: EdgeInsets.zero,
              constraints: buttonSize,
              onPressed: widget.onClose,
            ),
        ],
      ),
    );
  }

  /// The rest of the filters, on as many lines as they need.
  Widget _buildMoreFilters(ThemeData theme, double width) {
    final compact = width < _compactWidth;
    Widget field(Widget child) => SizedBox(width: 170, child: child);
    Widget dateButton(String label, {required bool isSince}) => SizedBox(
      height: 30,
      child: OutlinedButton.icon(
        icon: const Icon(Icons.date_range, size: 13),
        label: Text(label, style: const TextStyle(fontSize: 11)),
        onPressed: () => _pickDate(isSince: isSince),
      ),
    );
    return Container(
      key: const Key('graph_more_filters_row'),
      width: double.infinity,
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest.withValues(
          alpha: 0.25,
        ),
        border: Border(bottom: BorderSide(color: theme.dividerColor)),
      ),
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
        child: Wrap(
          spacing: 6,
          runSpacing: 5,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            if (compact) ...[
              field(_pathField(theme)),
              ..._toggles(showLabels: true),
            ],
            field(
              _filterField(
                theme,
                controller: _authorCtrl,
                hint: 'Author…',
                icon: Icons.person_outline,
              ),
            ),
            field(
              _filterField(
                theme,
                controller: _pickaxeCtrl,
                hint: 'Pickaxe (-S text)…',
                icon: Icons.code,
              ),
            ),
            dateButton(
              _since == null ? 'Since…' : 'From $_since',
              isSince: true,
            ),
            dateButton(_until == null ? 'Until…' : 'To $_until', isSince: false),
            if (_since != null || _until != null)
              IconButton(
                tooltip: 'Clear dates',
                icon: const Icon(Icons.close, size: 14),
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints.tightFor(
                  width: 30,
                  height: 30,
                ),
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
    Widget cell(String label, double width) => SizedBox(
      key: Key('graph_header_${label.toLowerCase()}'),
      width: width,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600),
        ),
      ),
    );
    Widget handle(String column, ValueChanged<double> resize) =>
        TableResizeHandle(
          key: Key('graph_resize_$column'),
          onDrag: (dx) => setState(() {
            _userSized = true;
            resize(dx);
          }),
        );
    return Container(
      height: 28,
      padding: const EdgeInsets.symmetric(horizontal: _rowPadding / 2),
      decoration: BoxDecoration(
        color: theme.cardColor.withValues(alpha: 0.7),
        border: Border(bottom: BorderSide(color: theme.dividerColor)),
      ),
      child: Row(
        children: [
          cell('Graph', graphWidth),
          handle(
            'graph',
            (dx) => _graphWidth = (graphWidth + dx).clamp(24.0, 480.0),
          ),
          cell('Subject', _subjectWidth),
          handle(
            'subject',
            (dx) => _subjectWidth = (_subjectWidth + dx).clamp(80.0, 1200.0),
          ),
          cell('Author', _authorWidth),
          handle(
            'author',
            (dx) => _authorWidth = (_authorWidth + dx).clamp(64.0, 320.0),
          ),
          cell('Date', _dateWidth),
          handle(
            'date',
            (dx) => _dateWidth = (_dateWidth + dx).clamp(64.0, 240.0),
          ),
          cell('SHA', _shaWidth),
          handle(
            'sha',
            (dx) => _shaWidth = (_shaWidth + dx).clamp(48.0, 240.0),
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
    double graphWidth, {
    required bool isAlternate,
  }) {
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

    final muted = TextStyle(
      fontSize: 12,
      color: theme.colorScheme.onSurface.withValues(alpha: 0.62),
    );
    Widget text(String value, double width, TextStyle style) => SizedBox(
      width: width + TableResizeHandle.width,
      child: Padding(
        padding: const EdgeInsets.only(
          left: 4,
          right: 4 + TableResizeHandle.width,
        ),
        child: Text(
          value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: style,
        ),
      ),
    );

    return TableRowSurface(
      key: ValueKey(c.sha),
      height: _rowHeight,
      isAlternate: isAlternate,
      isSelected: selected,
      isContextTarget: _contextSha == c.sha,
      // A line between the rows would cut through the graph.
      divider: false,
      onTap: () => _selectCommit(c),
      onSecondaryTapDown: (d) => _showCommitMenu(d.globalPosition, c),
      child: Row(
        children: [
          // Lanes that don't fit must not run into the subject.
          ClipRect(
            child: SizedBox(
              width: graphWidth,
              height: _rowHeight,
              child: CustomPaint(
                painter: _CommitGraphPainter(row: row, palette: palette),
              ),
            ),
          ),
          const SizedBox(width: TableResizeHandle.width),
          SizedBox(
            width: _subjectWidth + TableResizeHandle.width,
            child: Row(
              children: [
                if (visibleRefs.isNotEmpty)
                  ConstrainedBox(
                    // Refs that don't fit are cut off, so the subject stays readable.
                    constraints: BoxConstraints(maxWidth: _subjectWidth * 0.6),
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      physics: const NeverScrollableScrollPhysics(),
                      padding: const EdgeInsets.only(left: 4),
                      child: Row(
                        children: [
                          for (final refLabel in visibleRefs.take(4))
                            _buildRefChip(
                              theme,
                              refLabel,
                              // One long name ends in an ellipsis within the 60%.
                              maxLabelWidth: (_subjectWidth * 0.6 - 40).clamp(
                                0,
                                160,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(
                      left: 4,
                      right: 4 + TableResizeHandle.width,
                    ),
                    child: Text(
                      c.subject,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: selected
                            ? FontWeight.w600
                            : FontWeight.normal,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          text(c.authorName, _authorWidth, muted),
          text(dateStr, _dateWidth, muted),
          text(
            c.shortSha,
            _shaWidth,
            AppTheme.monoStyle(fontSize: 11.5, color: primary),
          ),
        ],
      ),
    );
  }

  Widget _buildRefChip(
    ThemeData theme,
    String label, {
    double maxLabelWidth = 160,
  }) {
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
          Flexible(
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: maxLabelWidth),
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
                      ],
                    ),
                    if (c.refs.isNotEmpty)
                      // On their own line: branch names can be long.
                      Wrap(
                        runSpacing: 4,
                        children: [
                          for (final refLabel in c.refs.take(4))
                            _buildRefChip(theme, refLabel),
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
                        // The list gives no height for the spinner to fill.
                        child: SizedBox(
                          height: 36,
                          child: Center(child: DelayedSpinner()),
                        ),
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
    this.showLabel = true,
  });

  final String label;
  final IconData icon;
  final String tooltip;
  final bool selected;
  final ValueChanged<bool> onChanged;
  final bool showLabel;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: FilterChip(
        label: showLabel
            ? Text(label, style: const TextStyle(fontSize: 12))
            : Icon(icon, size: 14, semanticLabel: label),
        labelPadding: showLabel ? null : EdgeInsets.zero,
        avatar: showLabel ? Icon(icon, size: 14) : null,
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
