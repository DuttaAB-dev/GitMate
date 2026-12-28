import 'package:material_ui/material_ui.dart';
import 'package:smart_vcs_kit/smart_vcs_kit.dart';

import '../../models/git_models.dart';
import '../../services/git_exception.dart';
import '../../services/git_service_advanced.dart';
import '../../state/git_controller.dart';

/// Public dialog for creating a new Git branch with name validation,
/// configurable start point, and a "switch to it" option.
class CreateBranchDialog extends StatefulWidget {
  const CreateBranchDialog({
    super.key,
    required this.controller,
    required this.tab,
    this.initialName = '',
    this.startPoint = 'HEAD',
  });

  final GitController controller;
  final RepoTabState tab;
  final String initialName;
  final String startPoint;

  static Future<bool> show(
    BuildContext context, {
    required GitController controller,
    required RepoTabState tab,
    String initialName = '',
    String startPoint = 'HEAD',
  }) async {
    final result = await showDialog<bool>(
      context: context,
      builder: (_) => CreateBranchDialog(
        controller: controller,
        tab: tab,
        initialName: initialName,
        startPoint: startPoint,
      ),
    );
    return result ?? false;
  }

  @override
  State<CreateBranchDialog> createState() => _CreateBranchDialogState();
}

class _CreateBranchDialogState extends State<CreateBranchDialog> {
  late final TextEditingController _nameCtrl;
  late final TextEditingController _startPointCtrl = TextEditingController(
    text: widget.startPoint,
  );
  bool _switchTo = true;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _nameCtrl = TextEditingController(text: widget.initialName);
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _startPointCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final name = _nameCtrl.text.trim();
    if (name.isEmpty) {
      setState(() => _error = 'Branch name cannot be empty.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });

    try {
      final check = await widget.controller.gitService.runner.run(
        ['check-ref-format', '--branch', name],
        workingDirectory: widget.tab.repoRoot,
        readOnly: true,
        allowedExitCodes: const {0, 1, 128},
      );
      if (check.exitCode != 0) {
        if (mounted) {
          setState(() {
            _busy = false;
            _error = check.stderr.trim().isNotEmpty
                ? check.stderr.trim()
                : 'Invalid branch name "$name".';
          });
        }
        return;
      }

      final startPoint = _startPointCtrl.text.trim();
      await widget.controller.runCommand(
        widget.tab,
        () => widget.controller.gitService.createBranch(
          widget.tab.repoRoot,
          name,
          startPoint: startPoint.isEmpty ? null : startPoint,
          checkout: _switchTo,
        ),
      );
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = '$e';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return AppDialog(
      title: 'Create new branch',
      icon: Icons.add_road_outlined,
      width: 440,
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _busy ? null : _submit,
          child: Text(_switchTo ? 'Create & Switch' : 'Create'),
        ),
      ],
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextField(
            controller: _nameCtrl,
            autofocus: true,
            enabled: !_busy,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(fontSize: 13),
            decoration: const InputDecoration(
              labelText: 'Branch name',
              hintText: 'feature/my-branch',
            ),
            onSubmitted: (_) => _submit(),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _startPointCtrl,
            enabled: !_busy,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(fontSize: 13),
            decoration: const InputDecoration(
              labelText: 'Start point',
              hintText: 'HEAD',
            ),
            onSubmitted: (_) => _submit(),
          ),
          const SizedBox(height: 12),
          InkWell(
            borderRadius: BorderRadius.circular(AppRadii.control),
            onTap: _busy ? null : () => setState(() => _switchTo = !_switchTo),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Checkbox(
                  value: _switchTo,
                  onChanged: _busy
                      ? null
                      : (v) => setState(() => _switchTo = v ?? true),
                ),
                const Text('Switch to new branch'),
              ],
            ),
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

/// Public searchable quick switcher for local and remote branches.
class BranchQuickSwitcherDialog extends StatefulWidget {
  const BranchQuickSwitcherDialog({
    super.key,
    required this.controller,
    required this.tab,
  });

  final GitController controller;
  final RepoTabState tab;

  static Future<void> show(
    BuildContext context, {
    required GitController controller,
    required RepoTabState tab,
  }) async {
    await showDialog<void>(
      context: context,
      builder: (_) => BranchQuickSwitcherDialog(
        controller: controller,
        tab: tab,
      ),
    );
  }

  @override
  State<BranchQuickSwitcherDialog> createState() =>
      _BranchQuickSwitcherDialogState();
}

class _BranchQuickSwitcherDialogState
    extends State<BranchQuickSwitcherDialog> {
  final TextEditingController _query = TextEditingController();

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  Future<void> _createBranch() async {
    final created = await CreateBranchDialog.show(
      context,
      controller: widget.controller,
      tab: widget.tab,
      initialName: _query.text.trim(),
    );
    if (created && mounted) {
      Navigator.of(context).pop();
    }
  }

  String _localNameForRemote(String remoteRef) {
    final slash = remoteRef.indexOf('/');
    return slash >= 0 ? remoteRef.substring(slash + 1) : remoteRef;
  }

  Future<void> _checkoutRef(GitRef ref) async {
    if (ref.isHead) {
      if (mounted) Navigator.of(context).pop();
      return;
    }

    final isRemote = ref.kind == GitRefKind.remoteBranch;
    final target = isRemote ? _localNameForRemote(ref.shortName) : ref.shortName;

    Future<void> doCheckout() => widget.controller.gitService.checkout(
      widget.tab.repoRoot,
      target,
      createBranchFromRemote: isRemote ? ref.shortName : null,
    );

    try {
      await widget.controller.runCommand(widget.tab, doCheckout);
      if (mounted) Navigator.of(context).pop();
    } on GitException catch (e) {
      if (!mounted) return;
      final lower = e.message.toLowerCase();
      final isDirty = lower.contains('would be overwritten') ||
          lower.contains('please commit your changes or stash them');
      if (!isDirty) {
        DesktopUtils.showToast(context, e.message, isError: true);
        return;
      }
      final stashAndSwitch = await showAppConfirmDialog(
        context,
        title: 'Uncommitted changes',
        message:
            'Switching to "$target" would overwrite local changes.\n\n'
            'Stash your changes and switch?',
        confirmLabel: 'Stash & Switch',
      );
      if (!stashAndSwitch || !mounted) return;
      try {
        await widget.controller.runCommand(widget.tab, () async {
          await widget.controller.gitService.stashPush(
            widget.tab.repoRoot,
            message: 'Auto-stash before switching to $target',
          );
          await doCheckout();
        });
        if (mounted) Navigator.of(context).pop();
      } catch (retryError) {
        if (mounted) {
          DesktopUtils.showToast(context, '$retryError', isError: true);
        }
      }
    } catch (e) {
      if (mounted) {
        DesktopUtils.showToast(context, '$e', isError: true);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final q = _query.text.trim().toLowerCase();
    final branches = widget.tab.refs
        .where(
          (r) =>
              (r.kind == GitRefKind.localBranch ||
                  r.kind == GitRefKind.remoteBranch) &&
              (q.isEmpty || r.shortName.toLowerCase().contains(q)),
        )
        .toList();

    return AppDialog(
      title: 'Switch branch',
      icon: Icons.alt_route_outlined,
      width: 440,
      height: 400,
      scrollable: false,
      actions: [
        TextButton.icon(
          icon: const Icon(Icons.add, size: 15),
          label: const Text('Create new branch…'),
          onPressed: _createBranch,
        ),
        const Spacer(),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Close'),
        ),
      ],
      child: Column(
        children: [
          TextField(
            controller: _query,
            autofocus: true,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(fontSize: 13),
            decoration: InputDecoration(
              fillColor: Theme.of(context).scaffoldBackgroundColor,
              hintText: 'Search branches…',
              prefixIcon: Icon(Icons.search, size: 16),
              isDense: true,
            ),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 8),
          Expanded(
            child: ListView.builder(
              itemCount: branches.length,
              itemBuilder: (context, i) {
                final r = branches[i];
                return ListTile(
                  dense: true,
                  visualDensity: VisualDensity.compact,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 8),
                  leading: Icon(
                    r.isHead
                        ? Icons.check
                        : (r.kind == GitRefKind.localBranch
                            ? Icons.alt_route_outlined
                            : Icons.cloud_outlined),
                    size: 16,
                    color: r.isHead ? theme.colorScheme.primary : null,
                  ),
                  title: Text(
                    r.shortName,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontSize: 13,
                      fontWeight:
                          r.isHead ? FontWeight.w600 : FontWeight.normal,
                    ),
                  ),
                  onTap: () => _checkoutRef(r),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
