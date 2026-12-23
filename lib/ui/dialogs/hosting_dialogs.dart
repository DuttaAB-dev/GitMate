import 'package:material_ui/material_ui.dart';
import 'package:smart_vcs_kit/smart_vcs_kit.dart';

import '../../hosting/hosting_provider.dart';
import '../../models/git_models.dart';
import '../../state/git_controller.dart';

/// Account login/logout/CLI-install dialog for a [HostingProvider].
class HostingAccountDialog extends StatefulWidget {
  const HostingAccountDialog({
    super.key,
    required this.controller,
    required this.provider,
    required this.host,
    this.tab,
  });

  final GitController controller;
  final HostingProvider provider;
  final String host;
  final RepoTabState? tab;

  static Future<void> show(
    BuildContext context, {
    required GitController controller,
    required HostingProvider provider,
    required String host,
    RepoTabState? tab,
  }) => showDialog<void>(
    context: context,
    builder: (_) => HostingAccountDialog(
      controller: controller,
      provider: provider,
      host: host,
      tab: tab,
    ),
  );

  @override
  State<HostingAccountDialog> createState() => _HostingAccountDialogState();
}

class _HostingAccountDialogState extends State<HostingAccountDialog> {
  final _tokenCtrl = TextEditingController();
  CliAvailability? _cli;
  AuthStatus? _auth;
  bool _loading = true;
  bool _busy = false;
  String? _webCode;
  Uri? _webUrl;
  LoginSession? _webSession;
  String? _error;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  @override
  void dispose() {
    _webSession?.cancel();
    _tokenCtrl.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    final cli = await widget.provider.checkCli();
    AuthStatus? auth;
    if (cli.installed) {
      auth = await widget.provider.authStatus(widget.host);
    }
    if (!mounted) return;
    setState(() {
      _cli = cli;
      _auth = auth;
      _loading = false;
    });
    if (widget.tab != null) {
      await widget.controller.refreshHostingInfo(widget.tab!);
    }
  }

  Future<void> _loginToken() async {
    final token = _tokenCtrl.text.trim();
    if (token.isEmpty) {
      setState(() => _error = 'Enter a personal access token.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.provider.loginWithToken(widget.host, token);
      _tokenCtrl.clear();
      await _refresh();
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _loginWeb() async {
    setState(() {
      _busy = true;
      _error = null;
      _webCode = null;
      _webUrl = null;
    });
    try {
      final session = await widget.provider.loginWeb(widget.host);
      _webSession = session;
      session.oneTimeCode.then((code) {
        if (mounted && code != null) setState(() => _webCode = code);
      });
      session.verificationUrl.then((url) {
        if (mounted && url != null) {
          setState(() => _webUrl = url);
          widget.controller.openUrlInBrowser(url);
        }
      });
      await session.done;
      _webSession = null;
      await _refresh();
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _logout() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.provider.logout(widget.host);
      await _refresh();
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cli = _cli;
    final auth = _auth;
    return AppDialog(
      title: '${widget.provider.displayName} Account',
      subtitle: widget.host,
      icon: Icons.hub_outlined,
      width: 500,
      busy: _loading || _busy,
      actions: [
        TextButton(
          onPressed: () {
            _webSession?.cancel();
            Navigator.pop(context);
          },
          child: const Text('Close'),
        ),
      ],
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (cli != null && !cli.installed) ...[
            AppInlineMessage(
              '${widget.provider.cliName} CLI is not installed.\n\n'
              '${cli.installHint ?? ''}',
              kind: AppMessageKind.warning,
            ),
          ] else if (auth != null && auth.authenticated) ...[
            AppInlineMessage(
              'Signed in to ${widget.host}'
              '${auth.username != null ? ' as ${auth.username}' : ''}.',
              kind: AppMessageKind.success,
            ),
            if (cli?.version != null) ...[
              const SizedBox(height: 8),
              Text(
                cli!.version!,
                style: AppTheme.monoStyle(fontSize: 11.5),
              ),
            ],
            const SizedBox(height: 12),
            Align(
              alignment: Alignment.centerLeft,
              child: AppDestructiveButton(
                label: 'Log Out',
                onPressed: _busy ? null : _logout,
              ),
            ),
          ] else if (cli != null && cli.installed) ...[
            AppInlineMessage(
              'Not signed in to ${widget.host}. Sign in via browser device '
              'flow or paste a personal access token.',
              kind: AppMessageKind.info,
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _tokenCtrl,
              obscureText: true,
              style: AppTheme.monoStyle(fontSize: 12),
              decoration: const InputDecoration(
                labelText: 'Personal Access Token',
                isDense: true,
              ),
              onSubmitted: (_) => _loginToken(),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                FilledButton(
                  onPressed: _busy ? null : _loginToken,
                  child: const Text('Sign In with Token'),
                ),
                const SizedBox(width: 8),
                OutlinedButton.icon(
                  icon: const Icon(Icons.open_in_browser, size: 16),
                  label: const Text('Browser Login'),
                  onPressed: _busy ? null : _loginWeb,
                ),
              ],
            ),
            if (_webCode != null || _webUrl != null) ...[
              const SizedBox(height: 12),
              AppInsetBox(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (_webCode != null)
                      SelectableText(
                        'One-time code: $_webCode',
                        style: AppTheme.monoStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: Theme.of(context).colorScheme.primary,
                        ),
                      ),
                    if (_webUrl != null)
                      SelectableText(
                        _webUrl.toString(),
                        style: AppTheme.monoStyle(fontSize: 11.5),
                      ),
                  ],
                ),
              ),
            ],
          ],
          if (_error != null) ...[
            const SizedBox(height: 10),
            AppInlineMessage(_error!),
          ],
        ],
      ),
    );
  }
}

/// Dialog for creating a new PR/MR from the active branch.
class CreatePullRequestDialog extends StatefulWidget {
  const CreatePullRequestDialog({
    super.key,
    required this.controller,
    required this.tab,
  });

  final GitController controller;
  final RepoTabState tab;

  static Future<ChangeRequest?> show(
    BuildContext context, {
    required GitController controller,
    required RepoTabState tab,
  }) => showDialog<ChangeRequest>(
    context: context,
    builder: (_) => CreatePullRequestDialog(controller: controller, tab: tab),
  );

  @override
  State<CreatePullRequestDialog> createState() =>
      _CreatePullRequestDialogState();
}

class _CreatePullRequestDialogState extends State<CreatePullRequestDialog> {
  late final TextEditingController _baseCtrl = TextEditingController(
    text: _defaultBase(),
  );
  late final TextEditingController _headCtrl = TextEditingController(
    text: widget.tab.branchStatus.head,
  );
  final _titleCtrl = TextEditingController();
  final _bodyCtrl = TextEditingController();
  late bool _draft = widget.controller.hostingDraftByDefault;
  bool _running = false;
  String? _error;

  String _defaultBase() {
    for (final r in widget.tab.refs) {
      if (r.kind == GitRefKind.localBranch &&
          (r.shortName == 'main' || r.shortName == 'master')) {
        return r.shortName;
      }
    }
    return 'main';
  }

  @override
  void initState() {
    super.initState();
    _prefillFromCommits();
  }

  Future<void> _prefillFromCommits() async {
    final base = _baseCtrl.text.trim();
    final head = _headCtrl.text.trim();
    if (base.isEmpty || head.isEmpty || base == head) return;
    try {
      final commits = await widget.controller.gitService.log(
        widget.tab.repoRoot,
        refs: ['$base..$head'],
        maxCount: 20,
      );
      if (!mounted || commits.isEmpty) return;
      if (_titleCtrl.text.isEmpty) {
        _titleCtrl.text = commits.first.subject;
      }
      if (_bodyCtrl.text.isEmpty && commits.length > 1) {
        _bodyCtrl.text = [
          for (final c in commits.reversed) '- ${c.subject}',
        ].join('\n');
      }
      setState(() {});
    } catch (_) {}
  }

  @override
  void dispose() {
    _baseCtrl.dispose();
    _headCtrl.dispose();
    _titleCtrl.dispose();
    _bodyCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final provider = widget.tab.hostingProvider;
    final remote = widget.tab.remoteUrl;
    if (provider == null || remote == null) return;
    final title = _titleCtrl.text.trim();
    if (title.isEmpty) {
      setState(() => _error = 'Title is required.');
      return;
    }
    setState(() {
      _running = true;
      _error = null;
    });
    try {
      // Push first if current branch has no upstream yet.
      if (widget.tab.branchStatus.upstream == null &&
          !widget.tab.branchStatus.isDetached) {
        await widget.controller.pushTab(widget.tab);
      }
      final created = await provider.createChangeRequest(
        remote.toRepoRef(),
        CreateCrRequest(
          baseBranch: _baseCtrl.text.trim(),
          headBranch: _headCtrl.text.trim(),
          title: title,
          body: _bodyCtrl.text.trim(),
          draft: _draft,
        ),
      );
      if (mounted) {
        Navigator.pop(context, created);
        DesktopUtils.showToast(
          context,
          'Created ${provider.capabilities.changeRequestShortNoun} '
          '#${created.number}',
        );
      }
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _running = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final noun =
        widget.tab.hostingProvider?.capabilities.changeRequestNoun ??
        'Pull Request';
    return AppDialog(
      title: 'Create $noun',
      subtitle: widget.tab.remoteUrl?.repoPath,
      icon: Icons.merge_type,
      width: 580,
      busy: _running,
      actions: [
        TextButton(
          onPressed: _running ? null : () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _running ? null : _submit,
          child: Text(_draft ? 'Create Draft $noun' : 'Create $noun'),
        ),
      ],
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _baseCtrl,
                  style: AppTheme.monoStyle(fontSize: 12),
                  decoration: const InputDecoration(
                    labelText: 'Base branch',
                    isDense: true,
                  ),
                ),
              ),
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 8),
                child: Icon(Icons.arrow_back, size: 16),
              ),
              Expanded(
                child: TextField(
                  controller: _headCtrl,
                  style: AppTheme.monoStyle(fontSize: 12),
                  decoration: const InputDecoration(
                    labelText: 'Head branch',
                    isDense: true,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _titleCtrl,
            autofocus: true,
            style: const TextStyle(fontSize: 13),
            decoration: const InputDecoration(labelText: 'Title'),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _bodyCtrl,
            maxLines: 6,
            minLines: 4,
            style: const TextStyle(fontSize: 12.5),
            decoration: const InputDecoration(labelText: 'Description'),
          ),
          const SizedBox(height: 8),
          AppSettingsGroup(
            children: [
              AppCheckRow(
                title: 'Create as draft',
                value: _draft,
                onChanged: (v) => setState(() => _draft = v),
              ),
            ],
          ),
          if (_error != null) ...[
            const SizedBox(height: 10),
            AppInlineMessage(_error!),
          ],
        ],
      ),
    );
  }
}

/// Searchable list of GitHub/GitLab repositories embedded in [CloneDialog].
class HostedReposCloneTab extends StatefulWidget {
  const HostedReposCloneTab({
    super.key,
    required this.provider,
    required this.onPickUrl,
  });

  final HostingProvider provider;
  final ValueChanged<String> onPickUrl;

  @override
  State<HostedReposCloneTab> createState() => _HostedReposCloneTabState();
}

class _HostedReposCloneTabState extends State<HostedReposCloneTab> {
  final _queryCtrl = TextEditingController();
  List<HostedRepo> _repos = const [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _queryCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final list = await widget.provider.listRepos(limit: 100);
      if (mounted) setState(() => _repos = list);
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final q = _queryCtrl.text.trim().toLowerCase();
    final filtered = _repos
        .where(
          (r) =>
              q.isEmpty ||
              r.fullName.toLowerCase().contains(q) ||
              r.description.toLowerCase().contains(q),
        )
        .toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          controller: _queryCtrl,
          style: const TextStyle(fontSize: 12.5),
          decoration: InputDecoration(
            fillColor: Theme.of(context).scaffoldBackgroundColor,
            hintText: 'Search repositories…',
            prefixIcon: Icon(Icons.search, size: 16),
            isDense: true,
          ),
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: 8),
        if (_error != null) AppInlineMessage(_error!),
        if (_loading) const LinearProgressIndicator(minHeight: 2),
        Expanded(
          child: filtered.isEmpty && !_loading
              ? Center(
                  child: Text(
                    'No repositories found.',
                    style: TextStyle(color: theme.textTheme.bodySmall?.color),
                  ),
                )
              : ListView.separated(
                  itemCount: filtered.length,
                  separatorBuilder: (_, _) =>
                      Divider(height: 1, color: theme.dividerColor),
                  itemBuilder: (context, i) {
                    final r = filtered[i];
                    return ListTile(
                      dense: true,
                      leading: Icon(
                        r.isPrivate ? Icons.lock_outline : Icons.public,
                        size: 16,
                      ),
                      title: Text(
                        r.fullName,
                        style: AppTheme.monoStyle(fontSize: 12),
                      ),
                      subtitle: r.description.isEmpty
                          ? null
                          : Text(
                              r.description,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 11),
                            ),
                      onTap: () => widget.onPickUrl(r.cloneUrl),
                    );
                  },
                ),
        ),
      ],
    );
  }
}
