import 'package:material_ui/material_ui.dart';
import 'package:smart_vcs_kit/smart_vcs_kit.dart';

import '../../services/git_service.dart';
import '../../state/git_controller.dart';

/// Options selected from [showFetchOptionsDialog].
typedef FetchOptions = ({String? remote, bool all, bool prune, bool tags});

/// Options selected from [showPullOptionsDialog].
typedef PullOptions = ({
  PullMode mode,
  bool autostash,
  String? remote,
  String? branch,
});

/// Options selected from [showPushOptionsDialog].
typedef PushOptions = ({
  String? remote,
  bool setUpstream,
  bool forceWithLease,
  bool tags,
});

Future<FetchOptions?> showFetchOptionsDialog(
  BuildContext context, {
  required RepoTabState tab,
  required List<String> remotes,
  bool initialPrune = true,
  bool initialTags = true,
}) {
  return showDialog<FetchOptions>(
    context: context,
    builder: (_) => _FetchOptionsDialog(
      tab: tab,
      remotes: remotes,
      initialPrune: initialPrune,
      initialTags: initialTags,
    ),
  );
}

class _FetchOptionsDialog extends StatefulWidget {
  const _FetchOptionsDialog({
    required this.tab,
    required this.remotes,
    required this.initialPrune,
    required this.initialTags,
  });

  final RepoTabState tab;
  final List<String> remotes;
  final bool initialPrune;
  final bool initialTags;

  @override
  State<_FetchOptionsDialog> createState() => _FetchOptionsDialogState();
}

class _FetchOptionsDialogState extends State<_FetchOptionsDialog> {
  bool _all = false;
  late String _remote = widget.remotes.contains('origin')
      ? 'origin'
      : (widget.remotes.isNotEmpty ? widget.remotes.first : '');
  late bool _prune = widget.initialPrune;
  late bool _tags = widget.initialTags;

  void _submit() {
    Navigator.pop<FetchOptions>(context, (
      remote: _all || _remote.isEmpty ? null : _remote,
      all: _all,
      prune: _prune,
      tags: _tags,
    ));
  }

  @override
  Widget build(BuildContext context) {
    return AppDialog(
      title: 'Fetch Options',
      subtitle: widget.tab.name,
      icon: Icons.sync_outlined,
      width: 480,
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _submit,
          child: const Text('Fetch'),
        ),
      ],
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppSettingsGroup(
            title: 'Remotes',
            children: [
              AppCheckRow(
                title: 'Fetch all remotes',
                value: _all,
                onChanged: (v) => setState(() => _all = v),
              ),
              if (!_all && widget.remotes.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 4, 14, 10),
                  child: AppDropdown<String>(
                    value: _remote,
                    labelText: 'Remote',
                    dense: true,
                    items: [
                      for (final r in widget.remotes) AppDropdownItem(r, r),
                    ],
                    onChanged: (v) => setState(() => _remote = v),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 12),
          AppSettingsGroup(
            title: 'Options',
            children: [
              AppCheckRow(
                title: 'Prune deleted remote branches',
                subtitle: 'Passes --prune to remove stale tracking refs.',
                value: _prune,
                onChanged: (v) => setState(() => _prune = v),
              ),
              AppCheckRow(
                title: 'Fetch tags',
                subtitle: 'Passes --tags to download all tags.',
                value: _tags,
                onChanged: (v) => setState(() => _tags = v),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

Future<PullOptions?> showPullOptionsDialog(
  BuildContext context, {
  required RepoTabState tab,
  required List<String> remotes,
  PullMode initialMode = PullMode.merge,
  bool initialAutostash = false,
}) {
  return showDialog<PullOptions>(
    context: context,
    builder: (_) => _PullOptionsDialog(
      tab: tab,
      remotes: remotes,
      initialMode: initialMode,
      initialAutostash: initialAutostash,
    ),
  );
}

class _PullOptionsDialog extends StatefulWidget {
  const _PullOptionsDialog({
    required this.tab,
    required this.remotes,
    required this.initialMode,
    required this.initialAutostash,
  });

  final RepoTabState tab;
  final List<String> remotes;
  final PullMode initialMode;
  final bool initialAutostash;

  @override
  State<_PullOptionsDialog> createState() => _PullOptionsDialogState();
}

class _PullOptionsDialogState extends State<_PullOptionsDialog> {
  late PullMode _mode = widget.initialMode;
  late bool _autostash = widget.initialAutostash;
  String _remote = '';
  final _branchCtrl = TextEditingController();

  @override
  void dispose() {
    _branchCtrl.dispose();
    super.dispose();
  }

  void _submit() {
    Navigator.pop<PullOptions>(context, (
      mode: _mode,
      autostash: _autostash,
      remote: _remote.isEmpty ? null : _remote,
      branch: _branchCtrl.text.trim().isEmpty ? null : _branchCtrl.text.trim(),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final upstream = widget.tab.branchStatus.upstream;
    return AppDialog(
      title: 'Pull Options',
      subtitle: upstream != null ? 'Tracking $upstream' : widget.tab.name,
      icon: Icons.download_outlined,
      width: 520,
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _submit,
          child: const Text('Pull'),
        ),
      ],
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppSettingsGroup(
            title: 'Integration mode',
            children: [
              AppRadioRow(
                title: 'Merge',
                subtitle: 'Uses --no-rebase to integrate upstream commits.',
                selected: _mode == PullMode.merge,
                onSelected: () => setState(() => _mode = PullMode.merge),
              ),
              AppRadioRow(
                title: 'Rebase',
                subtitle: 'Replays local commits on top of upstream.',
                selected: _mode == PullMode.rebase,
                onSelected: () => setState(() => _mode = PullMode.rebase),
              ),
              AppRadioRow(
                title: 'Fast-forward only',
                subtitle: 'Refuses to create a merge commit (--ff-only).',
                selected: _mode == PullMode.ffOnly,
                onSelected: () => setState(() => _mode = PullMode.ffOnly),
              ),
            ],
          ),
          const SizedBox(height: 12),
          AppSettingsGroup(
            title: 'Options',
            children: [
              AppCheckRow(
                title: 'Autostash local changes',
                subtitle: 'Temporarily stashes and reapplies uncommitted edits.',
                value: _autostash,
                onChanged: (v) => setState(() => _autostash = v),
              ),
              if (widget.remotes.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 4, 14, 10),
                  child: Row(
                    children: [
                      Expanded(
                        child: AppDropdown<String>(
                          value: _remote,
                          labelText: 'Remote (optional)',
                          dense: true,
                          items: [
                            const AppDropdownItem('', 'Default tracking'),
                            for (final r in widget.remotes)
                              AppDropdownItem(r, r),
                          ],
                          onChanged: (v) => setState(() => _remote = v),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextField(
                          controller: _branchCtrl,
                          style: AppTheme.monoStyle(fontSize: 12.5),
                          decoration: const InputDecoration(
                            labelText: 'Branch (optional)',
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

Future<PushOptions?> showPushOptionsDialog(
  BuildContext context, {
  required RepoTabState tab,
  required List<String> remotes,
  bool initialForceWithLease = false,
  bool initialTags = false,
}) {
  return showDialog<PushOptions>(
    context: context,
    builder: (_) => _PushOptionsDialog(
      tab: tab,
      remotes: remotes,
      initialForceWithLease: initialForceWithLease,
      initialTags: initialTags,
    ),
  );
}

class _PushOptionsDialog extends StatefulWidget {
  const _PushOptionsDialog({
    required this.tab,
    required this.remotes,
    required this.initialForceWithLease,
    required this.initialTags,
  });

  final RepoTabState tab;
  final List<String> remotes;
  final bool initialForceWithLease;
  final bool initialTags;

  @override
  State<_PushOptionsDialog> createState() => _PushOptionsDialogState();
}

class _PushOptionsDialogState extends State<_PushOptionsDialog> {
  late String _remote = widget.remotes.contains('origin')
      ? 'origin'
      : (widget.remotes.isNotEmpty ? widget.remotes.first : '');
  late bool _setUpstream = widget.tab.branchStatus.upstream == null;
  late bool _forceWithLease = widget.initialForceWithLease;
  late bool _tags = widget.initialTags;

  void _submit() {
    Navigator.pop<PushOptions>(context, (
      remote: _remote.isEmpty ? null : _remote,
      setUpstream: _setUpstream,
      forceWithLease: _forceWithLease,
      tags: _tags,
    ));
  }

  @override
  Widget build(BuildContext context) {
    final branch = widget.tab.branchStatus;
    return AppDialog(
      title: _forceWithLease ? 'Force Push with Lease' : 'Push Options',
      subtitle: 'Branch: ${branch.displayBranch}',
      icon: _forceWithLease
          ? Icons.warning_amber_rounded
          : Icons.upload_outlined,
      width: 500,
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        if (_forceWithLease)
          AppDestructiveButton(
            label: 'Force Push with Lease',
            onPressed: _submit,
          )
        else
          FilledButton(
            onPressed: _submit,
            child: const Text('Push'),
          ),
      ],
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (widget.remotes.isNotEmpty) ...[
            AppDropdown<String>(
              value: _remote,
              labelText: 'Remote',
              dense: true,
              items: [
                for (final r in widget.remotes) AppDropdownItem(r, r),
              ],
              onChanged: (v) => setState(() => _remote = v),
            ),
            const SizedBox(height: 12),
          ],
          AppSettingsGroup(
            title: 'Options',
            children: [
              AppCheckRow(
                title: 'Set upstream tracking branch',
                subtitle: 'Passes --set-upstream for new branches.',
                value: _setUpstream,
                onChanged: (v) => setState(() => _setUpstream = v),
              ),
              AppCheckRow(
                title: 'Push tags',
                subtitle: 'Passes --tags alongside the branch.',
                value: _tags,
                onChanged: (v) => setState(() => _tags = v),
              ),
              AppCheckRow(
                title: 'Force with lease (--force-with-lease --force-if-includes)',
                subtitle: 'Safer than --force; refuses if remote has unseen commits.',
                value: _forceWithLease,
                onChanged: (v) => setState(() => _forceWithLease = v),
              ),
            ],
          ),
          if (_forceWithLease) ...[
            const SizedBox(height: 12),
            const AppInlineMessage(
              'Force push rewrites remote history for this branch. '
              'Plain --force is never used; --force-with-lease and '
              '--force-if-includes protect unseen commits.',
              kind: AppMessageKind.warning,
            ),
          ],
        ],
      ),
    );
  }
}
