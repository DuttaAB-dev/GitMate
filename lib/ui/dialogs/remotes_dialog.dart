import 'package:material_ui/material_ui.dart';
import 'package:smart_vcs_kit/smart_vcs_kit.dart';

import '../../models/git_models.dart';
import '../../state/git_controller.dart';

/// Dialog for listing, adding, editing, renaming, removing, and pruning remotes.
class RemotesDialog extends StatefulWidget {
  const RemotesDialog({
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
      builder: (_) => RemotesDialog(controller: controller, tab: tab),
    );
  }

  @override
  State<RemotesDialog> createState() => _RemotesDialogState();
}

class _RemotesDialogState extends State<RemotesDialog> {
  List<GitRemote> _remotes = const [];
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
      final list = await widget.controller.gitService.remotes(
        widget.tab.repoRoot,
      );
      if (mounted) setState(() => _remotes = list);
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _addOrEdit({GitRemote? existing}) async {
    final nameCtrl = TextEditingController(text: existing?.name ?? '');
    final fetchCtrl = TextEditingController(text: existing?.fetchUrl ?? '');
    final pushCtrl = TextEditingController(
      text: (existing != null && existing.pushUrl != existing.fetchUrl)
          ? existing.pushUrl
          : '',
    );

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AppDialog(
        title: existing == null ? 'Add Remote' : 'Edit Remote',
        icon: Icons.cloud_outlined,
        width: 500,
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(existing == null ? 'Add' : 'Save'),
          ),
        ],
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              controller: nameCtrl,
              autofocus: existing == null,
              style: AppTheme.monoStyle(fontSize: 12.5),
              decoration: const InputDecoration(labelText: 'Remote name'),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: fetchCtrl,
              autofocus: existing != null,
              style: AppTheme.monoStyle(fontSize: 12.5),
              decoration: const InputDecoration(labelText: 'Fetch URL'),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: pushCtrl,
              style: AppTheme.monoStyle(fontSize: 12.5),
              decoration: const InputDecoration(
                labelText: 'Push URL (optional, defaults to Fetch URL)',
              ),
            ),
          ],
        ),
      ),
    );

    final name = nameCtrl.text.trim();
    final fetchUrl = fetchCtrl.text.trim();
    final pushUrl = pushCtrl.text.trim();
    nameCtrl.dispose();
    fetchCtrl.dispose();
    pushCtrl.dispose();

    if (ok != true || name.isEmpty || fetchUrl.isEmpty) return;

    try {
      final svc = widget.controller.gitService;
      if (existing == null) {
        await svc.addRemote(widget.tab.repoRoot, name, fetchUrl);
      } else {
        var targetName = existing.name;
        if (name != existing.name) {
          await svc.renameRemote(widget.tab.repoRoot, existing.name, name);
          targetName = name;
        }
        await svc.setRemoteUrl(widget.tab.repoRoot, targetName, fetchUrl);
        if (pushUrl.isNotEmpty) {
          await svc.setRemoteUrl(
            widget.tab.repoRoot,
            targetName,
            pushUrl,
            pushOnly: true,
          );
        }
      }
      await widget.controller.refreshTab(widget.tab);
      await _reload();
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    }
  }

  Future<void> _remove(GitRemote remote) async {
    final confirm = await showAppConfirmDialog(
      context,
      title: 'Remove remote "${remote.name}"?',
      message: 'This removes the remote configuration and its tracking refs.',
      confirmLabel: 'Remove',
      destructive: true,
    );
    if (!confirm) return;
    try {
      await widget.controller.gitService.removeRemote(
        widget.tab.repoRoot,
        remote.name,
      );
      await widget.controller.refreshTab(widget.tab);
      await _reload();
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    }
  }

  Future<void> _prune(GitRemote remote) async {
    try {
      await widget.controller.gitService.prune(
        widget.tab.repoRoot,
        remote.name,
      );
      await widget.controller.refreshTab(widget.tab);
      if (mounted) {
        DesktopUtils.showToast(context, 'Pruned ${remote.name}');
      }
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AppDialog(
      title: 'Remotes',
      subtitle: widget.tab.repoRoot,
      icon: Icons.cloud_outlined,
      width: 640,
      height: 400,
      scrollable: false,
      busy: _loading,
      actions: [
        OutlinedButton.icon(
          icon: const Icon(Icons.add, size: 16),
          label: const Text('Add Remote'),
          onPressed: () => _addOrEdit(),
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
            const SizedBox(height: 10),
          ],
          Expanded(
            child: _remotes.isEmpty && !_loading
                ? Center(
                    child: Text(
                      'No remotes configured.',
                      style: TextStyle(color: theme.textTheme.bodySmall?.color),
                    ),
                  )
                : ListView.separated(
                    itemCount: _remotes.length,
                    separatorBuilder: (_, _) =>
                        Divider(height: 1, color: theme.dividerColor),
                    itemBuilder: (context, i) {
                      final r = _remotes[i];
                      return ListTile(
                        dense: true,
                        leading: const Icon(Icons.cloud_outlined, size: 18),
                        title: Text(
                          r.name,
                          style: AppTheme.monoStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        subtitle: Text(
                          r.pushUrl != r.fetchUrl
                              ? 'fetch: ${r.fetchUrl}\npush:  ${r.pushUrl}'
                              : r.fetchUrl,
                          style: AppTheme.monoStyle(fontSize: 11),
                        ),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              tooltip: 'Prune stale tracking branches',
                              icon: const Icon(
                                Icons.cleaning_services_outlined,
                                size: 16,
                              ),
                              onPressed: () => _prune(r),
                            ),
                            IconButton(
                              tooltip: 'Edit remote',
                              icon: const Icon(Icons.edit_outlined, size: 16),
                              onPressed: () => _addOrEdit(existing: r),
                            ),
                            IconButton(
                              tooltip: 'Remove remote',
                              icon: const Icon(
                                Icons.delete_outline,
                                size: 16,
                              ),
                              onPressed: () => _remove(r),
                            ),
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
