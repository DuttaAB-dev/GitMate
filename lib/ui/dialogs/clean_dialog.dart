import 'package:material_ui/material_ui.dart';
import 'package:smart_vcs_kit/smart_vcs_kit.dart';

import '../../services/git_service_advanced.dart';
import '../../state/git_controller.dart';

/// Dry-run preview dialog for `git clean` with directory/ignored toggles
/// and per-file [StageCheckbox] selection.
class CleanDialog extends StatefulWidget {
  const CleanDialog({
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
      builder: (_) => CleanDialog(controller: controller, tab: tab),
    );
  }

  @override
  State<CleanDialog> createState() => _CleanDialogState();
}

class _CleanDialogState extends State<CleanDialog> {
  bool _includeDirs = true;
  bool _includeIgnored = false;
  bool _loading = true;
  bool _running = false;
  List<String> _preview = const [];
  final Set<String> _selected = {};
  String? _error;

  @override
  void initState() {
    super.initState();
    _refreshPreview();
  }

  Future<void> _refreshPreview() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final list = await widget.controller.gitService.cleanPreview(
        widget.tab.repoRoot,
        dirs: _includeDirs,
        ignored: _includeIgnored,
      );
      if (mounted) {
        setState(() {
          _preview = list;
          _selected
            ..clear()
            ..addAll(list);
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _runClean() async {
    if (_selected.isEmpty) return;
    final ok = await showAppConfirmDialog(
      context,
      title: 'Delete ${_selected.length} item(s)?',
      message:
          'These untracked files/directories will be permanently removed '
          'and cannot be recovered via Git:\n\n'
          '${_selected.take(10).map((s) => '• $s').join('\n')}'
          '${_selected.length > 10 ? '\n… and ${_selected.length - 10} more' : ''}',
      confirmLabel: 'Delete Permanently',
      destructive: true,
    );
    if (!ok || !mounted) return;
    setState(() {
      _running = true;
      _error = null;
    });
    try {
      await widget.controller.runCommand(
        widget.tab,
        () => widget.controller.gitService.clean(
          widget.tab.repoRoot,
          dirs: _includeDirs,
          ignored: _includeIgnored,
          paths: _selected.toList(),
        ),
      );
      if (mounted) {
        Navigator.pop(context);
        DesktopUtils.showToast(
          context,
          'Removed ${_selected.length} untracked item(s).',
        );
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
        _preview.isNotEmpty && _selected.length == _preview.length;
    final headerValue = _selected.isEmpty
        ? false
        : (allSelected ? true : null);

    return AppDialog(
      title: 'Clean Untracked Files',
      subtitle: widget.tab.repoRoot,
      icon: Icons.cleaning_services_outlined,
      width: 580,
      height: 500,
      scrollable: false,
      busy: _loading || _running,
      actions: [
        TextButton(
          onPressed: _running ? null : () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        AppDestructiveButton(
          label: 'Clean ${_selected.length} Item(s)',
          onPressed: _running || _selected.isEmpty ? null : _runClean,
        ),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppSettingsGroup(
            children: [
              AppCheckRow(
                title: 'Include untracked directories (-d)',
                value: _includeDirs,
                onChanged: (v) {
                  setState(() => _includeDirs = v);
                  _refreshPreview();
                },
              ),
              AppCheckRow(
                title: 'Include ignored files (-x)',
                value: _includeIgnored,
                onChanged: (v) {
                  setState(() => _includeIgnored = v);
                  _refreshPreview();
                },
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (_error != null) ...[
            AppInlineMessage(_error!),
            const SizedBox(height: 8),
          ],
          Row(
            children: [
              StageCheckbox(
                value: headerValue,
                onChanged: _preview.isEmpty
                    ? null
                    : (_) {
                        setState(() {
                          if (allSelected) {
                            _selected.clear();
                          } else {
                            _selected.addAll(_preview);
                          }
                        });
                      },
              ),
              const SizedBox(width: 6),
              Text(
                'Would remove (${_preview.length})',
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
              child: _preview.isEmpty && !_loading
                  ? Center(
                      child: Text(
                        'Working tree is clean — nothing to remove.',
                        style: TextStyle(
                          fontSize: 12.5,
                          color: theme.textTheme.bodySmall?.color,
                        ),
                      ),
                    )
                  : ListView.builder(
                      itemCount: _preview.length,
                      itemBuilder: (context, i) {
                        final path = _preview[i];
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
      ),
    );
  }
}
