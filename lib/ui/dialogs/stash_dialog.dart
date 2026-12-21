import 'package:material_ui/material_ui.dart';
import 'package:smart_vcs_kit/smart_vcs_kit.dart';

import '../../services/git_service_advanced.dart';
import '../../state/git_controller.dart';

/// Creates a new stash with optional message, untracked/keep-index/staged
/// flags, and [StageCheckbox] selection for stashing only specific files.
class StashDialog extends StatefulWidget {
  const StashDialog({
    super.key,
    required this.controller,
    required this.tab,
  });

  final GitController controller;
  final RepoTabState tab;

  static Future<bool> show(
    BuildContext context, {
    required GitController controller,
    required RepoTabState tab,
  }) async {
    final res = await showDialog<bool>(
      context: context,
      builder: (_) => StashDialog(controller: controller, tab: tab),
    );
    return res ?? false;
  }

  @override
  State<StashDialog> createState() => _StashDialogState();
}

class _StashDialogState extends State<StashDialog> {
  final _msgCtrl = TextEditingController();
  bool _includeUntracked = true;
  bool _keepIndex = false;
  bool _stagedOnly = false;
  bool _running = false;
  String? _error;

  late final List<String> _dirtyPaths = [
    for (final f in widget.tab.files)
      if (!f.isIgnored) f.path,
  ];
  late final Set<String> _selected = Set<String>.from(
    widget.tab.selectedPaths.isNotEmpty
        ? widget.tab.selectedPaths.where(_dirtyPaths.contains)
        : _dirtyPaths,
  );

  @override
  void dispose() {
    _msgCtrl.dispose();
    super.dispose();
  }

  Future<void> _stash() async {
    setState(() {
      _running = true;
      _error = null;
    });
    final allSelected =
        _dirtyPaths.isNotEmpty && _selected.length == _dirtyPaths.length;
    try {
      await widget.controller.runCommand(
        widget.tab,
        () => widget.controller.gitService.stashPush(
          widget.tab.repoRoot,
          message: _msgCtrl.text.trim().isEmpty ? null : _msgCtrl.text.trim(),
          includeUntracked: _includeUntracked,
          keepIndex: _keepIndex,
          staged: _stagedOnly,
          paths: _stagedOnly || allSelected ? const [] : _selected.toList(),
        ),
      );
      if (mounted) {
        Navigator.pop(context, true);
        DesktopUtils.showToast(context, 'Changes stashed.');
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
    final allSelected =
        _dirtyPaths.isNotEmpty && _selected.length == _dirtyPaths.length;
    final headerVal = _selected.isEmpty ? false : (allSelected ? true : null);

    return AppDialog(
      title: 'Stash Changes',
      subtitle: widget.tab.name,
      icon: Icons.inventory_2_outlined,
      width: 540,
      height: 500,
      scrollable: false,
      busy: _running,
      actions: [
        TextButton(
          onPressed: _running ? null : () => Navigator.pop(context, false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _running || (!_stagedOnly && _selected.isEmpty)
              ? null
              : _stash,
          child: const Text('Stash'),
        ),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: _msgCtrl,
            autofocus: true,
            style: const TextStyle(fontSize: 13),
            decoration: const InputDecoration(
              labelText: 'Stash message (optional)',
              hintText: 'WIP: description',
            ),
            onSubmitted: (_) => _stash(),
          ),
          const SizedBox(height: 10),
          AppSettingsGroup(
            children: [
              AppCheckRow(
                title: 'Include untracked files (-u)',
                value: _includeUntracked,
                onChanged: (v) => setState(() => _includeUntracked = v),
              ),
              AppCheckRow(
                title: 'Keep staged changes in index (--keep-index)',
                value: _keepIndex,
                onChanged: (v) => setState(() => _keepIndex = v),
              ),
              AppCheckRow(
                title: 'Stash only staged changes (--staged)',
                value: _stagedOnly,
                onChanged: (v) => setState(() => _stagedOnly = v),
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (!_stagedOnly) ...[
            Row(
              children: [
                StageCheckbox(
                  value: headerVal,
                  onChanged: _dirtyPaths.isEmpty
                      ? null
                      : (_) {
                          setState(() {
                            if (allSelected) {
                              _selected.clear();
                            } else {
                              _selected.addAll(_dirtyPaths);
                            }
                          });
                        },
                ),
                const SizedBox(width: 6),
                Text(
                  'Selected files (${_selected.length}/${_dirtyPaths.length})',
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Expanded(
              child: Container(
                decoration: BoxDecoration(
                  border: Border.all(color: theme.dividerColor),
                  borderRadius: BorderRadius.circular(AppRadii.control),
                ),
                child: ListView.builder(
                  itemCount: _dirtyPaths.length,
                  itemBuilder: (context, i) {
                    final path = _dirtyPaths[i];
                    final checked = _selected.contains(path);
                    return InkWell(
                      onTap: () {
                        setState(() {
                          if (!checked) {
                            _selected.add(path);
                          } else {
                            _selected.remove(path);
                          }
                        });
                      },
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3,
                        ),
                        child: Row(
                          children: [
                            StageCheckbox(
                              value: checked,
                              onChanged: (v) {
                                setState(() {
                                  if (v) {
                                    _selected.add(path);
                                  } else {
                                    _selected.remove(path);
                                  }
                                });
                              },
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                path,
                                overflow: TextOverflow.ellipsis,
                                style: AppTheme.monoStyle(fontSize: 12),
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
          ],
          if (_error != null) ...[
            const SizedBox(height: 8),
            AppInlineMessage(_error!),
          ],
        ],
      ),
    );
  }
}
