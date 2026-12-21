import 'package:file_selector/file_selector.dart';
import 'package:material_ui/material_ui.dart';
import 'package:smart_vcs_kit/smart_vcs_kit.dart';

import '../../hosting/hosting_provider.dart';
import '../../state/git_controller.dart';
import '../dialogs/hosting_dialogs.dart';

/// Settings → Hosting tab (D5) for detected CLIs, accounts, self-managed hosts,
/// and PR defaults.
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
  CliAvailability? _ghCli;
  AuthStatus? _ghAuth;

  @override
  void initState() {
    super.initState();
    _detect();
  }

  @override
  void dispose() {
    _ghPathCtrl.dispose();
    _gheHostsCtrl.dispose();
    super.dispose();
  }

  Future<void> _detect() async {
    final gh = widget.controller.hostingRegistry.byId('github');
    if (gh == null) return;
    final cli = await gh.checkCli();
    AuthStatus? auth;
    if (cli.installed) auth = await gh.authStatus(gh.defaultHost);
    if (mounted) {
      setState(() {
        _ghCli = cli;
        _ghAuth = auth;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final gh = c.hostingRegistry.byId('github');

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
          children: const [
            AppSettingsRow(
              title: 'Status',
              child: AppInlineMessage(
                'GitLab (`glab`) provider support is scheduled for Phase 15.',
                kind: AppMessageKind.info,
              ),
            ),
          ],
        ),
        const SizedBox(height: 22),
        AppSettingsGroup(
          title: 'Pull Request Defaults',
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
              title: 'Create pull requests as draft by default',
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
