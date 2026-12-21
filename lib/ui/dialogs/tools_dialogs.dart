import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:material_ui/material_ui.dart';
import 'package:smart_vcs_kit/smart_vcs_kit.dart';

import '../../services/git_service_advanced.dart';
import '../../state/git_controller.dart';

/// Full-text search across tracked files via `git grep`.
class GrepDialog extends StatefulWidget {
  const GrepDialog({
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
  }) => showDialog<void>(
    context: context,
    builder: (_) => GrepDialog(controller: controller, tab: tab),
  );

  @override
  State<GrepDialog> createState() => _GrepDialogState();
}

class _GrepDialogState extends State<GrepDialog> {
  final _queryCtrl = TextEditingController();
  bool _ignoreCase = true;
  bool _regex = false;
  bool _searching = false;
  List<GitGrepMatch> _matches = const [];
  String? _error;

  @override
  void dispose() {
    _queryCtrl.dispose();
    super.dispose();
  }

  Future<void> _search() async {
    final q = _queryCtrl.text.trim();
    if (q.isEmpty) return;
    setState(() {
      _searching = true;
      _error = null;
    });
    try {
      final hits = await widget.controller.gitService.grep(
        widget.tab.repoRoot,
        q,
        ignoreCase: _ignoreCase,
        regex: _regex,
      );
      if (mounted) setState(() => _matches = hits);
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _searching = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AppDialog(
      title: 'Search in Repository (git grep)',
      subtitle: widget.tab.name,
      icon: Icons.manage_search,
      width: 720,
      height: 540,
      scrollable: false,
      busy: _searching,
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Close'),
        ),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _queryCtrl,
                  autofocus: true,
                  style: AppTheme.monoStyle(fontSize: 12.5),
                  decoration: const InputDecoration(
                    labelText: 'Search pattern',
                    isDense: true,
                  ),
                  onSubmitted: (_) => _search(),
                ),
              ),
              const SizedBox(width: 8),
              FilledButton.icon(
                icon: const Icon(Icons.search, size: 16),
                label: const Text('Search'),
                onPressed: _searching ? null : _search,
              ),
            ],
          ),
          Row(
            children: [
              Checkbox(
                value: _ignoreCase,
                onChanged: (v) => setState(() => _ignoreCase = v ?? true),
              ),
              const Text('Ignore case', style: TextStyle(fontSize: 12)),
              const SizedBox(width: 12),
              Checkbox(
                value: _regex,
                onChanged: (v) => setState(() => _regex = v ?? false),
              ),
              const Text('Regex', style: TextStyle(fontSize: 12)),
              const Spacer(),
              Text(
                '${_matches.length} match(es)',
                style: TextStyle(
                  fontSize: 11.5,
                  color: theme.textTheme.bodySmall?.color,
                ),
              ),
            ],
          ),
          if (_error != null) AppInlineMessage(_error!),
          const SizedBox(height: 6),
          Expanded(
            child: Container(
              decoration: BoxDecoration(
                border: Border.all(color: theme.dividerColor),
                borderRadius: BorderRadius.circular(AppRadii.control),
              ),
              child: ListView.separated(
                itemCount: _matches.length,
                separatorBuilder: (_, _) =>
                    Divider(height: 1, color: theme.dividerColor),
                itemBuilder: (context, i) {
                  final m = _matches[i];
                  return ListTile(
                    dense: true,
                    title: Text(
                      '${m.path}:${m.lineNumber}',
                      style: AppTheme.monoStyle(
                        fontSize: 11.5,
                        color: theme.colorScheme.primary,
                      ),
                    ),
                    subtitle: Text(
                      m.text.trim(),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTheme.monoStyle(fontSize: 11),
                    ),
                    onTap: () {
                      Navigator.pop(context);
                      widget.controller.openFileEditor(widget.tab, m.path);
                    },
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

/// Exports a branch/tag/commit as a `.zip` or `.tar.gz` archive.
class ArchiveDialog extends StatefulWidget {
  const ArchiveDialog({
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
  }) => showDialog<void>(
    context: context,
    builder: (_) => ArchiveDialog(controller: controller, tab: tab),
  );

  @override
  State<ArchiveDialog> createState() => _ArchiveDialogState();
}

class _ArchiveDialogState extends State<ArchiveDialog> {
  final _refCtrl = TextEditingController(text: 'HEAD');
  String _format = 'zip';
  bool _running = false;
  String? _error;

  @override
  void dispose() {
    _refCtrl.dispose();
    super.dispose();
  }

  Future<void> _export() async {
    final ext = _format == 'zip' ? 'zip' : 'tar.gz';
    final loc = await getSaveLocation(
      suggestedName: '${widget.tab.name}.$ext',
    );
    if (loc == null) return;
    setState(() {
      _running = true;
      _error = null;
    });
    try {
      await widget.controller.gitService.archive(
        widget.tab.repoRoot,
        _refCtrl.text.trim().isEmpty ? 'HEAD' : _refCtrl.text.trim(),
        loc.path,
        format: _format,
      );
      if (mounted) {
        Navigator.pop(context);
        DesktopUtils.showToast(context, 'Archive written to ${loc.path}');
      }
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _running = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AppDialog(
      title: 'Export Archive',
      subtitle: widget.tab.name,
      icon: Icons.archive_outlined,
      width: 460,
      busy: _running,
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _running ? null : _export,
          child: const Text('Export…'),
        ),
      ],
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: _refCtrl,
            style: AppTheme.monoStyle(fontSize: 12.5),
            decoration: const InputDecoration(labelText: 'Ref / Commit'),
          ),
          const SizedBox(height: 12),
          AppDropdown<String>(
            value: _format,
            labelText: 'Format',
            dense: true,
            items: const [
              AppDropdownItem('zip', 'ZIP (.zip)'),
              AppDropdownItem('tar.gz', 'Tarball (.tar.gz)'),
            ],
            onChanged: (v) => setState(() => _format = v),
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

/// Apply patch, `git am -3`, and `git format-patch` dialog.
class PatchToolsDialog extends StatefulWidget {
  const PatchToolsDialog({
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
  }) => showDialog<void>(
    context: context,
    builder: (_) => PatchToolsDialog(controller: controller, tab: tab),
  );

  @override
  State<PatchToolsDialog> createState() => _PatchToolsDialogState();
}

class _PatchToolsDialogState extends State<PatchToolsDialog> {
  final _rangeCtrl = TextEditingController(text: 'HEAD~1..HEAD');
  bool _threeWay = true;
  bool _cached = false;
  bool _running = false;
  String? _status;
  String? _error;

  @override
  void dispose() {
    _rangeCtrl.dispose();
    super.dispose();
  }

  Future<void> _applyPatch({required bool mailbox}) async {
    final file = await openFile(confirmButtonText: 'Select Patch');
    if (file == null) return;
    setState(() {
      _running = true;
      _error = null;
      _status = null;
    });
    try {
      if (mailbox) {
        await widget.controller.gitService.am(
          widget.tab.repoRoot,
          [file.path],
          threeWay: _threeWay,
        );
      } else {
        await widget.controller.gitService.applyFile(
          widget.tab.repoRoot,
          file.path,
          threeWay: _threeWay,
          cached: _cached,
        );
      }
      await widget.controller.refreshTab(widget.tab);
      if (mounted) {
        setState(() => _status = 'Applied ${file.name}.');
      }
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _running = false);
    }
  }

  Future<void> _formatPatch() async {
    final outDir = await getDirectoryPath(confirmButtonText: 'Output Folder');
    if (outDir == null) return;
    setState(() {
      _running = true;
      _error = null;
      _status = null;
    });
    try {
      final created = await widget.controller.gitService.formatPatch(
        widget.tab.repoRoot,
        _rangeCtrl.text.trim(),
        outDir,
      );
      if (mounted) {
        setState(() => _status = 'Created ${created.length} patch file(s).');
      }
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _running = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AppDialog(
      title: 'Patches & Mailbox (am / format-patch)',
      subtitle: widget.tab.name,
      icon: Icons.description_outlined,
      width: 540,
      busy: _running,
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Close'),
        ),
      ],
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppSettingsGroup(
            title: 'Apply Patch',
            children: [
              AppCheckRow(
                title: 'Three-way merge fallback (-3 / --3way)',
                value: _threeWay,
                onChanged: (v) => setState(() => _threeWay = v),
              ),
              AppCheckRow(
                title: 'Apply to index only (--cached)',
                value: _cached,
                onChanged: (v) => setState(() => _cached = v),
              ),
              Padding(
                padding: const EdgeInsets.all(10),
                child: Row(
                  children: [
                    OutlinedButton(
                      onPressed: _running
                          ? null
                          : () => _applyPatch(mailbox: false),
                      child: const Text('Apply Patch…'),
                    ),
                    const SizedBox(width: 8),
                    FilledButton(
                      onPressed: _running
                          ? null
                          : () => _applyPatch(mailbox: true),
                      child: const Text('Apply Mailbox (git am)…'),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          AppSettingsGroup(
            title: 'Format Patch Export',
            children: [
              Padding(
                padding: const EdgeInsets.all(10),
                child: Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _rangeCtrl,
                        style: AppTheme.monoStyle(fontSize: 12.5),
                        decoration: const InputDecoration(
                          labelText: 'Commit range',
                          isDense: true,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    FilledButton(
                      onPressed: _running ? null : _formatPatch,
                      child: const Text('Export…'),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (_status != null) ...[
            const SizedBox(height: 10),
            AppInlineMessage(_status!, kind: AppMessageKind.success),
          ],
          if (_error != null) ...[
            const SizedBox(height: 10),
            AppInlineMessage(_error!),
          ],
        ],
      ),
    );
  }
}

/// Git LFS management panel (only displayed when `git lfs version` succeeds).
class LfsDialog extends StatefulWidget {
  const LfsDialog({super.key, required this.controller, required this.tab});

  final GitController controller;
  final RepoTabState tab;

  static Future<void> show(
    BuildContext context, {
    required GitController controller,
    required RepoTabState tab,
  }) => showDialog<void>(
    context: context,
    builder: (_) => LfsDialog(controller: controller, tab: tab),
  );

  @override
  State<LfsDialog> createState() => _LfsDialogState();
}

class _LfsDialogState extends State<LfsDialog> {
  final _patternCtrl = TextEditingController();
  bool _available = true;
  String _locks = '';
  String? _status;
  String? _error;

  @override
  void initState() {
    super.initState();
    _check();
  }

  @override
  void dispose() {
    _patternCtrl.dispose();
    super.dispose();
  }

  Future<void> _check() async {
    final ok = await widget.controller.gitService.hasLfs();
    if (!mounted) return;
    setState(() => _available = ok);
    if (ok) {
      try {
        final locks = await widget.controller.gitService.lfsLocks(
          widget.tab.repoRoot,
        );
        if (mounted) setState(() => _locks = locks.trim());
      } catch (_) {}
    }
  }

  @override
  Widget build(BuildContext context) {
    return AppDialog(
      title: 'Git LFS',
      subtitle: widget.tab.name,
      icon: Icons.storage_outlined,
      width: 520,
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Close'),
        ),
      ],
      child: !_available
          ? const AppInlineMessage(
              'Git LFS is not installed on this system.',
              kind: AppMessageKind.warning,
            )
          : Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _patternCtrl,
                        style: AppTheme.monoStyle(fontSize: 12.5),
                        decoration: const InputDecoration(
                          labelText: 'Pattern (e.g. *.psd)',
                          isDense: true,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    OutlinedButton(
                      onPressed: () async {
                        final pat = _patternCtrl.text.trim();
                        if (pat.isEmpty) return;
                        try {
                          await widget.controller.gitService.lfsTrack(
                            widget.tab.repoRoot,
                            pat,
                          );
                          setState(() => _status = 'Tracking $pat');
                        } catch (e) {
                          setState(() => _error = '$e');
                        }
                      },
                      child: const Text('Track'),
                    ),
                    const SizedBox(width: 6),
                    OutlinedButton(
                      onPressed: () async {
                        final pat = _patternCtrl.text.trim();
                        if (pat.isEmpty) return;
                        try {
                          await widget.controller.gitService.lfsUntrack(
                            widget.tab.repoRoot,
                            pat,
                          );
                          setState(() => _status = 'Untracked $pat');
                        } catch (e) {
                          setState(() => _error = '$e');
                        }
                      },
                      child: const Text('Untrack'),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Align(
                  alignment: Alignment.centerLeft,
                  child: FilledButton.icon(
                    icon: const Icon(Icons.download_outlined, size: 16),
                    label: const Text('LFS Pull'),
                    onPressed: () async {
                      try {
                        await widget.controller.gitService.lfsPull(
                          widget.tab.repoRoot,
                        );
                        setState(() => _status = 'LFS pull complete.');
                      } catch (e) {
                        setState(() => _error = '$e');
                      }
                    },
                  ),
                ),
                if (_locks.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  AppInsetBox(
                    child: SelectableText(
                      _locks,
                      style: AppTheme.monoStyle(fontSize: 11.5),
                    ),
                  ),
                ],
                if (_status != null) ...[
                  const SizedBox(height: 10),
                  AppInlineMessage(_status!, kind: AppMessageKind.success),
                ],
                if (_error != null) ...[
                  const SizedBox(height: 10),
                  AppInlineMessage(_error!),
                ],
              ],
            ),
    );
  }
}

/// Sparse checkout directory configuration dialog.
class SparseCheckoutDialog extends StatefulWidget {
  const SparseCheckoutDialog({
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
  }) => showDialog<void>(
    context: context,
    builder: (_) => SparseCheckoutDialog(controller: controller, tab: tab),
  );

  @override
  State<SparseCheckoutDialog> createState() => _SparseCheckoutDialogState();
}

class _SparseCheckoutDialogState extends State<SparseCheckoutDialog> {
  final _dirsCtrl = TextEditingController();
  bool _cone = true;
  String? _status;
  String? _error;

  @override
  void initState() {
    super.initState();
    widget.controller.gitService
        .sparseList(widget.tab.repoRoot)
        .then((list) {
          if (mounted) setState(() => _dirsCtrl.text = list.join('\n'));
        })
        .catchError((_) {});
  }

  @override
  void dispose() {
    _dirsCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AppDialog(
      title: 'Sparse Checkout',
      subtitle: widget.tab.name,
      icon: Icons.filter_alt_outlined,
      width: 500,
      actions: [
        TextButton(
          onPressed: () async {
            final nav = Navigator.of(context);
            try {
              await widget.controller.gitService.sparseDisable(
                widget.tab.repoRoot,
              );
              await widget.controller.refreshTab(widget.tab);
              if (mounted) nav.pop();
            } catch (e) {
              if (mounted) setState(() => _error = '$e');
            }
          },
          child: const Text('Disable'),
        ),
        const Spacer(),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () async {
            final dirs = _dirsCtrl.text
                .split('\n')
                .map((l) => l.trim())
                .where((l) => l.isNotEmpty)
                .toList();
            try {
              await widget.controller.gitService.sparseInit(
                widget.tab.repoRoot,
                cone: _cone,
              );
              await widget.controller.gitService.sparseSet(
                widget.tab.repoRoot,
                dirs,
              );
              await widget.controller.refreshTab(widget.tab);
              if (mounted) setState(() => _status = 'Sparse checkout updated.');
            } catch (e) {
              if (mounted) setState(() => _error = '$e');
            }
          },
          child: const Text('Apply'),
        ),
      ],
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppSettingsGroup(
            children: [
              AppCheckRow(
                title: 'Use cone mode (--cone)',
                value: _cone,
                onChanged: (v) => setState(() => _cone = v),
              ),
            ],
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _dirsCtrl,
            maxLines: 6,
            style: AppTheme.monoStyle(fontSize: 12),
            decoration: const InputDecoration(
              labelText: 'Directories (one per line)',
            ),
          ),
          if (_status != null) ...[
            const SizedBox(height: 8),
            AppInlineMessage(_status!, kind: AppMessageKind.success),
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

/// Per-repository identity, commit signing, and `.gitignore` quick editor.
class RepoConfigDialog extends StatefulWidget {
  const RepoConfigDialog({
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
  }) => showDialog<void>(
    context: context,
    builder: (_) => RepoConfigDialog(controller: controller, tab: tab),
  );

  @override
  State<RepoConfigDialog> createState() => _RepoConfigDialogState();
}

class _RepoConfigDialogState extends State<RepoConfigDialog> {
  final _nameCtrl = TextEditingController();
  final _emailCtrl = TextEditingController();
  final _keyCtrl = TextEditingController();
  String _scope = 'local';
  bool _gpgSign = false;
  String _gpgFormat = 'openpgp';
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _emailCtrl.dispose();
    _keyCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final svc = widget.controller.gitService;
      final name =
          await svc.getConfig(widget.tab.repoRoot, 'user.name', scope: _scope) ??
          '';
      final email =
          await svc.getConfig(
            widget.tab.repoRoot,
            'user.email',
            scope: _scope,
          ) ??
          '';
      final signing = await svc.readSigningSettings(widget.tab.repoRoot);
      if (mounted) {
        setState(() {
          _nameCtrl.text = name;
          _emailCtrl.text = email;
          _gpgSign = signing.enabled;
          _gpgFormat = signing.format;
          _keyCtrl.text = signing.signingKey;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _save() async {
    final svc = widget.controller.gitService;
    try {
      if (_nameCtrl.text.trim().isNotEmpty) {
        await svc.setConfig(
          widget.tab.repoRoot,
          'user.name',
          _nameCtrl.text.trim(),
          scope: _scope,
        );
      }
      if (_emailCtrl.text.trim().isNotEmpty) {
        await svc.setConfig(
          widget.tab.repoRoot,
          'user.email',
          _emailCtrl.text.trim(),
          scope: _scope,
        );
      }
      await svc.writeSigningSettings(
        widget.tab.repoRoot,
        SigningSettings(
          enabled: _gpgSign,
          format: _gpgFormat,
          signingKey: _keyCtrl.text.trim(),
        ),
        scope: _scope,
      );
      if (mounted) {
        Navigator.pop(context);
        DesktopUtils.showToast(context, 'Saved Git $_scope configuration.');
      }
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
  }

  Future<void> _openGitignore() async {
    final gitignoreFile = File('${widget.tab.repoRoot}/.gitignore');
    final exists = await gitignoreFile.exists();
    if (!mounted) return;
    Navigator.pop(context);
    await widget.controller.openFileEditor(
      widget.tab,
      '.gitignore',
      initialText: exists ? null : '# Add patterns to ignore\n',
    );
  }

  @override
  Widget build(BuildContext context) {
    return AppDialog(
      title: 'Repository Settings',
      subtitle: widget.tab.repoRoot,
      icon: Icons.tune,
      width: 540,
      busy: _loading,
      footerLeading: TextButton.icon(
        icon: const Icon(Icons.edit_note, size: 16),
        label: const Text('Edit .gitignore'),
        onPressed: _openGitignore,
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(onPressed: _save, child: const Text('Save')),
      ],
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppDropdown<String>(
            value: _scope,
            labelText: 'Config Scope',
            dense: true,
            items: const [
              AppDropdownItem('local', 'Repository (local)'),
              AppDropdownItem('global', 'User (global)'),
            ],
            onChanged: (v) {
              setState(() => _scope = v);
              _load();
            },
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _nameCtrl,
            style: const TextStyle(fontSize: 13),
            decoration: const InputDecoration(labelText: 'user.name'),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _emailCtrl,
            style: const TextStyle(fontSize: 13),
            decoration: const InputDecoration(labelText: 'user.email'),
          ),
          const SizedBox(height: 12),
          AppSettingsGroup(
            title: 'Commit Signing',
            children: [
              AppCheckRow(
                title: 'Sign commits by default (commit.gpgsign)',
                value: _gpgSign,
                onChanged: (v) => setState(() => _gpgSign = v),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 4, 14, 10),
                child: Row(
                  children: [
                    SizedBox(
                      width: 140,
                      child: AppDropdown<String>(
                        value: _gpgFormat,
                        labelText: 'Format',
                        dense: true,
                        items: const [
                          AppDropdownItem('openpgp', 'OpenPGP'),
                          AppDropdownItem('ssh', 'SSH'),
                        ],
                        onChanged: (v) => setState(() => _gpgFormat = v),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextField(
                        controller: _keyCtrl,
                        style: AppTheme.monoStyle(fontSize: 12),
                        decoration: const InputDecoration(
                          labelText: 'user.signingkey',
                          isDense: true,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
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
