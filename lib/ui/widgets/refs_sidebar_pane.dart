import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:smart_vcs_kit/smart_vcs_kit.dart';

import '../../models/git_models.dart';
import '../../services/git_service_advanced.dart';
import '../../state/git_controller.dart';
import '../../state/git_controller_refs_ext.dart';
import '../dialogs/branch_dialogs.dart';
import '../dialogs/hosting_dialogs.dart';
import '../dialogs/remotes_dialog.dart';
import '../dialogs/stash_dialog.dart';
import '../dialogs/tags_dialog.dart';
import '../dialogs/worktrees_dialog.dart';

/// Left sidebar Refs view showing Local branches, Remotes, Tags, Stashes,
/// Worktrees, and Submodules with header bar, search filter, context menus,
/// tooltips, and double-click checkout.
class RefsSidebarPane extends StatefulWidget {
  const RefsSidebarPane({
    super.key,
    required this.controller,
    required this.tab,
    this.onCollapse,
    this.onFetch,
  });

  final GitController controller;
  final RepoTabState tab;
  final VoidCallback? onCollapse;

  /// Fetches from [remote], or from every remote without one.
  final void Function({String? remote})? onFetch;

  @override
  State<RefsSidebarPane> createState() => _RefsSidebarPaneState();
}

class _RefsSidebarPaneState extends State<RefsSidebarPane> {
  final TextEditingController _filterCtrl = TextEditingController();
  final Set<String> _collapsedSections = {};
  List<GitStash> _stashes = const [];
  List<GitWorktree> _worktrees = const [];
  List<GitSubmodule> _submodules = const [];
  List<GitRemote> _remotes = const [];
  String? _loadedRepo;
  bool _loadingExtras = false;
  bool _reloadPending = false;
  bool _wasBusy = false;

  @override
  void initState() {
    super.initState();
    _wasBusy = widget.tab.isBusy;
    widget.controller.addListener(_onControllerChanged);
    _loadExtras();
  }

  @override
  void didUpdateWidget(covariant RefsSidebarPane oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_onControllerChanged);
      widget.controller.addListener(_onControllerChanged);
    }
    if (oldWidget.tab.repoRoot != widget.tab.repoRoot) {
      _wasBusy = widget.tab.isBusy;
      _loadedRepo = null;
      _loadExtras();
    }
  }

  void _onControllerChanged() {
    final busy = widget.tab.isBusy;
    final finishedCommand = _wasBusy && !busy;
    _wasBusy = busy;
    if (finishedCommand || _loadedRepo != widget.tab.repoRoot) {
      _loadExtras();
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onControllerChanged);
    _filterCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadExtras() async {
    final tab = widget.tab;
    if (_loadingExtras) {
      _reloadPending = true;
      return;
    }
    _loadingExtras = true;
    _reloadPending = false;
    _loadedRepo = tab.repoRoot;
    try {
      final stashes = await widget.controller.gitService.stashList(tab.repoRoot);
      final worktrees =
          await widget.controller.gitService.worktreeList(tab.repoRoot);
      final submodules =
          await widget.controller.gitService.submoduleStatus(tab.repoRoot);
      final remotes = await widget.controller.gitService.remotes(tab.repoRoot);
      if (mounted && _loadedRepo == tab.repoRoot) {
        setState(() {
          _stashes = stashes;
          _worktrees = worktrees;
          _submodules = submodules;
          _remotes = remotes;
        });
      }
    } catch (_) {
    } finally {
      _loadingExtras = false;
      if (_reloadPending && mounted) {
        _loadExtras();
      }
    }
  }

  void _toggleSection(String key) {
    setState(() {
      if (!_collapsedSections.remove(key)) _collapsedSections.add(key);
    });
  }

  Future<String?> _promptText(
    String title, {
    String label = 'Name',
    String initial = '',
  }) async {
    final ctrl = TextEditingController(text: initial);
    final res = await showDialog<String>(
      context: context,
      builder: (ctx) => AppDialog(
        title: title,
        icon: Icons.alt_route_outlined,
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

  Future<void> _handleBranchAction(String action, GitRef ref) async {
    final tab = widget.tab;
    final svc = widget.controller.gitService;
    switch (action) {
      case 'checkout':
        await widget.controller.runCommand(tab, () async {
          if (ref.kind == GitRefKind.remoteBranch) {
            final local = ref.shortName.contains('/')
                ? ref.shortName.split('/').skip(1).join('/')
                : ref.shortName;
            await svc.checkout(
              tab.repoRoot,
              ref.shortName,
              createBranchFromRemote: local,
            );
          } else {
            await svc.checkout(tab.repoRoot, ref.shortName);
          }
        });
      case 'merge':
        await widget.controller.runCommand(
          tab,
          () => svc.merge(tab.repoRoot, ref.shortName),
        );
      case 'rebase':
        await widget.controller.runCommand(
          tab,
          () => svc.rebase(tab.repoRoot, ref.shortName),
        );
      case 'rename':
        final newName = await _promptText(
          'Rename branch',
          label: 'New branch name',
          initial: ref.shortName,
        );
        if (newName != null && newName != ref.shortName) {
          await widget.controller.runCommand(
            tab,
            () => svc.renameBranch(tab.repoRoot, ref.shortName, newName),
          );
        }
      case 'delete':
        final ok = await showAppConfirmDialog(
          context,
          title: 'Delete branch?',
          message: 'Delete branch "${ref.shortName}"?',
          confirmLabel: 'Delete',
          destructive: true,
        );
        if (ok) {
          await widget.controller.runCommand(
            tab,
            () => svc.deleteBranch(tab.repoRoot, ref.shortName),
          );
        }
      case 'upstream':
        final upstream = await _promptText(
          'Set upstream',
          label: 'Upstream (e.g. origin/main)',
          initial: ref.upstream ?? 'origin/${ref.shortName}',
        );
        if (upstream != null) {
          await widget.controller.runCommand(
            tab,
            () => svc.setUpstream(tab.repoRoot, ref.shortName, upstream),
          );
        }
      case 'push':
        final remote = await widget.controller.resolveRemoteForRef(tab, ref);
        if (remote == null) {
          if (mounted) {
            DesktopUtils.showToast(context, 'No remote configured for push.');
          }
          return;
        }
        await widget.controller.runCommand(
          tab,
          () => widget.controller.pushTab(
            tab,
            remote: remote,
            refspec: ref.shortName,
          ),
        );
      case 'pull':
        final remote = await widget.controller.resolveRemoteForRef(tab, ref);
        if (remote == null) {
          if (mounted) {
            DesktopUtils.showToast(context, 'No remote configured for pull.');
          }
          return;
        }
        if (ref.isHead) {
          await widget.controller.runCommand(
            tab,
            () => widget.controller.pullTab(tab, remote: remote),
          );
        } else {
          final upstream = ref.upstream;
          final remoteBranch = (upstream != null && upstream.contains('/'))
              ? upstream.split('/').skip(1).join('/')
              : ref.shortName;
          await widget.controller.runCommand(
            tab,
            () => widget.controller.fastForwardBranch(
              tab,
              remote: remote,
              remoteBranch: remoteBranch,
              localBranch: ref.shortName,
            ),
          );
        }
      case 'compare':
        final diff = await svc.diffRange(tab.repoRoot, 'HEAD', ref.shortName);
        if (!mounted) return;
        await showDialog<void>(
          context: context,
          builder: (ctx) => AppDialog(
            title: 'Compare HEAD..${ref.shortName}',
            icon: Icons.compare_arrows,
            width: 820,
            height: 540,
            scrollable: false,
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('Close'),
              ),
            ],
            child: SvnDiffViewer(
              diffFiles: diff.files,
              viewMode: widget.controller.diffViewMode,
              onToggleViewMode: widget.controller.setDiffViewMode,
              emptyMessage: 'No differences.',
            ),
          ),
        );
    }
  }

  void _showBranchMenu(Offset pos, GitRef ref) {
    final host = ContextMenuHost.maybeOf(context);
    if (host == null) return;
    final isLocal = ref.kind == GitRefKind.localBranch;
    host.show(pos, [
      if (!ref.isHead)
        ContextMenuItem(
          icon: Icons.check,
          label: 'Checkout',
          onPressed: () => _handleBranchAction('checkout', ref),
        ),
      if (!ref.isHead) ...[
        ContextMenuItem(
          icon: Icons.merge_outlined,
          label: 'Merge into current',
          onPressed: () => _handleBranchAction('merge', ref),
        ),
        ContextMenuItem(
          icon: Icons.rebase_edit,
          label: 'Rebase current onto',
          onPressed: () => _handleBranchAction('rebase', ref),
        ),
      ],
      ContextMenuItem(
        icon: Icons.compare_arrows,
        label: 'Compare with current',
        onPressed: () => _handleBranchAction('compare', ref),
      ),
      _newBranchItem(ref),
      if (widget.tab.hostingProvider != null && widget.tab.remoteUrl != null) ...[
        ContextMenuItem(
          icon: Icons.merge_type,
          label:
              'Create ${widget.tab.hostingProvider!.capabilities.changeRequestShortNoun}',
          onPressed: () => CreatePullRequestDialog.show(
            context,
            controller: widget.controller,
            tab: widget.tab,
          ),
        ),
        ContextMenuItem(
          icon: Icons.open_in_browser,
          label: 'Open on ${widget.tab.hostingProvider!.displayName}',
          onPressed: () {
            final url = widget.tab.hostingProvider!.webUrl(
              widget.tab.remoteUrl!.toRepoRef(),
              branch: ref.shortName,
            );
            widget.controller.openUrlInBrowser(url);
          },
        ),
      ],
      if (isLocal) ...[
        const MenuSeparator(),
        ContextMenuItem(
          icon: Icons.drive_file_rename_outline,
          label: 'Rename…',
          onPressed: () => _handleBranchAction('rename', ref),
        ),
        ContextMenuItem(
          icon: Icons.link,
          label: 'Set upstream…',
          onPressed: () => _handleBranchAction('upstream', ref),
        ),
        ContextMenuItem(
          icon: Icons.upload_outlined,
          label: 'Push',
          onPressed: () => _handleBranchAction('push', ref),
        ),
        ContextMenuItem(
          icon: Icons.download_outlined,
          label: 'Pull',
          onPressed: () => _handleBranchAction('pull', ref),
        ),
        if (!ref.isHead)
          ContextMenuItem(
            icon: Icons.delete_outline,
            label: 'Delete…',
            onPressed: () => _handleBranchAction('delete', ref),
          ),
      ],
      const MenuSeparator(),
      _copyItem('Copy name', ref.shortName),
    ]);
  }

  ContextMenuItem _newBranchItem(GitRef from) => ContextMenuItem(
    icon: Icons.add_road_outlined,
    label: 'New branch from here…',
    onPressed: () => CreateBranchDialog.show(
      context,
      controller: widget.controller,
      tab: widget.tab,
      startPoint: from.shortName,
    ),
  );

  ContextMenuItem _copyItem(String label, String text) => ContextMenuItem(
    icon: Icons.copy,
    label: label,
    onPressed: () => Clipboard.setData(ClipboardData(text: text)),
  );

  /// Menu of a section's header: what applies to the section as a whole.
  void _showSectionMenu(Offset pos, String section) {
    final controller = widget.controller;
    final tab = widget.tab;
    final onFetch = widget.onFetch;
    ContextMenuHost.maybeOf(context)?.show(pos, [
      ...switch (section) {
        'branches' => [
          ContextMenuItem(
            icon: Icons.add,
            label: 'New Branch…',
            onPressed: () => CreateBranchDialog.show(
              context,
              controller: controller,
              tab: tab,
            ),
          ),
          ContextMenuItem(
            icon: Icons.alt_route,
            label: 'Switch Branch…',
            onPressed: () => BranchQuickSwitcherDialog.show(
              context,
              controller: controller,
              tab: tab,
            ),
          ),
        ],
        'remotes' => [
          if (onFetch != null && _remotes.isNotEmpty)
            ContextMenuItem(
              icon: Icons.cloud_sync_outlined,
              label: 'Fetch All Remotes',
              onPressed: onFetch,
            ),
          _manageRemotesItem(),
        ],
        'tags' => [
          ContextMenuItem(
            icon: Icons.local_offer_outlined,
            label: 'Manage Tags…',
            onPressed: () =>
                TagsDialog.show(context, controller: controller, tab: tab),
          ),
        ],
        'stashes' => [
          ContextMenuItem(
            icon: Icons.inventory_2_outlined,
            label: 'Stash Changes…',
            onPressed: () async {
              await StashDialog.show(context, controller: controller, tab: tab);
              if (mounted) await _loadExtras();
            },
          ),
        ],
        'worktrees' => [
          ContextMenuItem(
            icon: Icons.work_outline,
            label: 'Manage Worktrees…',
            onPressed: () async {
              await WorktreesDialog.show(
                context,
                controller: controller,
                tab: tab,
              );
              if (mounted) await _loadExtras();
            },
          ),
        ],
        _ => _submoduleItems(),
      },
    ]);
  }

  ContextMenuItem _manageRemotesItem() => ContextMenuItem(
    icon: Icons.dns_outlined,
    label: 'Manage Remotes…',
    onPressed: () async {
      await RemotesDialog.show(
        context,
        controller: widget.controller,
        tab: widget.tab,
      );
      if (mounted) await _loadExtras();
    },
  );

  GitRemote? _remote(String name) =>
      _remotes.where((r) => r.name == name).firstOrNull;

  /// Menu of the remote called [name], above its branches.
  void _showRemoteMenu(Offset pos, String name) {
    final remote = _remote(name);
    final onFetch = widget.onFetch;
    ContextMenuHost.maybeOf(context)?.show(pos, [
      if (remote != null) ...[
        if (onFetch != null)
          ContextMenuItem(
            icon: Icons.sync_outlined,
            label: 'Fetch $name',
            onPressed: () => onFetch(remote: name),
          ),
        if (remote.fetchUrl.isNotEmpty) _copyItem('Copy URL', remote.fetchUrl),
      ],
      _manageRemotesItem(),
    ]);
  }

  static final DateFormat _dateFmt = DateFormat('yyyy-MM-dd HH:mm');

  static String _shortSha(String sha) =>
      sha.length > 7 ? sha.substring(0, 7) : sha;

  String _refTooltip(GitRef ref) {
    final subject = ref.subject.trim();
    final date = ref.date;
    final upstream = ref.upstream?.replaceFirst('refs/remotes/', '');
    return [
      ref.isHead ? '${ref.shortName} (current branch)' : ref.shortName,
      if (ref.kind == GitRefKind.localBranch)
        if (upstream == null)
          'No upstream'
        else if (ref.isUpstreamGone)
          'Upstream $upstream no longer exists'
        else
          'Upstream $upstream: ${switch ((ref.ahead, ref.behind)) {
            (0, 0) => 'up to date',
            (final ahead, 0) => '$ahead ahead',
            (0, final behind) => '$behind behind',
            (final ahead, final behind) => '$ahead ahead, $behind behind',
          }}',
      [
        // An annotated tag has its own SHA; show the commit's.
        _shortSha(ref.peeledSha ?? ref.sha),
        if (subject.isNotEmpty) subject,
      ].join('  '),
      if (date != null) _dateFmt.format(date),
    ].join('\n');
  }

  String _stashTooltip(GitStash stash) => [
    stash.message,
    'stash@{${stash.index}}  ${_shortSha(stash.sha)}',
    if (stash.date != null) _dateFmt.format(stash.date!),
  ].join('\n');

  String _worktreeTooltip(GitWorktree wt) {
    final head = wt.head;
    final reason = wt.lockReason ?? '';
    return [
      wt.path,
      if (wt.branch != null)
        'Branch ${wt.branch!.replaceFirst('refs/heads/', '')}'
      else if (wt.isDetached)
        'Detached HEAD',
      if (head != null && head.isNotEmpty) _shortSha(head),
      if (wt.isLocked) reason.isEmpty ? 'Locked' : 'Locked: $reason',
      if (wt.isPrunable) 'Its folder no longer exists',
    ].join('\n');
  }

  String _submoduleTooltip(GitSubmodule sm) => [
    sm.path,
    [_shortSha(sm.sha), if (sm.describe != null) sm.describe!].join('  '),
    switch (sm.state) {
      '-' => 'Not initialized',
      '+' => 'Checked out at a different commit than recorded',
      'U' => 'Has merge conflicts',
      _ => 'Up to date',
    },
  ].join('\n');

  static Widget _tooltip(String message, Widget child) => Tooltip(
    message: message,
    waitDuration: const Duration(milliseconds: 600),
    child: child,
  );

  Future<void> _handleTagAction(String action, GitRef tag) async {
    final tab = widget.tab;
    final svc = widget.controller.gitService;
    switch (action) {
      case 'checkout_tag':
        final ok = await showAppConfirmDialog(
          context,
          title: 'Detach HEAD?',
          message: 'Checkout tag "${tag.shortName}" in detached HEAD state?',
          confirmLabel: 'Checkout',
        );
        if (!ok) return;
        await widget.controller.runCommand(
          tab,
          () => svc.checkout(tab.repoRoot, tag.shortName, detach: true),
        );
      case 'push_tag':
        final remote = await widget.controller.resolveRemoteForRef(tab, tag);
        if (remote == null) {
          if (mounted) {
            DesktopUtils.showToast(context, 'No remote configured.');
          }
          return;
        }
        await widget.controller.runCommand(
          tab,
          () => widget.controller.pushTagTab(
            tab,
            remote: remote,
            tagName: tag.shortName,
          ),
        );
      case 'delete_tag':
        final ok = await showAppConfirmDialog(
          context,
          title: 'Delete tag?',
          message: 'Delete local tag "${tag.shortName}"?',
          confirmLabel: 'Delete',
          destructive: true,
        );
        if (!ok) return;
        await widget.controller.runCommand(
          tab,
          () => svc.deleteTag(tab.repoRoot, tag.shortName),
        );
      case 'delete_remote_tag':
        final remote = await widget.controller.resolveRemoteForRef(tab, tag);
        if (remote == null) {
          if (mounted) {
            DesktopUtils.showToast(context, 'No remote configured.');
          }
          return;
        }
        if (!mounted) return;
        final ok = await showAppConfirmDialog(
          context,
          title: 'Delete tag on $remote?',
          message: 'Permanently delete tag "${tag.shortName}" on remote "$remote"?',
          confirmLabel: 'Delete',
          destructive: true,
        );
        if (!ok) return;
        await widget.controller.runCommand(
          tab,
          () => widget.controller.deleteRemoteTagTab(
            tab,
            remote: remote,
            tagName: tag.shortName,
          ),
        );
      case 'copy_name':
        await Clipboard.setData(ClipboardData(text: tag.shortName));
    }
  }

  Future<void> _showTagMenu(Offset pos, GitRef tag) async {
    final host = ContextMenuHost.maybeOf(context);
    if (host == null) return;
    final remote = await widget.controller.resolveRemoteForRef(widget.tab, tag);
    if (!mounted) return;
    host.show(pos, [
      ContextMenuItem(
        icon: Icons.check,
        label: 'Checkout (detached)',
        onPressed: () => _handleTagAction('checkout_tag', tag),
      ),
      _newBranchItem(tag),
      if (remote != null)
        ContextMenuItem(
          icon: Icons.upload_outlined,
          label: 'Push tag to $remote',
          onPressed: () => _handleTagAction('push_tag', tag),
        ),
      const MenuSeparator(),
      ContextMenuItem(
        icon: Icons.delete_outline,
        label: 'Delete tag',
        onPressed: () => _handleTagAction('delete_tag', tag),
      ),
      if (remote != null)
        ContextMenuItem(
          icon: Icons.delete_forever_outlined,
          label: 'Delete tag on $remote',
          onPressed: () => _handleTagAction('delete_remote_tag', tag),
        ),
      const MenuSeparator(),
      ContextMenuItem(
        icon: Icons.copy,
        label: 'Copy name',
        onPressed: () => _handleTagAction('copy_name', tag),
      ),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final primary = theme.colorScheme.primary;
    final q = _filterCtrl.text.trim().toLowerCase();
    bool matches(String name) => q.isEmpty || name.toLowerCase().contains(q);

    final refs = widget.tab.refs.where((r) => matches(r.shortName)).toList();
    final locals = refs.where((r) => r.kind == GitRefKind.localBranch).toList();
    final remotes =
        refs.where((r) => r.kind == GitRefKind.remoteBranch).toList();
    final tags = refs.where((r) => r.kind == GitRefKind.tag).toList();
    final stashes = _stashes.where((s) => matches(s.message)).toList();
    final worktrees =
        _worktrees.where((w) => matches(w.branch ?? w.path)).toList();
    final submodules = _submodules.where((s) => matches(s.path)).toList();

    final remotesByName = <String, List<GitRef>>{};
    for (final r in remotes) {
      final idx = r.shortName.indexOf('/');
      final remoteName = idx > 0 ? r.shortName.substring(0, idx) : 'remote';
      remotesByName.putIfAbsent(remoteName, () => []).add(r);
    }

    return Container(
      color: theme.cardColor,
      child: Column(
        children: [
          Container(
            height: 36,
            padding: const EdgeInsets.symmetric(horizontal: 6),
            decoration: BoxDecoration(
              border: Border(bottom: BorderSide(color: theme.dividerColor)),
            ),
            child: Row(
              children: [
                if (widget.onCollapse != null)
                  IconButton(
                    tooltip: 'Hide Project Pane',
                    icon: const Icon(Icons.chevron_left, size: 16),
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints.tightFor(
                      width: 24,
                      height: 24,
                    ),
                    onPressed: widget.onCollapse,
                  ),
                Icon(Icons.alt_route_outlined, size: 15, color: primary),
                const SizedBox(width: 6),
                Expanded(
                  child: SizedBox(
                    height: 28,
                    child: TextField(
                      key: const Key('refs_filter'),
                      controller: _filterCtrl,
                      style: const TextStyle(fontSize: 12),
                      decoration: InputDecoration(
                        fillColor: Theme.of(context).scaffoldBackgroundColor,
                        hintText: 'Filter refs…',
                        // Also makes the box fill its height; without an icon
                        // it shrinks to the text.
                        prefixIcon: const Icon(Icons.search, size: 15),
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 0,
                        ),
                        suffixIcon: _filterCtrl.text.isEmpty
                            ? null
                            : IconButton(
                                tooltip: 'Clear filter',
                                icon: const Icon(Icons.close, size: 12),
                                padding: EdgeInsets.zero,
                                onPressed: () {
                                  _filterCtrl.clear();
                                  setState(() {});
                                },
                              ),
                      ),
                      onChanged: (_) => setState(() {}),
                    ),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: ListView(
              children: [
                _sectionHeader(
                  theme,
                  'branches',
                  'Local Branches',
                  locals.length,
                ),
                if (!_collapsedSections.contains('branches'))
                  for (final r in locals)
                    _buildRefRow(
                      theme,
                      r,
                      icon: Icons.alt_route_outlined,
                      iconColor: r.isHead ? primary : null,
                      showDot: r.isHead,
                      badge: (r.ahead > 0 || r.behind > 0)
                          ? '${r.ahead > 0 ? '↑${r.ahead}' : ''}'
                              '${r.ahead > 0 && r.behind > 0 ? ' ' : ''}'
                              '${r.behind > 0 ? '↓${r.behind}' : ''}'
                          : null,
                    ),
                _sectionHeader(theme, 'remotes', 'Remotes', remotes.length),
                if (!_collapsedSections.contains('remotes'))
                  for (final entry in remotesByName.entries) ...[
                    GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onSecondaryTapDown: (d) =>
                          _showRemoteMenu(d.globalPosition, entry.key),
                      child: _tooltip(
                        [
                          entry.key,
                          ?_remote(entry.key)?.fetchUrl,
                        ].join('\n'),
                        Padding(
                          padding: const EdgeInsets.only(
                            left: 16,
                            top: 4,
                            bottom: 2,
                          ),
                          child: Text(
                            entry.key,
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: theme.colorScheme.onSurface.withValues(
                                alpha: 0.6,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    for (final r in entry.value)
                      _buildRefRow(
                        theme,
                        r,
                        indent: 22,
                        icon: Icons.cloud_outlined,
                      ),
                  ],
                _sectionHeader(theme, 'tags', 'Tags', tags.length),
                if (!_collapsedSections.contains('tags'))
                  for (final r in tags)
                    _buildRefRow(
                      theme,
                      r,
                      icon: Icons.local_offer_outlined,
                      iconColor: const Color(0xFFD29922),
                    ),
                _sectionHeader(theme, 'stashes', 'Stashes', stashes.length),
                if (!_collapsedSections.contains('stashes'))
                  for (final s in stashes)
                    GestureDetector(
                      onSecondaryTapDown: (d) =>
                          _showStashMenu(d.globalPosition, s),
                      child: _tooltip(
                        _stashTooltip(s),
                        ListTile(
                          dense: true,
                          visualDensity: const VisualDensity(vertical: -4),
                          leading: const Icon(
                            Icons.inventory_2_outlined,
                            size: 13,
                          ),
                          title: Text(
                            s.message,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 11.5),
                          ),
                          subtitle: Text(
                            'stash@{${s.index}}',
                            style: AppTheme.monoStyle(fontSize: 10.5),
                          ),
                        ),
                      ),
                    ),
                _sectionHeader(
                  theme,
                  'worktrees',
                  'Worktrees',
                  worktrees.length,
                ),
                if (!_collapsedSections.contains('worktrees'))
                  for (final w in worktrees)
                    GestureDetector(
                      onDoubleTap: () => widget.controller.openRepository(w.path),
                      onSecondaryTapDown: (d) =>
                          _showWorktreeMenu(d.globalPosition, w),
                      child: _tooltip(
                        _worktreeTooltip(w),
                        ListTile(
                          dense: true,
                          visualDensity: const VisualDensity(vertical: -4),
                          leading: Icon(
                            w.isLocked ? Icons.lock_outline : Icons.work_outline,
                            size: 13,
                          ),
                          title: Text(
                            w.branch ?? w.path,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 11.5),
                          ),
                        ),
                      ),
                    ),
                _sectionHeader(
                  theme,
                  'submodules',
                  'Submodules',
                  submodules.length,
                ),
                if (!_collapsedSections.contains('submodules'))
                  for (final sm in submodules)
                    GestureDetector(
                      onDoubleTap: () => widget.controller.openRepository(
                        p.join(widget.tab.repoRoot, sm.path),
                      ),
                      onSecondaryTapDown: (d) =>
                          _showSubmoduleMenu(d.globalPosition, sm),
                      child: _tooltip(
                        _submoduleTooltip(sm),
                        ListTile(
                          dense: true,
                          visualDensity: const VisualDensity(vertical: -4),
                          leading: const Icon(Icons.extension_outlined, size: 13),
                          title: Text(
                            sm.path,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 11.5),
                          ),
                        ),
                      ),
                    ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  void _showStashMenu(Offset pos, GitStash stash) {
    final tab = widget.tab;
    final svc = widget.controller.gitService;
    ContextMenuHost.maybeOf(context)?.show(pos, [
      ContextMenuItem(
        label: 'Apply stash@{${stash.index}}',
        icon: Icons.unarchive_outlined,
        onPressed: () async {
          await widget.controller.runCommand(
            tab,
            () => svc.stashApply(tab.repoRoot, stash.index),
          );
          await _loadExtras();
        },
      ),
      ContextMenuItem(
        label: 'Pop stash@{${stash.index}}',
        icon: Icons.move_to_inbox_outlined,
        onPressed: () async {
          await widget.controller.runCommand(
            tab,
            () => svc.stashPop(tab.repoRoot, index: stash.index),
          );
          await _loadExtras();
        },
      ),
      ContextMenuItem(
        label: 'Show Diff',
        icon: Icons.difference_outlined,
        onPressed: () async {
          final diff = await svc.stashShow(tab.repoRoot, stash.index);
          await widget.controller.openDiffTab(
            DiffTabState(
              key: 'stash:${tab.repoRoot}:${stash.index}',
              title: 'stash@{${stash.index}}',
              description: stash.message,
              repoRoot: tab.repoRoot,
              content: (
                files: diff.files,
                newFileText: null,
                unversionedPreview: null,
                error: null,
              ),
            ),
          );
        },
      ),
      ContextMenuItem(
        label: 'Create Branch from Stash…',
        icon: Icons.alt_route_outlined,
        onPressed: () async {
          final name = await _promptText(
            'Branch from stash@{${stash.index}}',
            label: 'New branch name',
          );
          if (name == null) return;
          await widget.controller.runCommand(
            tab,
            () => svc.stashBranch(tab.repoRoot, name, stash.index),
          );
          await _loadExtras();
        },
      ),
      const MenuSeparator(),
      ContextMenuItem(
        label: 'Drop stash@{${stash.index}}…',
        icon: Icons.delete_outline,
        onPressed: () async {
          final ok = await showAppConfirmDialog(
            context,
            title: 'Drop stash@{${stash.index}}?',
            message: 'Permanently drops "${stash.message}".',
            confirmLabel: 'Drop',
            destructive: true,
          );
          if (!ok) return;
          await widget.controller.runCommand(
            tab,
            () => svc.stashDrop(tab.repoRoot, stash.index),
          );
          await _loadExtras();
        },
      ),
    ]);
  }

  void _showWorktreeMenu(Offset pos, GitWorktree wt) {
    final tab = widget.tab;
    final svc = widget.controller.gitService;
    final isMain = wt.path == tab.repoRoot;
    ContextMenuHost.maybeOf(context)?.show(pos, [
      ContextMenuItem(
        label: 'Open in New Tab',
        icon: Icons.open_in_new,
        onPressed: () => widget.controller.openRepository(wt.path),
      ),
      if (!isMain) ...[
        ContextMenuItem(
          label: wt.isLocked ? 'Unlock Worktree' : 'Lock Worktree',
          icon: wt.isLocked ? Icons.lock_open_outlined : Icons.lock_outline,
          onPressed: () async {
            if (wt.isLocked) {
              await svc.worktreeUnlock(tab.repoRoot, wt.path);
            } else {
              await svc.worktreeLock(tab.repoRoot, wt.path);
            }
            await _loadExtras();
          },
        ),
        const MenuSeparator(),
        ContextMenuItem(
          label: 'Remove Worktree…',
          icon: Icons.delete_outline,
          onPressed: () async {
            final ok = await showAppConfirmDialog(
              context,
              title: 'Remove worktree?',
              message: 'Remove worktree at:\n${wt.path}',
              confirmLabel: 'Remove',
              destructive: true,
            );
            if (!ok) return;
            await svc.worktreeRemove(tab.repoRoot, wt.path, force: true);
            await _loadExtras();
          },
        ),
      ],
    ]);
  }

  void _showSubmoduleMenu(Offset pos, GitSubmodule sm) {
    final tab = widget.tab;
    ContextMenuHost.maybeOf(context)?.show(pos, [
      ContextMenuItem(
        label: 'Open Submodule Tab',
        icon: Icons.open_in_new,
        onPressed: () =>
            widget.controller.openRepository(p.join(tab.repoRoot, sm.path)),
      ),
      const MenuSeparator(),
      ..._submoduleItems(),
    ]);
  }

  List<Widget> _submoduleItems() {
    final tab = widget.tab;
    final svc = widget.controller.gitService;
    return [
      ContextMenuItem(
        label: 'Submodule Init',
        onPressed: () => widget.controller.runCommand(
          tab,
          () => svc.submoduleInit(tab.repoRoot),
        ),
      ),
      ContextMenuItem(
        label: 'Submodule Update (Recursive)',
        onPressed: () => widget.controller.runCommand(
          tab,
          () => svc.submoduleUpdate(tab.repoRoot, init: true, recursive: true),
        ),
      ),
      ContextMenuItem(
        label: 'Submodule Sync',
        onPressed: () => widget.controller.runCommand(
          tab,
          () => svc.submoduleSync(tab.repoRoot),
        ),
      ),
    ];
  }

  Widget _sectionHeader(
    ThemeData theme,
    String key,
    String title,
    int count,
  ) {
    final collapsed = _collapsedSections.contains(key);
    return InkWell(
      onTap: () => _toggleSection(key),
      onSecondaryTapDown: (d) => _showSectionMenu(d.globalPosition, key),
      child: Container(
        height: 26,
        padding: const EdgeInsets.symmetric(horizontal: 6),
        color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.35),
        child: Row(
          children: [
            Icon(
              collapsed ? Icons.chevron_right : Icons.expand_more,
              size: 14,
            ),
            const SizedBox(width: 4),
            Text(
              title,
              style: const TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
              ),
            ),
            const Spacer(),
            Text(
              '$count',
              style: TextStyle(
                fontSize: 10.5,
                color: theme.colorScheme.onSurface.withValues(alpha: 0.55),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildRefRow(
    ThemeData theme,
    GitRef ref, {
    required IconData icon,
    Color? iconColor,
    double indent = 12,
    bool showDot = false,
    String? badge,
  }) {
    final primary = theme.colorScheme.primary;
    final isTag = ref.kind == GitRefKind.tag;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onDoubleTap: ref.isHead
          ? null
          : () => isTag
              ? _handleTagAction('checkout_tag', ref)
              : _handleBranchAction('checkout', ref),
      onSecondaryTapDown: (d) => isTag
          ? _showTagMenu(d.globalPosition, ref)
          : _showBranchMenu(d.globalPosition, ref),
      child: _tooltip(
        _refTooltip(ref),
        HoverSurface(
          child: SizedBox(
            height: 25,
            child: Padding(
              padding: EdgeInsets.only(left: indent, right: 8),
              child: Row(
                children: [
                  if (showDot)
                    Container(
                      width: 6,
                      height: 6,
                      margin: const EdgeInsets.only(right: 5),
                      decoration: BoxDecoration(
                        color: primary,
                        shape: BoxShape.circle,
                      ),
                    ),
                  Icon(icon, size: 13, color: iconColor),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      ref.shortName,
                      overflow: TextOverflow.ellipsis,
                      style: AppTheme.monoStyle(
                        fontSize: 11.5,
                        fontWeight:
                            ref.isHead ? FontWeight.w700 : FontWeight.normal,
                        color: ref.isHead ? primary : null,
                      ),
                    ),
                  ),
                  if (badge != null)
                    Text(
                      badge,
                      style: AppTheme.monoStyle(
                        fontSize: 10.5,
                        color: primary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
