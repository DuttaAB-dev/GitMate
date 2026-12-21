import 'package:material_ui/material_ui.dart';
import 'package:smart_vcs_kit/smart_vcs_kit.dart';

import '../../models/git_models.dart';
import '../../services/git_exception.dart';
import '../../services/git_service_advanced.dart';
import '../../state/git_controller.dart';
import 'conflict_resolver_dialog.dart';

/// Simple rebase dialog (pick target ref, optional `--autostash`).
class RebaseDialog extends StatefulWidget {
  const RebaseDialog({
    super.key,
    required this.controller,
    required this.tab,
    this.initialOnto,
  });

  final GitController controller;
  final RepoTabState tab;
  final String? initialOnto;

  static Future<bool> show(
    BuildContext context, {
    required GitController controller,
    required RepoTabState tab,
    String? initialOnto,
  }) async {
    final res = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => RebaseDialog(
        controller: controller,
        tab: tab,
        initialOnto: initialOnto,
      ),
    );
    return res ?? false;
  }

  @override
  State<RebaseDialog> createState() => _RebaseDialogState();
}

class _RebaseDialogState extends State<RebaseDialog> {
  late final List<GitRef> _refs =
      widget.tab.refs.where((r) => !r.isHead).toList();
  late String _onto = widget.initialOnto ??
      (_refs.isNotEmpty ? _refs.first.shortName : '');
  late bool _autostash = widget.controller.autostash;
  bool _running = false;
  String? _error;

  Future<void> _runRebase() async {
    if (_onto.isEmpty) return;
    setState(() {
      _running = true;
      _error = null;
    });
    try {
      await widget.controller.gitService.rebase(
        widget.tab.repoRoot,
        _onto,
        autostash: _autostash,
      );
      await widget.controller.refreshTab(widget.tab);
      if (!mounted) return;
      Navigator.pop(context, true);
      DesktopUtils.showToast(context, 'Rebased onto $_onto.');
    } on GitException catch (e) {
      await widget.controller.refreshTab(widget.tab);
      if (!mounted) return;
      if (widget.tab.files.any((f) => f.isConflicted) &&
          widget.controller.autoOpenConflictResolver) {
        final nav = Navigator.of(context);
        nav.pop(true);
        showConflictResolver(
          nav.context,
          controller: widget.controller,
          tab: widget.tab,
        );
        return;
      }
      setState(() => _error = e.message);
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _running = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AppDialog(
      title: 'Rebase Branch',
      subtitle:
          'Replay ${widget.tab.branchStatus.displayBranch} onto another ref',
      icon: Icons.linear_scale,
      width: 520,
      busy: _running,
      dismissible: !_running,
      actions: [
        TextButton(
          onPressed: _running ? null : () => Navigator.pop(context, false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _running || _onto.isEmpty ? null : _runRebase,
          child: const Text('Rebase'),
        ),
      ],
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppDropdown<String>(
            value: _onto,
            labelText: 'Onto ref',
            dense: true,
            items: [
              if (_onto.isNotEmpty && !_refs.any((r) => r.shortName == _onto))
                AppDropdownItem(_onto, _onto),
              for (final r in _refs)
                AppDropdownItem(r.shortName, r.shortName),
            ],
            onChanged: (v) => setState(() => _onto = v),
          ),
          const SizedBox(height: 12),
          AppSettingsGroup(
            children: [
              AppCheckRow(
                title: 'Autostash local changes (--autostash)',
                subtitle: 'Stashes uncommitted edits before rebasing and reapplies afterward.',
                value: _autostash,
                onChanged: (v) => setState(() => _autostash = v),
              ),
            ],
          ),
          if (_error != null) ...[
            const SizedBox(height: 12),
            AppInlineMessage(_error!),
          ],
        ],
      ),
    );
  }
}

/// Interactive rebase editor with drag-to-reorder commits, action dropdowns
/// (pick/reword/edit/squash/fixup/drop), and inline reword message editing.
class InteractiveRebaseDialog extends StatefulWidget {
  const InteractiveRebaseDialog({
    super.key,
    required this.controller,
    required this.tab,
    required this.baseSha,
  });

  final GitController controller;
  final RepoTabState tab;
  final String baseSha;

  static Future<bool> show(
    BuildContext context, {
    required GitController controller,
    required RepoTabState tab,
    required String baseSha,
  }) async {
    final res = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => InteractiveRebaseDialog(
        controller: controller,
        tab: tab,
        baseSha: baseSha,
      ),
    );
    return res ?? false;
  }

  @override
  State<InteractiveRebaseDialog> createState() =>
      _InteractiveRebaseDialogState();
}

class _EditableTodo {
  _EditableTodo({
    required this.sha,
    required this.subject,
    required String fullMessage,
  }) : action = RebaseTodoAction.pick,
       messageCtrl = TextEditingController(text: fullMessage);

  final String sha;
  final String subject;
  RebaseTodoAction action;
  final TextEditingController messageCtrl;
}

class _InteractiveRebaseDialogState extends State<InteractiveRebaseDialog> {
  final List<_EditableTodo> _items = [];
  bool _loading = true;
  bool _running = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadCommits();
  }

  @override
  void dispose() {
    for (final item in _items) {
      item.messageCtrl.dispose();
    }
    super.dispose();
  }

  Future<void> _loadCommits() async {
    try {
      final commits = await widget.controller.gitService.log(
        widget.tab.repoRoot,
        refs: ['${widget.baseSha}..HEAD'],
        maxCount: 200,
      );
      if (!mounted) return;
      // Git interactive rebase lists commits oldest -> newest.
      final ordered = commits.reversed.toList();
      setState(() {
        _items
          ..clear()
          ..addAll([
            for (final c in ordered)
              _EditableTodo(
                sha: c.sha,
                subject: c.subject,
                fullMessage: c.body.trim().isEmpty
                    ? c.subject
                    : '${c.subject}\n\n${c.body.trim()}',
              ),
          ]);
        _loading = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = e.toString();
          _loading = false;
        });
      }
    }
  }

  Future<void> _start() async {
    if (_items.isEmpty) return;
    setState(() {
      _running = true;
      _error = null;
    });
    final todo = [
      for (final item in _items)
        RebaseTodoItem(
          action: item.action,
          sha: item.sha,
          subject: item.subject,
          newMessage: item.action == RebaseTodoAction.reword
              ? item.messageCtrl.text.trim()
              : null,
        ),
    ];
    try {
      await widget.controller.gitService.interactiveRebase(
        widget.tab.repoRoot,
        widget.baseSha,
        todo,
      );
      await widget.controller.refreshTab(widget.tab);
      if (!mounted) return;
      Navigator.pop(context, true);
      DesktopUtils.showToast(context, 'Interactive rebase complete.');
    } on GitException catch (e) {
      await widget.controller.refreshTab(widget.tab);
      if (!mounted) return;
      if (widget.tab.files.any((f) => f.isConflicted) &&
          widget.controller.autoOpenConflictResolver) {
        final nav = Navigator.of(context);
        nav.pop(true);
        showConflictResolver(
          nav.context,
          controller: widget.controller,
          tab: widget.tab,
        );
        return;
      }
      setState(() => _error = e.message);
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _running = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final shortBase = widget.baseSha.length > 7
        ? widget.baseSha.substring(0, 7)
        : widget.baseSha;
    return AppDialog(
      title: 'Interactive Rebase',
      subtitle: 'Rebase ${_items.length} commit(s) onto $shortBase (oldest first)',
      icon: Icons.reorder,
      width: 760,
      height: 580,
      scrollable: false,
      busy: _loading || _running,
      dismissible: !_running,
      actions: [
        TextButton(
          onPressed: _running ? null : () => Navigator.pop(context, false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _running || _items.isEmpty ? null : _start,
          child: const Text('Start Rebase'),
        ),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_error != null) ...[
            AppInlineMessage(_error!),
            const SizedBox(height: 8),
          ],
          const AppInlineMessage(
            'Drag rows to reorder commits. Choose squash/fixup to fold into '
            'the commit above, reword to edit the message, or drop to omit.',
            kind: AppMessageKind.info,
          ),
          const SizedBox(height: 8),
          Expanded(
            child: _items.isEmpty && !_loading
                ? Center(
                    child: Text(
                      'No commits found between $shortBase and HEAD.',
                      style: TextStyle(color: theme.textTheme.bodySmall?.color),
                    ),
                  )
                : ReorderableListView.builder(
                    itemCount: _items.length,
                    onReorderItem: (oldIndex, newIndex) {
                      setState(() {
                        final item = _items.removeAt(oldIndex);
                        _items.insert(newIndex, item);
                      });
                    },
                    itemBuilder: (context, i) {
                      final item = _items[i];
                      final shortSha = item.sha.length > 7
                          ? item.sha.substring(0, 7)
                          : item.sha;
                      return Container(
                        key: ValueKey(item.sha),
                        margin: const EdgeInsets.only(bottom: 6),
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: theme.cardColor,
                          border: Border.all(color: theme.dividerColor),
                          borderRadius: BorderRadius.circular(AppRadii.control),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Row(
                              children: [
                                ReorderableDragStartListener(
                                  index: i,
                                  child: const Icon(
                                    Icons.drag_indicator,
                                    size: 18,
                                  ),
                                ),
                                const SizedBox(width: 6),
                                SizedBox(
                                  width: 118,
                                  child: AppDropdown<RebaseTodoAction>(
                                    value: item.action,
                                    dense: true,
                                    items: [
                                      for (final a in RebaseTodoAction.values)
                                        AppDropdownItem(a, a.name),
                                    ],
                                    onChanged: (a) =>
                                        setState(() => item.action = a),
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Text(
                                  shortSha,
                                  style: AppTheme.monoStyle(
                                    fontSize: 11.5,
                                    color: theme.colorScheme.primary,
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    item.subject,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      decoration:
                                          item.action == RebaseTodoAction.drop
                                          ? TextDecoration.lineThrough
                                          : null,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            if (item.action == RebaseTodoAction.reword) ...[
                              const SizedBox(height: 8),
                              TextField(
                                controller: item.messageCtrl,
                                maxLines: 3,
                                minLines: 2,
                                style: const TextStyle(fontSize: 12),
                                decoration: const InputDecoration(
                                  labelText: 'New commit message',
                                  isDense: true,
                                ),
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
