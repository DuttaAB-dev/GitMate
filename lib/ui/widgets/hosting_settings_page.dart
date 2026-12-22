import 'package:file_selector/file_selector.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smart_vcs_kit/smart_vcs_kit.dart';

import '../../hosting/hosting_provider.dart';
import '../../services/preferences_service.dart';
import '../../state/git_controller.dart';
import '../dialogs/hosting_dialogs.dart';

/// Settings → Hosting tab (D5) for detected CLIs, accounts, self-managed hosts,
/// and change-request defaults.
class HostingSettingsPage extends StatefulWidget {
  const HostingSettingsPage({super.key, required this.controller});

  final GitController controller;

  @override
  State<HostingSettingsPage> createState() => _HostingSettingsPageState();
}

class _HostingSettingsPageState extends State<HostingSettingsPage> {
  late final TextEditingController _ghPathCtrl = TextEditingController(
    text: widget.controller.customGhPath ?? '',
  );
  late final TextEditingController _gheHostsCtrl = TextEditingController(
    text: widget.controller.gheHosts.join('\n'),
  );
  late final TextEditingController _glabPathCtrl = TextEditingController(
    text: widget.controller.hostingRegistry.byId('gitlab')?.customExecutablePath ??
        '',
  );
  late final TextEditingController _gitlabHostsCtrl = TextEditingController(
    text:
        widget.controller.hostingRegistry
            .byId('gitlab')
            ?.selfManagedHosts
            .join('\n') ??
        '',
  );
  PreferencesService? _prefs;
  CliAvailability? _ghCli;
  AuthStatus? _ghAuth;
  CliAvailability? _glabCli;
  Map<String, AuthStatus> _gitlabAuthByHost = const {};

  @override
  void initState() {
    super.initState();
    _initAndDetect();
  }

  @override
  void dispose() {
    _ghPathCtrl.dispose();
    _gheHostsCtrl.dispose();
    _glabPathCtrl.dispose();
    _gitlabHostsCtrl.dispose();
    super.dispose();
  }

  Future<void> _initAndDetect() async {
    await _loadGitlabPrefs();
    await _detect();
  }

  Future<void> _loadGitlabPrefs() async {
    final prefs = PreferencesService(await SharedPreferences.getInstance());
    _prefs = prefs;
    final glab = widget.controller.hostingRegistry.byId('gitlab');
    final savedPath = prefs.getCustomGlabPath();
    final savedHosts = prefs.getGitlabHosts();
    if (glab != null) {
      if (savedPath != null && savedPath.isNotEmpty) {
        glab.customExecutablePath = savedPath;
      }
      if (savedHosts.isNotEmpty) {
        glab.selfManagedHosts = savedHosts;
      }
    }
    if (!mounted) return;
    setState(() {
      if (_glabPathCtrl.text.isEmpty && savedPath != null) {
        _glabPathCtrl.text = savedPath;
      }
      if (_gitlabHostsCtrl.text.isEmpty && savedHosts.isNotEmpty) {
        _gitlabHostsCtrl.text = savedHosts.join('\n');
      }
    });
  }

  Future<void> _detect() async {
    final gh = widget.controller.hostingRegistry.byId('github');
    CliAvailability? ghCli;
    AuthStatus? ghAuth;
    if (gh != null) {
      ghCli = await gh.checkCli();
      if (ghCli.installed) ghAuth = await gh.authStatus(gh.defaultHost);
    }

    final glab = widget.controller.hostingRegistry.byId('gitlab');
    CliAvailability? glabCli;
    final gitlabAuth = <String, AuthStatus>{};
    if (glab != null) {
      glabCli = await glab.checkCli();
      if (glabCli.installed) {
        final hosts = <String>[
          glab.defaultHost,
          for (final h in glab.selfManagedHosts)
            if (h.trim().isNotEmpty &&
                h.trim().toLowerCase() != glab.defaultHost.toLowerCase())
              h.trim(),
        ];
        for (final host in hosts) {
          gitlabAuth[host] = await glab.authStatus(host);
        }
      }
    }

    if (mounted) {
      setState(() {
        _ghCli = ghCli;
        _ghAuth = ghAuth;
        _glabCli = glabCli;
        _gitlabAuthByHost = gitlabAuth;
      });
    }
  }

  Future<void> _applyGlabPath(String rawPath) async {
    final clean = rawPath.trim().isEmpty ? null : rawPath.trim();
    final glab = widget.controller.hostingRegistry.byId('gitlab');
    if (glab != null) glab.customExecutablePath = clean;
    final prefs =
        _prefs ?? PreferencesService(await SharedPreferences.getInstance());
    _prefs = prefs;
    await prefs.setCustomGlabPath(clean);
    await _detect();
  }

  Future<void> _saveGitlabHosts() async {
    final hosts = _gitlabHostsCtrl.text
        .split('\n')
        .map((l) => l.trim())
        .where((l) => l.isNotEmpty)
        .toList();
    final glab = widget.controller.hostingRegistry.byId('gitlab');
    if (glab != null) glab.selfManagedHosts = hosts;
    final prefs =
        _prefs ?? PreferencesService(await SharedPreferences.getInstance());
    _prefs = prefs;
    await prefs.setGitlabHosts(hosts);
    await _detect();
    if (mounted) {
      DesktopUtils.showToast(
        context,
        'Saved ${hosts.length} GitLab host(s).',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final gh = c.hostingRegistry.byId('github');
    final glab = c.hostingRegistry.byId('gitlab');
    final activeProvider = c.activeTab?.hostingProvider;
    final crNoun =
        activeProvider?.capabilities.changeRequestNoun ?? 'Pull Request';
    final gitlabHosts = <String>[
      if (glab != null) glab.defaultHost,
      if (glab != null)
        for (final h in glab.selfManagedHosts)
          if (h.trim().isNotEmpty &&
              h.trim().toLowerCase() != glab.defaultHost.toLowerCase())
            h.trim(),
    ];

    return ListView(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
      children: [
        AppSettingsGroup(
          title: 'GitHub (`gh` CLI)',
          description:
              'Powers Pull Requests, Issues, CI status dots, and repository cloning.',
          children: [
            AppSettingsRow(
              title: 'Detected CLI',
              subtitle: _ghCli == null
                  ? 'Checking…'
                  : (_ghCli!.installed
                        ? (_ghCli!.version ?? 'Installed')
                        : 'Not installed on PATH'),
              trailing: OutlinedButton(
                onPressed: _detect,
                child: const Text('Re-check'),
              ),
            ),
            AppSettingsRow(
              title: 'Custom gh executable path',
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _ghPathCtrl,
                      style: AppTheme.monoStyle(fontSize: 12),
                      decoration: const InputDecoration(
                        hintText: 'System auto-detect',
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  OutlinedButton(
                    onPressed: () async {
                      final f = await openFile(
                        confirmButtonText: 'Select gh executable',
                      );
                      if (f != null) {
                        _ghPathCtrl.text = f.path;
                        await c.setCustomGhPath(f.path);
                        await _detect();
                      }
                    },
                    child: const Text('Browse'),
                  ),
                  const SizedBox(width: 6),
                  FilledButton(
                    onPressed: () async {
                      await c.setCustomGhPath(_ghPathCtrl.text);
                      await _detect();
                    },
                    child: const Text('Apply'),
                  ),
                ],
              ),
            ),
            AppSettingsRow(
              title: 'github.com account',
              subtitle: _ghAuth?.authenticated == true
                  ? 'Signed in as ${_ghAuth?.username ?? 'authenticated'}'
                  : 'Not signed in',
              trailing: FilledButton(
                onPressed: gh == null
                    ? null
                    : () async {
                        await HostingAccountDialog.show(
                          context,
                          controller: c,
                          provider: gh,
                          host: gh.defaultHost,
                          tab: c.activeTab,
                        );
                        await _detect();
                      },
                child: Text(
                  _ghAuth?.authenticated == true ? 'Manage…' : 'Log In…',
                ),
              ),
            ),
            AppSettingsRow(
              title: 'GitHub Enterprise hosts (one per line)',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextField(
                    controller: _gheHostsCtrl,
                    maxLines: 3,
                    style: AppTheme.monoStyle(fontSize: 12),
                    decoration: const InputDecoration(
                      hintText: 'github.company.com',
                    ),
                  ),
                  const SizedBox(height: 6),
                  Align(
                    alignment: Alignment.centerRight,
                    child: OutlinedButton(
                      onPressed: () async {
                        final hosts = _gheHostsCtrl.text
                            .split('\n')
                            .map((l) => l.trim())
                            .where((l) => l.isNotEmpty)
                            .toList();
                        await c.setGheHosts(hosts);
                        if (context.mounted) {
                          DesktopUtils.showToast(
                            context,
                            'Saved ${hosts.length} enterprise host(s).',
                          );
                        }
                      },
                      child: const Text('Save Hosts'),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 22),
        AppSettingsGroup(
          title: 'GitLab (`glab` CLI)',
          description:
              'Powers Merge Requests, Issues, CI status dots, and repository cloning.',
          children: [
            AppSettingsRow(
              title: 'Detected CLI',
              subtitle: _glabCli == null
                  ? 'Checking…'
                  : (_glabCli!.installed
                        ? (_glabCli!.version ?? 'Installed')
                        : 'Not installed on PATH'),
              trailing: OutlinedButton(
                onPressed: _detect,
                child: const Text('Re-check'),
              ),
            ),
            AppSettingsRow(
              title: 'Custom glab executable path',
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _glabPathCtrl,
                      style: AppTheme.monoStyle(fontSize: 12),
                      decoration: const InputDecoration(
                        hintText: 'System auto-detect',
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  OutlinedButton(
                    onPressed: () async {
                      final f = await openFile(
                        confirmButtonText: 'Select glab executable',
                      );
                      if (f != null) {
                        _glabPathCtrl.text = f.path;
                        await _applyGlabPath(f.path);
                      }
                    },
                    child: const Text('Browse'),
                  ),
                  const SizedBox(width: 6),
                  FilledButton(
                    onPressed: () => _applyGlabPath(_glabPathCtrl.text),
                    child: const Text('Apply'),
                  ),
                ],
              ),
            ),
            for (final host in gitlabHosts)
              AppSettingsRow(
                title: '$host account',
                subtitle: _gitlabAuthByHost[host]?.authenticated == true
                    ? 'Signed in as ${_gitlabAuthByHost[host]?.username ?? 'authenticated'}'
                    : 'Not signed in',
                trailing: FilledButton(
                  onPressed: glab == null
                      ? null
                      : () async {
                          await HostingAccountDialog.show(
                            context,
                            controller: c,
                            provider: glab,
                            host: host,
                            tab: c.activeTab,
                          );
                          await _detect();
                        },
                  child: Text(
                    _gitlabAuthByHost[host]?.authenticated == true
                        ? 'Manage…'
                        : 'Log In…',
                  ),
                ),
              ),
            AppSettingsRow(
              title: 'Self-managed GitLab hosts (one per line)',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextField(
                    controller: _gitlabHostsCtrl,
                    maxLines: 3,
                    style: AppTheme.monoStyle(fontSize: 12),
                    decoration: const InputDecoration(
                      hintText: 'gitlab.company.com',
                    ),
                  ),
                  const SizedBox(height: 6),
                  Align(
                    alignment: Alignment.centerRight,
                    child: OutlinedButton(
                      onPressed: _saveGitlabHosts,
                      child: const Text('Save Hosts'),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 22),
        AppSettingsGroup(
          title: '$crNoun Defaults',
          children: [
            AppSettingsRow(
              title: 'Default merge method',
              trailing: AppDropdown<MergeMethod>(
                dense: true,
                value: c.hostingDefaultMergeMethod,
                items: const [
                  AppDropdownItem(MergeMethod.squash, 'Squash and merge'),
                  AppDropdownItem(MergeMethod.merge, 'Create merge commit'),
                  AppDropdownItem(MergeMethod.rebase, 'Rebase and merge'),
                ],
                onChanged: (m) => c.setHostingDefaultMergeMethod(m),
              ),
            ),
            AppSwitchRow(
              title: 'Delete branch after merge',
              value: c.hostingDeleteBranchAfterMerge,
              onChanged: (v) => c.setHostingDeleteBranchAfterMerge(v),
            ),
            AppSwitchRow(
              title: 'Create ${crNoun.toLowerCase()}s as draft by default',
              value: c.hostingDraftByDefault,
              onChanged: (v) => c.setHostingDraftByDefault(v),
            ),
            AppSwitchRow(
              title: 'Show CI status dot on branch chip',
              value: c.hostingShowCiOnBranchChip,
              onChanged: (v) => c.setHostingShowCiOnBranchChip(v),
            ),
          ],
        ),
      ],
    );
  }
}
