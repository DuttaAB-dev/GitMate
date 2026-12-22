import 'package:material_ui/material_ui.dart';
import 'package:smart_vcs_kit/smart_vcs_kit.dart';

import '../../models/git_models.dart';
import '../../state/git_controller.dart';

/// Dialog for creating lightweight/annotated/signed tags, pushing, and deleting.
class TagsDialog extends StatefulWidget {
  const TagsDialog({
    super.key,
    required this.controller,
    required this.tab,
    this.targetSha,
  });

  final GitController controller;
  final RepoTabState tab;
  final String? targetSha;

  static Future<void> show(
    BuildContext context, {
    required GitController controller,
    required RepoTabState tab,
    String? targetSha,
  }) {
    return showDialog<void>(
      context: context,
      builder: (_) => TagsDialog(
        controller: controller,
        tab: tab,
        targetSha: targetSha,
      ),
    );
  }

  @override
  State<TagsDialog> createState() => _TagsDialogState();
}

class _TagsDialogState extends State<TagsDialog> {
  final _nameCtrl = TextEditingController();
  final _msgCtrl = TextEditingController();
  late final TextEditingController _shaCtrl = TextEditingController(
    text: widget.targetSha ?? '',
  );
  bool _sign = false;
  bool _running = false;
  String? _error;

  @override
  void dispose() {
    _nameCtrl.dispose();
    _msgCtrl.dispose();
    _shaCtrl.dispose();
    super.dispose();
  }

  Future<void> _createTag() async {
    final name = _nameCtrl.text.trim();
    if (name.isEmpty) {
      setState(() => _error = 'Tag name is required.');
      return;
    }
    if (_sign && _msgCtrl.text.trim().isEmpty) {
      setState(() => _error = 'Signed tags require an annotation message.');
      return;
    }
    setState(() {
      _running = true;
      _error = null;
    });
    try {
      await widget.controller.runCommand(
        widget.tab,
        () => widget.controller.gitService.createTag(
          widget.tab.repoRoot,
          name,
          sha: _shaCtrl.text.trim().isEmpty ? null : _shaCtrl.text.trim(),
          message: _msgCtrl.text.trim().isEmpty ? null : _msgCtrl.text.trim(),
          sign: _sign,
        ),
      );
      _nameCtrl.clear();
      _msgCtrl.clear();
      if (mounted) {
        setState(() {});
        DesktopUtils.showToast(context, 'Created tag $name.');
      }
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _running = false);
    }
  }

  Future<void> _pushTag(String name) async {
    try {
      final remotes = await widget.controller.gitService.remotes(
        widget.tab.repoRoot,
      );
      final remote = remotes.isNotEmpty ? remotes.first.name : 'origin';
      await widget.controller.gitService.pushTag(
        widget.tab.repoRoot,
        remote,
        name,
      );
      if (mounted) DesktopUtils.showToast(context, 'Pushed tag $name to $remote.');
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    }
  }

  Future<void> _deleteLocal(String name) async {
    final ok = await showAppConfirmDialog(
      context,
      title: 'Delete tag "$name"?',
      message: 'Deletes the local tag "$name".',
      confirmLabel: 'Delete',
      destructive: true,
    );
    if (!ok) return;
    try {
      await widget.controller.runCommand(
        widget.tab,
        () => widget.controller.gitService.deleteTag(widget.tab.repoRoot, name),
      );
      if (mounted) setState(() {});
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    }
  }

  Future<void> _deleteRemote(String name) async {
    final ok = await showAppConfirmDialog(
      context,
      title: 'Delete remote tag "$name"?',
      message: 'Deletes "$name" from the remote repository.',
      confirmLabel: 'Delete Remote Tag',
      destructive: true,
    );
    if (!ok) return;
    try {
      final remotes = await widget.controller.gitService.remotes(
        widget.tab.repoRoot,
      );
      final remote = remotes.isNotEmpty ? remotes.first.name : 'origin';
      await widget.controller.gitService.deleteRemoteTag(
        widget.tab.repoRoot,
        remote,
        name,
      );
      if (mounted) {
        DesktopUtils.showToast(context, 'Deleted remote tag $name from $remote.');
      }
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tags = widget.tab.refs
        .where((r) => r.kind == GitRefKind.tag)
        .toList();

    return AppDialog(
      title: 'Tags',
      subtitle: widget.tab.name,
      icon: Icons.local_offer_outlined,
      width: 600,
      height: 540,
      scrollable: false,
      busy: _running,
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Close'),
        ),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppSettingsGroup(
            title: 'Create Tag',
            children: [
              Padding(
                padding: const EdgeInsets.all(10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _nameCtrl,
                            autofocus: true,
                            style: AppTheme.monoStyle(fontSize: 12.5),
                            decoration: const InputDecoration(
                              labelText: 'Tag name (e.g. v1.2.0)',
                              isDense: true,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        SizedBox(
                          width: 140,
                          child: TextField(
                            controller: _shaCtrl,
                            style: AppTheme.monoStyle(fontSize: 12),
                            decoration: const InputDecoration(
                              labelText: 'Commit (HEAD)',
                              isDense: true,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: _msgCtrl,
                      onChanged: (_) => setState(() {}),
                      style: const TextStyle(fontSize: 12.5),
                      decoration: InputDecoration(
                        labelText: _sign
                            ? 'Annotation message (required for signed tag)'
                            : 'Annotation message (blank = lightweight)',
                        isDense: true,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        Checkbox(
                          value: _sign,
                          onChanged: (v) => setState(() => _sign = v ?? false),
                        ),
                        const Text(
                          'Sign tag (-s)',
                          style: TextStyle(fontSize: 12.5),
                        ),
                        if (_sign && _msgCtrl.text.trim().isEmpty) ...[
                          const SizedBox(width: 8),
                          Text(
                            'Message required',
                            style: TextStyle(
                              fontSize: 11.5,
                              color: Theme.of(context).colorScheme.error,
                            ),
                          ),
                        ],
                        const Spacer(),
                        FilledButton.icon(
                          icon: const Icon(Icons.add, size: 15),
                          label: const Text('Create Tag'),
                          onPressed: _running ||
                                  (_sign && _msgCtrl.text.trim().isEmpty)
                              ? null
                              : _createTag,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (_error != null) ...[
            const SizedBox(height: 8),
            AppInlineMessage(_error!),
          ],
          const SizedBox(height: 10),
          Text(
            'Existing Tags (${tags.length})',
            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 4),
          Expanded(
            child: Container(
              decoration: BoxDecoration(
                border: Border.all(color: theme.dividerColor),
                borderRadius: BorderRadius.circular(AppRadii.control),
              ),
              child: tags.isEmpty
                  ? Center(
                      child: Text(
                        'No tags yet.',
                        style: TextStyle(color: theme.textTheme.bodySmall?.color),
                      ),
                    )
                  : ListView.separated(
                      itemCount: tags.length,
                      separatorBuilder: (_, _) =>
                          Divider(height: 1, color: theme.dividerColor),
                      itemBuilder: (context, i) {
                        final t = tags[i];
                        return ListTile(
                          dense: true,
                          leading: const Icon(
                            Icons.local_offer_outlined,
                            size: 16,
                            color: Color(0xFFD29922),
                          ),
                          title: Text(
                            t.shortName,
                            style: AppTheme.monoStyle(fontSize: 12),
                          ),
                          subtitle: Text(
                            t.sha.length > 7 ? t.sha.substring(0, 7) : t.sha,
                            style: AppTheme.monoStyle(fontSize: 10.5),
                          ),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              IconButton(
                                tooltip: 'Push tag',
                                icon: const Icon(
                                  Icons.upload_outlined,
                                  size: 16,
                                ),
                                onPressed: () => _pushTag(t.shortName),
                              ),
                              IconButton(
                                tooltip: 'Delete remote tag',
                                icon: const Icon(
                                  Icons.cloud_off_outlined,
                                  size: 16,
                                ),
                                onPressed: () => _deleteRemote(t.shortName),
                              ),
                              IconButton(
                                tooltip: 'Delete local tag',
                                icon: const Icon(
                                  Icons.delete_outline,
                                  size: 16,
                                ),
                                onPressed: () => _deleteLocal(t.shortName),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
            ),
          ),
        ],
      ),
    );
  }
}
