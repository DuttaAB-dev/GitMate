import 'package:material_ui/material_ui.dart';
import 'package:smart_vcs_kit/smart_vcs_kit.dart';

import '../../hosting/hosting_provider.dart';
import '../../state/git_controller.dart';
import '../dialogs/hosting_dialogs.dart';
import 'min_width_scroll.dart';

/// Workspace view for listing/reviewing/merging Pull Requests (or Merge
/// Requests) and listing Issues for the repository's detected hosting provider.
class PullRequestsView extends StatefulWidget {
  const PullRequestsView({
    super.key,
    required this.controller,
    required this.tab,
    required this.onClose,
    this.initialShowIssues = false,
  });

  final GitController controller;
  final RepoTabState tab;
  final VoidCallback onClose;
  final bool initialShowIssues;

  @override
  State<PullRequestsView> createState() => _PullRequestsViewState();
}

class _PullRequestsViewState extends State<PullRequestsView> {
  late int _section = widget.initialShowIssues ? 1 : 0; // 0 = PRs, 1 = Issues
  CrState _crState = CrState.open;
  IssueState _issueState = IssueState.open;

  List<ChangeRequest> _prs = const [];
  List<Issue> _issues = const [];
  ChangeRequest? _selectedPr;
  ChangeRequestDetail? _detail;
  List<DiffFile> _diffFiles = const [];
  bool _loading = false;
  bool _detailLoading = false;
  String? _error;
  bool _usingCache = false;
  int _detailTab = 0; // 0 = Overview, 1 = Files Diff, 2 = Checks

  HostingProvider? get _provider => widget.tab.hostingProvider;

  @override
  void initState() {
    super.initState();
    _prs = widget.tab.cachedChangeRequests;
    _loadList();
  }

  Future<void> _loadList() async {
    final provider = _provider;
    final remote = widget.tab.remoteUrl;
    if (provider == null || remote == null) return;
    setState(() {
      _loading = true;
      _error = null;
      _usingCache = false;
    });
    try {
      if (_section == 0) {
        final list = await provider.listChangeRequests(
          remote.toRepoRef(),
          state: _crState,
        );
        widget.tab.cachedChangeRequests = list;
        widget.tab.hostingOfflineNotice = null;
        if (!mounted) return;
        setState(() {
          _prs = list;
          if (_selectedPr == null && list.isNotEmpty) {
            _selectedPr = list.first;
            _loadDetail(list.first);
          }
        });
      } else {
        final issues = await provider.listIssues(
          remote.toRepoRef(),
          state: _issueState,
        );
        if (mounted) setState(() => _issues = issues);
      }
    } on HostingException catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.message;
        if (e.isOffline &&
            _section == 0 &&
            widget.tab.cachedChangeRequests.isNotEmpty) {
          _usingCache = true;
          _prs = widget.tab.cachedChangeRequests;
          widget.tab.hostingOfflineNotice = e.message;
        }
      });
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _loadDetail(ChangeRequest pr) async {
    final provider = _provider;
    final remote = widget.tab.remoteUrl;
    if (provider == null || remote == null) return;
    setState(() {
      _selectedPr = pr;
      _detailLoading = true;
      _detail = null;
      _diffFiles = const [];
    });
    try {
      final detail = await provider.getChangeRequest(
        remote.toRepoRef(),
        pr.number,
      );
      final rawDiff = await provider.changeRequestDiff(
        remote.toRepoRef(),
        pr.number,
      );
      final parsed = UnifiedDiffParser.parse(rawDiff);
      if (!mounted || _selectedPr?.number != pr.number) return;
      setState(() {
        _detail = detail;
        _diffFiles = parsed;
      });
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _detailLoading = false);
    }
  }

  Future<void> _review(ReviewAction action) async {
    final provider = _provider;
    final remote = widget.tab.remoteUrl;
    final pr = _selectedPr;
    if (provider == null || remote == null || pr == null) return;

    final bodyCtrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AppDialog(
        title: switch (action) {
          ReviewAction.approve => 'Approve #${pr.number}',
          ReviewAction.requestChanges => 'Request Changes on #${pr.number}',
          ReviewAction.comment => 'Comment on #${pr.number}',
        },
        icon: Icons.rate_review_outlined,
        width: 480,
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Submit'),
          ),
        ],
        child: TextField(
          controller: bodyCtrl,
          maxLines: 4,
          autofocus: true,
          decoration: const InputDecoration(labelText: 'Review comment'),
        ),
      ),
    );
    final body = bodyCtrl.text.trim();
    bodyCtrl.dispose();
    if (ok != true) return;
    try {
      await provider.review(
        remote.toRepoRef(),
        pr.number,
        action,
        body: body.isEmpty ? null : body,
      );
      if (mounted) {
        DesktopUtils.showToast(context, 'Review submitted.');
        await _loadDetail(pr);
      }
    } catch (e) {
      if (mounted) DesktopUtils.showToast(context, '$e', isError: true);
    }
  }

  Future<void> _merge() async {
    final provider = _provider;
    final remote = widget.tab.remoteUrl;
    final pr = _selectedPr;
    if (provider == null || remote == null || pr == null) return;

    var method = widget.controller.hostingDefaultMergeMethod;
    var deleteBranch = widget.controller.hostingDeleteBranchAfterMerge;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AppDialog(
          title: 'Merge #${pr.number}',
          subtitle: pr.title,
          icon: Icons.call_merge,
          width: 460,
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Merge'),
            ),
          ],
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AppDropdown<MergeMethod>(
                value: method,
                labelText: 'Merge method',
                dense: true,
                items: const [
                  AppDropdownItem(MergeMethod.squash, 'Squash and merge'),
                  AppDropdownItem(MergeMethod.merge, 'Create merge commit'),
                  AppDropdownItem(MergeMethod.rebase, 'Rebase and merge'),
                ],
                onChanged: (m) => setLocal(() => method = m),
              ),
              const SizedBox(height: 10),
              AppSettingsGroup(
                children: [
                  AppCheckRow(
                    title: 'Delete branch after merge',
                    value: deleteBranch,
                    onChanged: (v) => setLocal(() => deleteBranch = v),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    if (ok != true) return;
    try {
      await provider.mergeChangeRequest(
        remote.toRepoRef(),
        pr.number,
        method,
        deleteBranch: deleteBranch,
      );
      if (mounted) {
        DesktopUtils.showToast(context, 'Merged #${pr.number}.');
        await _loadList();
      }
    } catch (e) {
      if (mounted) DesktopUtils.showToast(context, '$e', isError: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final provider = _provider;
    final noun = provider?.capabilities.changeRequestNoun ?? 'Pull Request';

    if (provider == null || widget.tab.remoteUrl == null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const AppInlineMessage(
                'No supported hosting provider detected for this repository.',
                kind: AppMessageKind.info,
              ),
              const SizedBox(height: 12),
              OutlinedButton(
                onPressed: widget.onClose,
                child: const Text('Back to Files'),
              ),
            ],
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          height: 40,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          decoration: BoxDecoration(
            color: theme.cardColor,
            border: Border(bottom: BorderSide(color: theme.dividerColor)),
          ),
          child: Row(
            children: [
              Expanded(
                child: MinWidthScroll(
                  minWidth: 480,
                  child: Row(
                    children: [
                      Expanded(
                        child: AppTabStrip(
                          tabs: [
                            AppTabItem('${noun}s', icon: Icons.merge_type),
                            const AppTabItem(
                              'Issues',
                              icon: Icons.bug_report_outlined,
                            ),
                          ],
                          selectedIndex: _section,
                          onSelected: (i) {
                            setState(() => _section = i);
                            _loadList();
                          },
                        ),
                      ),
                      if (_section == 0) ...[
                        SizedBox(
                          width: 120,
                          child: AppDropdown<CrState>(
                            value: _crState,
                            dense: true,
                            items: const [
                              AppDropdownItem(CrState.open, 'Open'),
                              AppDropdownItem(CrState.closed, 'Closed'),
                              AppDropdownItem(CrState.merged, 'Merged'),
                              AppDropdownItem(CrState.all, 'All'),
                            ],
                            onChanged: (s) {
                              setState(() => _crState = s);
                              _loadList();
                            },
                          ),
                        ),
                        const SizedBox(width: 8),
                        FilledButton.icon(
                          icon: const Icon(Icons.add, size: 15),
                          label: Text(
                            'New ${provider.capabilities.changeRequestShortNoun}',
                          ),
                          onPressed: () async {
                            final created = await CreatePullRequestDialog.show(
                              context,
                              controller: widget.controller,
                              tab: widget.tab,
                            );
                            if (created != null) await _loadList();
                          },
                        ),
                      ] else
                        SizedBox(
                          width: 120,
                          child: AppDropdown<IssueState>(
                            value: _issueState,
                            dense: true,
                            items: const [
                              AppDropdownItem(IssueState.open, 'Open'),
                              AppDropdownItem(IssueState.closed, 'Closed'),
                              AppDropdownItem(IssueState.all, 'All'),
                            ],
                            onChanged: (s) {
                              setState(() => _issueState = s);
                              _loadList();
                            },
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 6),
              IconButton(
                tooltip: 'Refresh',
                icon: const Icon(Icons.refresh, size: 18),
                onPressed: _loadList,
              ),
              IconButton(
                tooltip: 'Close',
                icon: const Icon(Icons.close, size: 18),
                onPressed: widget.onClose,
              ),
            ],
          ),
        ),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.all(8),
            child: AppInlineMessage(
              _usingCache ? 'Offline — showing cached list. $_error' : _error!,
              kind: _usingCache ? AppMessageKind.warning : AppMessageKind.error,
            ),
          ),
        if (_loading) const LinearProgressIndicator(minHeight: 2),
        Expanded(
          child: _section == 1
              ? _buildIssuesList(theme)
              : MinWidthScroll(
                  minWidth: 760,
                  child: Row(
                    children: [
                      SizedBox(width: 340, child: _buildPrList(theme)),
                      const VerticalDivider(width: 1),
                      Expanded(child: _buildPrDetail(theme)),
                    ],
                  ),
                ),
        ),
      ],
    );
  }

  Widget _buildPrList(ThemeData theme) {
    final noun = _provider?.capabilities.changeRequestNoun ?? 'Pull Request';
    if (_prs.isEmpty && !_loading) {
      return Center(
        child: Text(
          'No matching ${noun.toLowerCase()}s.',
          style: TextStyle(color: theme.textTheme.bodySmall?.color),
        ),
      );
    }
    return ListView.separated(
      itemCount: _prs.length,
      separatorBuilder: (_, _) => Divider(height: 1, color: theme.dividerColor),
      itemBuilder: (context, i) {
        final pr = _prs[i];
        final selected = _selectedPr?.number == pr.number;
        return Material(
          color: selected
              ? theme.colorScheme.primary.withValues(alpha: 0.14)
              : Colors.transparent,
          child: ListTile(
            dense: true,
            title: Text(
              '#${pr.number} ${pr.title}',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w500,
              ),
            ),
            subtitle: Text(
              '${pr.author} · ${pr.headRef} → ${pr.baseRef}'
              '${pr.isDraft ? ' · Draft' : ''}',
              overflow: TextOverflow.ellipsis,
              style: AppTheme.monoStyle(fontSize: 10.5),
            ),
            onTap: () => _loadDetail(pr),
          ),
        );
      },
    );
  }

  Widget _buildPrDetail(ThemeData theme) {
    final pr = _selectedPr;
    final detail = _detail;
    final noun = _provider?.capabilities.changeRequestNoun ?? 'Pull Request';
    if (pr == null) {
      return Center(
        child: Text('Select a ${noun.toLowerCase()} to view details.'),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 10, 8),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '#${pr.number} ${pr.title}',
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${pr.author} · ${pr.headRef} → ${pr.baseRef} · ${pr.state}',
                      style: AppTheme.monoStyle(
                        fontSize: 11.5,
                        color: theme.textTheme.bodySmall?.color,
                      ),
                    ),
                  ],
                ),
              ),
              OutlinedButton(
                onPressed: () async {
                  try {
                    await _provider!.checkoutChangeRequest(
                      widget.tab.repoRoot,
                      pr.number,
                    );
                    await widget.controller.refreshTab(widget.tab);
                    if (mounted) {
                      DesktopUtils.showToast(
                        context,
                        'Checked out #${pr.number}',
                      );
                    }
                  } catch (e) {
                    if (mounted) {
                      DesktopUtils.showToast(context, '$e', isError: true);
                    }
                  }
                },
                child: const Text('Checkout'),
              ),
              const SizedBox(width: 6),
              OutlinedButton(
                onPressed: () => _review(ReviewAction.approve),
                child: const Text('Approve'),
              ),
              const SizedBox(width: 6),
              OutlinedButton(
                onPressed: () => _review(ReviewAction.comment),
                child: const Text('Comment'),
              ),
              const SizedBox(width: 6),
              FilledButton(onPressed: _merge, child: const Text('Merge')),
              if (pr.url != null)
                IconButton(
                  tooltip: 'Open in browser',
                  icon: const Icon(Icons.open_in_browser, size: 18),
                  onPressed: () =>
                      widget.controller.openUrlInBrowser(Uri.parse(pr.url!)),
                ),
            ],
          ),
        ),
        AppTabStrip(
          tabs: [
            const AppTabItem('Overview', icon: Icons.notes),
            AppTabItem(
              'Files (${_diffFiles.length})',
              icon: Icons.difference_outlined,
            ),
            AppTabItem(
              'Checks (${detail?.checks.length ?? 0})',
              icon: Icons.check_circle_outline,
            ),
          ],
          selectedIndex: _detailTab,
          onSelected: (i) => setState(() => _detailTab = i),
        ),
        if (_detailLoading) const LinearProgressIndicator(minHeight: 2),
        Expanded(
          child: switch (_detailTab) {
            1 => SvnDiffViewer(
              diffFiles: _diffFiles,
              viewMode: widget.controller.diffViewMode,
              onToggleViewMode: widget.controller.setDiffViewMode,
            ),
            2 => ListView(
              padding: const EdgeInsets.all(14),
              children: [
                if (detail == null || detail.checks.isEmpty)
                  const Text('No CI checks reported.')
                else
                  for (final c in detail.checks)
                    ListTile(
                      dense: true,
                      leading: Icon(
                        switch (c.state) {
                          CiCheckState.pass => Icons.check_circle,
                          CiCheckState.fail => Icons.cancel,
                          CiCheckState.pending => Icons.hourglass_top,
                          _ => Icons.remove_circle_outline,
                        },
                        size: 16,
                        color: switch (c.state) {
                          CiCheckState.pass => const Color(0xFF3FB950),
                          CiCheckState.fail => const Color(0xFFF85149),
                          CiCheckState.pending => const Color(0xFFD29922),
                          _ => theme.disabledColor,
                        },
                      ),
                      title: Text(
                        c.name,
                        style: const TextStyle(fontSize: 12.5),
                      ),
                      subtitle: Text(
                        c.rawState,
                        style: const TextStyle(fontSize: 11),
                      ),
                    ),
              ],
            ),
            _ => ListView(
              padding: const EdgeInsets.all(14),
              children: [
                SelectableText(
                  detail?.body.isNotEmpty == true
                      ? detail!.body
                      : '(No description provided.)',
                  style: const TextStyle(fontSize: 12.5, height: 1.45),
                ),
                if (detail != null && detail.reviews.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  const Text(
                    'Reviews',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  for (final r in detail.reviews)
                    ListTile(
                      dense: true,
                      leading: const Icon(Icons.rate_review_outlined, size: 15),
                      title: Text(
                        '${r.author} — ${r.state}',
                        style: const TextStyle(fontSize: 12),
                      ),
                      subtitle: r.body.isEmpty ? null : Text(r.body),
                    ),
                ],
                if (detail != null && detail.comments.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  const Text(
                    'Comments',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  for (final c in detail.comments)
                    ListTile(
                      dense: true,
                      leading: const Icon(Icons.chat_bubble_outline, size: 15),
                      title: Text(
                        c.author,
                        style: const TextStyle(fontSize: 12),
                      ),
                      subtitle: Text(c.body),
                    ),
                ],
              ],
            ),
          },
        ),
      ],
    );
  }

  Widget _buildIssuesList(ThemeData theme) {
    if (_issues.isEmpty && !_loading) {
      return Center(
        child: Text(
          'No matching issues.',
          style: TextStyle(color: theme.textTheme.bodySmall?.color),
        ),
      );
    }
    return ListView.separated(
      itemCount: _issues.length,
      separatorBuilder: (_, _) => Divider(height: 1, color: theme.dividerColor),
      itemBuilder: (context, i) {
        final issue = _issues[i];
        return ListTile(
          dense: true,
          leading: Icon(
            Icons.bug_report_outlined,
            size: 16,
            color: theme.colorScheme.primary,
          ),
          title: Text(
            '#${issue.number} ${issue.title}',
            style: const TextStyle(fontSize: 12.5),
          ),
          subtitle: Text(
            '${issue.author} · ${issue.state}'
            '${issue.labels.isEmpty ? '' : ' · ${issue.labels.join(', ')}'}',
            style: const TextStyle(fontSize: 11),
          ),
          onTap: issue.url == null
              ? null
              : () => widget.controller.openUrlInBrowser(Uri.parse(issue.url!)),
        );
      },
    );
  }
}
