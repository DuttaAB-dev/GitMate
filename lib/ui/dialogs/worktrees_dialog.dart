import 'package:file_selector/file_selector.dart';
import 'package:material_ui/material_ui.dart';
import 'package:smart_vcs_kit/smart_vcs_kit.dart';

import '../../models/git_models.dart';
import '../../services/git_service_advanced.dart';
import '../../state/git_controller.dart';

/// Manages Git worktrees: list, add (existing or new branch), open in tab,
/// lock/unlock, remove, and prune.
class WorktreesDialog extends StatefulWidget {
  const WorktreesDialog({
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
  }) {
    return showDialog<void>(
      context: context,
      builder: (_) => WorktreesDialog(controller: controller, tab: tab),
    );
  }

  @override
  State<WorktreesDialog> createState() => _WorktreesDialogState();
}

class _WorktreesDialogState extends State<WorktreesDialog> {
  List<GitWorktree> _worktrees = const [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  Future<void> _reload() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final list = await widget.controller.gitService.worktreeList(
        widget.tab.repoRoot,
      );
      if (mounted) setState(() => _worktrees = list);
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _add() async {
    final pathCtrl = TextEditingController();
    final branchCtrl = TextEditingController();
    var createNew = true;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AppDialog(
          title: 'Add Worktree',
          icon: Icons.work_outline,
          width: 520,
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Add'),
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
                      controller: pathCtrl,
                      autofocus: true,
                      style: AppTheme.monoStyle(fontSize: 12.5),
                      decoration: const InputDecoration(
                        labelText: 'Worktree folder path',
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  OutlinedButton(
                    onPressed: () async {
                      final dir = await getDirectoryPath(
                        confirmButtonText: 'Select Folder',
                      );
                      if (dir != null) pathCtrl.text = dir;
                    },
                    child: const Text('Browse'),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              TextField(
                controller: branchCtrl,
                style: AppTheme.monoStyle(fontSize: 12.5),
                decoration: const InputDecoration(
                  labelText: 'Branch name',
                ),
              ),
              const SizedBox(height: 10),
              AppSettingsGroup(
                children: [
                  AppCheckRow(
                    title: 'Create a new branch (-b)',
                    value: createNew,
                    onChanged: (v) => setLocal(() => createNew = v),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    final wtPath = pathCtrl.text.trim();
    final branch = branchCtrl.text.trim();
    pathCtrl.dispose();
    branchCtrl.dispose();
    if (ok != true || wtPath.isEmpty) return;

    try {
      await widget.controller.gitService.worktreeAdd(
        widget.tab.repoRoot,
        wtPath,
        newBranch: createNew && branch.isNotEmpty ? branch : null,
        branch: !createNew && branch.isNotEmpty ? branch : null,
      );
      await _reload();
      await widget.controller.openRepository(wtPath);
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    }
  }

  Future<void> _remove(GitWorktree wt) async {
    final confirm = await showAppConfirmDialog(
      context,
      title: 'Remove worktree?',
      message: 'Remove worktree at:\n${wt.path}',
      confirmLabel: 'Remove',
      destructive: true,
    );
    if (!confirm) return;
    try {
      await widget.controller.gitService.worktreeRemove(
        widget.tab.repoRoot,
        wt.path,
        force: true,
      );
      await _reload();
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    }
  }

  Future<void> _prune() async {
    try {
      await widget.controller.gitService.worktreePrune(widget.tab.repoRoot);
      await _reload();
      if (mounted) DesktopUtils.showToast(context, 'Pruned stale worktrees.');
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AppDialog(
      title: 'Worktrees',
      subtitle: widget.tab.repoRoot,
      icon: Icons.work_outline,
      width: 640,
      height: 440,
      scrollable: false,
      busy: _loading,
      actions: [
        OutlinedButton.icon(
          icon: const Icon(Icons.add, size: 16),
          label: const Text('Add Worktree'),
          onPressed: _add,
        ),
        TextButton.icon(
          icon: const Icon(Icons.cleaning_services_outlined, size: 15),
          label: const Text('Prune'),
          onPressed: _prune,
        ),
        const Spacer(),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Close'),
        ),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_error != null) ...[
            AppInlineMessage(_error!),
            const SizedBox(height: 8),
          ],
          Expanded(
            child: ListView.separated(
              itemCount: _worktrees.length,
              separatorBuilder: (_, _) =>
                  Divider(height: 1, color: theme.dividerColor),
              itemBuilder: (context, i) {
                final wt = _worktrees[i];
                final isMain = wt.path == widget.tab.repoRoot;
                return ListTile(
                  dense: true,
                  leading: Icon(
                    wt.isLocked ? Icons.lock_outline : Icons.work_outline,
                    size: 18,
                  ),
                  title: Text(
                    wt.branch ?? (wt.isDetached ? '(detached)' : wt.path),
                    style: AppTheme.monoStyle(
                      fontSize: 12.5,
                      fontWeight: isMain ? FontWeight.w700 : FontWeight.w500,
                    ),
                  ),
                  subtitle: Text(
                    wt.path,
                    style: AppTheme.monoStyle(fontSize: 11),
                  ),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        tooltip: 'Open in new tab',
                        icon: const Icon(Icons.open_in_new, size: 16),
                        onPressed: () {
                          widget.controller.openRepository(wt.path);
                          Navigator.pop(context);
                        },
                      ),
                      if (!isMain) ...[
                        IconButton(
                          tooltip: wt.isLocked ? 'Unlock' : 'Lock',
                          icon: Icon(
                            wt.isLocked
                                ? Icons.lock_open_outlined
                                : Icons.lock_outline,
                            size: 16,
                          ),
                          onPressed: () async {
                            if (wt.isLocked) {
                              await widget.controller.gitService.worktreeUnlock(
                                widget.tab.repoRoot,
                                wt.path,
                              );
                            } else {
                              await widget.controller.gitService.worktreeLock(
                                widget.tab.repoRoot,
                                wt.path,
                              );
                            }
                            await _reload();
                          },
                        ),
                        IconButton(
                          tooltip: 'Remove worktree',
                          icon: const Icon(Icons.delete_outline, size: 16),
                          onPressed: () => _remove(wt),
                        ),
                      ],
                    ],
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
