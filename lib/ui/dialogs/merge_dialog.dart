import 'package:material_ui/material_ui.dart';
import 'package:smart_vcs_kit/smart_vcs_kit.dart';

import '../../models/git_models.dart';
import '../../services/git_exception.dart';
import '../../services/git_service_advanced.dart';
import '../../state/git_controller.dart';
import 'conflict_resolver_dialog.dart';

/// Dialog for merging a branch/tag/commit into HEAD with strategy options
/// and a live preview of incoming commits (`HEAD..<ref>`).
class MergeDialog extends StatefulWidget {
  const MergeDialog({
    super.key,
    required this.controller,
    required this.tab,
    this.initialRef,
  });

  final GitController controller;
  final RepoTabState tab;
  final String? initialRef;

  static Future<bool> show(
    BuildContext context, {
    required GitController controller,
    required RepoTabState tab,
    String? initialRef,
  }) async {
    final res = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => MergeDialog(
        controller: controller,
        tab: tab,
        initialRef: initialRef,
      ),
    );
    return res ?? false;
  }

  @override
  State<MergeDialog> createState() => _MergeDialogState();
}

enum _MergeStrategy {
  defaultFf(
    'Default (fast-forward if possible)',
    'Fast-forwards when possible, otherwise creates a merge commit.',
  ),
  noFf(
    'No fast-forward (--no-ff)',
    'Always creates a merge commit even if a fast-forward is possible.',
  ),
  ffOnly(
    'Fast-forward only (--ff-only)',
    'Refuses the merge unless HEAD can be fast-forwarded.',
  ),
  squash(
    'Squash (--squash)',
    'Combines all incoming commits into staged changes without committing.',
  );

  const _MergeStrategy(this.label, this.description);
  final String label;
  final String description;
}

class _MergeDialogState extends State<MergeDialog> {
  late final List<GitRef> _availableRefs = widget.tab.refs
      .where((r) => !r.isHead)
      .toList();
  late String _selectedRef = _pickInitialRef();
  _MergeStrategy _strategy = _MergeStrategy.defaultFf;
  bool _commitImmediately = true;
  final TextEditingController _messageCtrl = TextEditingController();
  final TextEditingController _searchCtrl = TextEditingController();

  List<GitCommit> _incoming = const [];
  bool _loadingPreview = false;
  bool _running = false;
  String? _output;
  String? _error;

  String _pickInitialRef() {
    if (widget.initialRef != null && widget.initialRef!.isNotEmpty) {
      return widget.initialRef!;
    }
    return _availableRefs.isNotEmpty ? _availableRefs.first.shortName : '';
  }

  @override
  void initState() {
    super.initState();
    _loadIncomingPreview();
  }

  @override
  void dispose() {
    _messageCtrl.dispose();
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadIncomingPreview() async {
    final target = _selectedRef.trim();
    if (target.isEmpty) {
      setState(() => _incoming = const []);
      return;
    }
    setState(() => _loadingPreview = true);
    try {
      final commits = await widget.controller.gitService.log(
        widget.tab.repoRoot,
        refs: ['HEAD..$target'],
        maxCount: 100,
      );
      if (mounted && _selectedRef == target) {
        setState(() => _incoming = commits);
      }
    } catch (_) {
      if (mounted) setState(() => _incoming = const []);
    } finally {
      if (mounted) setState(() => _loadingPreview = false);
    }
  }

  void _openResolver() {
    final nav = Navigator.of(context);
    nav.pop(true);
    showConflictResolver(
      nav.context,
      controller: widget.controller,
      tab: widget.tab,
    );
  }

  Future<void> _runMerge() async {
    final target = _selectedRef.trim();
    if (target.isEmpty) {
      setState(() => _error = 'Please select a branch, tag, or ref to merge.');
      return;
    }
    setState(() {
      _running = true;
      _error = null;
      _output = null;
    });
    try {
      final res = await widget.controller.gitService.merge(
        widget.tab.repoRoot,
        target,
        noFf: _strategy == _MergeStrategy.noFf,
        ffOnly: _strategy == _MergeStrategy.ffOnly,
        squash: _strategy == _MergeStrategy.squash,
        noCommit: _strategy != _MergeStrategy.squash && !_commitImmediately,
        message: _messageCtrl.text.trim().isEmpty
            ? null
            : _messageCtrl.text.trim(),
      );
      await widget.controller.refreshTab(widget.tab);
      if (!mounted) return;
      final out = '${res.stdout}\n${res.stderr}'.trim();
      setState(() => _output = out.isEmpty ? 'Merge complete.' : out);
      if (widget.tab.files.any((f) => f.isConflicted)) {
        if (widget.controller.autoOpenConflictResolver) {
          _openResolver();
          return;
        }
      } else {
        Navigator.pop(context, true);
        DesktopUtils.showToast(
          context,
          'Merged $target into ${widget.tab.branchStatus.displayBranch}.',
        );
      }
    } on GitException catch (e) {
      await widget.controller.refreshTab(widget.tab);
      if (!mounted) return;
      if (e.kind == GitErrorKind.mergeConflict ||
          widget.tab.files.any((f) => f.isConflicted)) {
        if (widget.controller.autoOpenConflictResolver) {
          _openResolver();
          return;
        }
        setState(() {
          _error =
              'Merge produced conflicts. Open the Conflict Resolver to '
              'resolve them.';
        });
      } else {
        setState(() => _error = e.message);
      }
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _running = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final blocked = widget.tab.files.any((f) => f.isConflicted);
    final q = _searchCtrl.text.trim().toLowerCase();
    final filteredRefs = _availableRefs
        .where((r) => q.isEmpty || r.shortName.toLowerCase().contains(q))
        .toList();

    return AppDialog(
      title: 'Merge Branch / Ref',
      subtitle:
          'Merge into current branch: ${widget.tab.branchStatus.displayBranch}',
      icon: Icons.call_merge,
      width: 660,
      scrollable: true,
      busy: _running,
      dismissible: !_running,
      actions: [
        if (blocked)
          OutlinedButton(
            onPressed: _running ? null : _openResolver,
            child: const Text('Resolve Conflicts…'),
          ),
        const Spacer(),
        TextButton(
          onPressed: _running ? null : () => Navigator.pop(context, false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _running || blocked || _selectedRef.isEmpty
              ? null
              : _runMerge,
          child: const Text('Merge'),
        ),
      ],
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (blocked) ...[
            const AppInlineMessage(
              'Unresolved conflicts already exist. Resolve or abort the '
              'current operation before starting a new merge.',
              kind: AppMessageKind.error,
            ),
            const SizedBox(height: 10),
          ],
          Row(
            children: [
              Expanded(
                child: AppDropdown<String>(
                  value: _selectedRef.isEmpty && filteredRefs.isNotEmpty
                      ? filteredRefs.first.shortName
                      : _selectedRef,
                  labelText: 'Branch / Tag / Ref to merge from',
                  dense: true,
                  items: [
                    if (_selectedRef.isNotEmpty &&
                        !filteredRefs.any((r) => r.shortName == _selectedRef))
                      AppDropdownItem(_selectedRef, _selectedRef),
                    for (final r in filteredRefs)
                      AppDropdownItem(
                        r.shortName,
                        '${r.shortName} (${r.kind == GitRefKind.localBranch
                            ? 'local'
                            : r.kind == GitRefKind.remoteBranch
                            ? 'remote'
                            : 'tag'})',
                      ),
                  ],
                  onChanged: (v) {
                    setState(() => _selectedRef = v);
                    _loadIncomingPreview();
                  },
                ),
              ),
              const SizedBox(width: 10),
              SizedBox(
                width: 180,
                child: TextField(
                  controller: _searchCtrl,
                  style: const TextStyle(fontSize: 12.5),
                  decoration: InputDecoration(
                    fillColor: Theme.of(context).scaffoldBackgroundColor,
                    labelText: 'Filter refs',
                    prefixIcon: Icon(Icons.search, size: 16),
                    isDense: true,
                  ),
                  onChanged: (_) => setState(() {}),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          AppSettingsGroup(
            title: 'Merge strategy',
            children: [
              for (final s in _MergeStrategy.values)
                AppRadioRow(
                  title: s.label,
                  subtitle: s.description,
                  selected: _strategy == s,
                  onSelected: () => setState(() => _strategy = s),
                ),
              if (_strategy != _MergeStrategy.squash)
                AppCheckRow(
                  title: 'Commit immediately',
                  subtitle: 'Uncheck to pass --no-commit and review first.',
                  value: _commitImmediately,
                  onChanged: (v) => setState(() => _commitImmediately = v),
                ),
            ],
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _messageCtrl,
            style: const TextStyle(fontSize: 12.5),
            decoration: const InputDecoration(
              labelText: 'Custom merge commit message (optional)',
              isDense: true,
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Text(
                _loadingPreview
                    ? 'Checking incoming commits…'
                    : 'Incoming commits (${_incoming.length}${_incoming.length == 100 ? '+' : ''})',
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          SizedBox(
            height: 150,
            child: Container(
              decoration: BoxDecoration(
                border: Border.all(color: theme.dividerColor),
                borderRadius: BorderRadius.circular(AppRadii.control),
              ),
              child: _incoming.isEmpty
                  ? Center(
                      child: Text(
                        _loadingPreview
                            ? 'Loading…'
                            : 'No incoming commits (already up to date).',
                        style: TextStyle(
                          fontSize: 12,
                          color: theme.textTheme.bodySmall?.color,
                        ),
                      ),
                    )
                  : ListView.builder(
                      itemCount: _incoming.length,
                      itemBuilder: (context, i) {
                        final c = _incoming[i];
                        return Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          child: Row(
                            children: [
                              Text(
                                c.shortSha,
                                style: AppTheme.monoStyle(
                                  fontSize: 11,
                                  color: theme.colorScheme.primary,
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  c.subject,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontSize: 12),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Text(
                                c.authorName,
                                style: TextStyle(
                                  fontSize: 11,
                                  color: theme.textTheme.bodySmall?.color,
                                ),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
            ),
          ),
          if (_error != null) ...[
            const SizedBox(height: 8),
            AppInlineMessage(_error!),
          ],
          if (_output != null) ...[
            const SizedBox(height: 8),
            AppInlineMessage(_output!, kind: AppMessageKind.info),
          ],
        ],
      ),
    );
  }
}
