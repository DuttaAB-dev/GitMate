import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:smart_vcs_kit/smart_vcs_kit.dart';

import '../../models/git_models.dart';
import '../../services/review_export.dart';
import '../../state/git_controller.dart';

enum ReviewScope {
  staged('Staged files'),
  selected('Select files'),
  all('All local changes'),
  range('Commit range A..B');

  const ReviewScope(this.label);
  final String label;
}

/// Opens the "Export Changes for Review" dialog. With [paths], the export
/// starts on exactly those files ("Selected files" scope).
Future<void> showExportReviewDialog(
  BuildContext context, {
  required GitController controller,
  required RepoTabState tab,
  List<String>? paths,
}) {
  final hasStaged = tab.files.any((f) => f.isStaged);
  return showDialog<void>(
    context: context,
    builder: (_) => ExportReviewDialog(
      controller: controller,
      tab: tab,
      selectedPaths: paths,
      initialScope: paths != null
          ? ReviewScope.selected
          : (hasStaged ? ReviewScope.staged : ReviewScope.all),
    ),
  );
}

/// Writes `<basePath>.patch` and, if requested, `.html` / `.md` next to it.
/// Returns the written paths.
Future<List<String>> writeReviewExportFiles(
  String basePath,
  ReviewExport export, {
  bool html = false,
  bool markdown = false,
}) async {
  final written = <String>[];
  Future<void> write(String ext, String content) async {
    final path = '$basePath.$ext';
    await File(path).writeAsString(content, flush: true);
    written.add(path);
  }

  await write('patch', buildReviewPatch(export));
  if (html) await write('html', buildReviewHtml(export));
  if (markdown) await write('md', buildReviewMarkdown(export));
  return written;
}

class ExportReviewDialog extends StatefulWidget {
  const ExportReviewDialog({
    super.key,
    required this.controller,
    required this.tab,
    this.initialScope = ReviewScope.staged,
    this.selectedPaths,
  });

  final GitController controller;
  final RepoTabState tab;
  final ReviewScope initialScope;

  /// Files for the "Selected files" scope; defaults to the table selection.
  final List<String>? selectedPaths;

  @override
  State<ExportReviewDialog> createState() => _ExportReviewDialogState();
}

class _ExportReviewDialogState extends State<ExportReviewDialog> {
  final _titleCtrl = TextEditingController();
  final _descCtrl = TextEditingController();
  final _revACtrl = TextEditingController(text: 'HEAD~1');
  final _revBCtrl = TextEditingController(text: 'HEAD');
  late ReviewScope _scope = widget.initialScope;
  bool _html = true;
  bool _markdown = false;

  ReviewExport? _export;
  bool _loading = true;
  bool _saving = false;
  String? _error;
  int _request = 0;

  /// Files ticked for export in the "Selected files" scope.
  late final Set<String> _picked = {
    ...widget.selectedPaths ?? widget.tab.selectedPaths,
  };

  bool get _picking => _scope == ReviewScope.selected;

  @override
  void initState() {
    super.initState();
    _collect();
  }

  @override
  void dispose() {
    _titleCtrl.dispose();
    _descCtrl.dispose();
    _revACtrl.dispose();
    _revBCtrl.dispose();
    super.dispose();
  }

  List<GitFileStatus> _filesFor(ReviewScope scope) {
    final tab = widget.tab;
    return switch (scope) {
      ReviewScope.staged => [
        for (final e in tab.files)
          if (e.isStaged) e,
      ],
      ReviewScope.selected || ReviewScope.all => [
        for (final e in tab.files)
          if (!e.isIgnored) e,
      ],
      ReviewScope.range => const [],
    };
  }

  Future<void> _collect() async {
    final request = ++_request;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final export = _scope == ReviewScope.range
          ? await widget.controller.buildRangeReviewExport(
              widget.tab,
              revA: _revACtrl.text.trim(),
              revB: _revBCtrl.text.trim(),
            )
          : await widget.controller.buildReviewExport(
              widget.tab,
              files: _filesFor(_scope),
              stagedOnly: _scope == ReviewScope.staged,
            );
      if (!mounted || request != _request) return;
      setState(() {
        _export = export;
        _loading = false;
      });
    } catch (e) {
      if (!mounted || request != _request) return;
      setState(() {
        _export = null;
        _error = e.toString();
        _loading = false;
      });
    }
  }

  /// The export as it will be written: scope + ticked files + texts.
  ReviewExport? get _final {
    final export = _export;
    if (export == null) return null;
    return export.copyWith(
      title: _titleCtrl.text,
      description: _descCtrl.text,
      files: _picking
          ? [
              for (final f in export.files)
                if (_picked.contains(f.path)) f,
            ]
          : null,
      skipped: _picking
          ? [
              for (final s in export.skipped)
                if (_picked.contains(s.path)) s,
            ]
          : null,
    );
  }

  void _setAllPicked(bool pick) {
    final export = _export;
    if (export == null) return;
    setState(() {
      final paths = export.files.map((f) => f.path);
      pick ? _picked.addAll(paths) : _picked.removeAll(paths);
    });
  }

  Future<void> _copyPatch() async {
    final export = _final;
    if (export == null) return;
    await Clipboard.setData(ClipboardData(text: buildReviewPatch(export)));
    if (mounted) {
      DesktopUtils.showToast(context, 'Patch copied to the clipboard.');
    }
  }

  Future<void> _save() async {
    final export = _final;
    if (export == null) return;
    final location = await getSaveLocation(
      suggestedName: '${suggestedReviewFileBaseName(export)}.patch',
      acceptedTypeGroups: const [
        XTypeGroup(label: 'Patch', extensions: ['patch', 'diff']),
      ],
    );
    if (location == null || !mounted) return;
    final chosen = location.path;
    final ext = p.extension(chosen).toLowerCase();
    final base = const {'.patch', '.diff', '.html', '.md'}.contains(ext)
        ? p.withoutExtension(chosen)
        : chosen;

    setState(() => _saving = true);
    try {
      final written = await writeReviewExportFiles(
        base,
        export,
        html: _html,
        markdown: _markdown,
      );
      if (!mounted) return;
      Navigator.pop(context);
      DesktopUtils.showToast(
        context,
        'Exported ${written.map(p.basename).join(', ')}',
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = 'Export failed: $e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final export = _export;
    final canExport =
        !_loading &&
        !_saving &&
        export != null &&
        (_final?.files.isNotEmpty ?? false);

    return AppDialog(
      title: 'Export Changes for Review',
      subtitle:
          'Creates a standard .patch file (opens in any diff tool and can be '
          'applied with "git apply"), optionally with a self-contained HTML '
          'page for reviewers without Git tools.',
      icon: Icons.rate_review_outlined,
      width: 780,
      height: 660,
      busy: _saving,
      dismissible: !_saving,
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        OutlinedButton.icon(
          icon: const Icon(Icons.copy, size: 16),
          label: const Text('Copy Patch'),
          onPressed: canExport ? _copyPatch : null,
        ),
        FilledButton.icon(
          icon: const Icon(Icons.save_alt, size: 16),
          label: const Text('Save...'),
          onPressed: canExport ? _save : null,
        ),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Text('Include:', style: TextStyle(fontSize: 12.5)),
              const SizedBox(width: 10),
              Flexible(
                child: AppDropdown<ReviewScope>(
                  dense: true,
                  tooltip:
                      'Which changes to export. Partially staged files '
                      'contribute only their staged lines.',
                  value: _scope,
                  items: [
                    for (final s in ReviewScope.values)
                      AppDropdownItem(s, s.label),
                  ],
                  onChanged: _saving
                      ? null
                      : (s) {
                          if (s == _scope) return;
                          final recollect =
                              s == ReviewScope.range ||
                              _scope == ReviewScope.range ||
                              _filesFor(s).map((f) => f.path).join('\n') !=
                                  _filesFor(_scope).map((f) => f.path).join('\n');
                          setState(() => _scope = s);
                          if (recollect) _collect();
                        },
                ),
              ),
              const Spacer(),
              if (_picking && (_export?.files.isNotEmpty ?? false)) ...[
                Text(
                  '${_final?.files.length ?? 0} of '
                  '${_export!.files.length} files',
                  style: const TextStyle(fontSize: 12),
                ),
                const SizedBox(width: 4),
                TextButton(
                  onPressed: _saving ? null : () => _setAllPicked(true),
                  child: const Text('All'),
                ),
                TextButton(
                  onPressed: _saving ? null : () => _setAllPicked(false),
                  child: const Text('None'),
                ),
              ],
            ],
          ),
          if (_scope == ReviewScope.range) ...[
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _revACtrl,
                    style: const TextStyle(fontSize: 12.5),
                    decoration: const InputDecoration(
                      labelText: 'From (rev A)',
                      isDense: true,
                    ),
                    onSubmitted: (_) => _collect(),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    controller: _revBCtrl,
                    style: const TextStyle(fontSize: 12.5),
                    decoration: const InputDecoration(
                      labelText: 'To (rev B)',
                      isDense: true,
                    ),
                    onSubmitted: (_) => _collect(),
                  ),
                ),
                const SizedBox(width: 8),
                OutlinedButton(
                  onPressed: _loading || _saving ? null : _collect,
                  child: const Text('Load'),
                ),
              ],
            ),
          ],
          const SizedBox(height: 10),
          TextField(
            controller: _titleCtrl,
            style: const TextStyle(fontSize: 12.5),
            decoration: const InputDecoration(
              hintText: 'Title (optional), e.g. "Fix login timeout"',
            ),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _descCtrl,
            minLines: 2,
            maxLines: 4,
            style: const TextStyle(fontSize: 12.5),
            decoration: const InputDecoration(
              hintText:
                  'Notes for the reviewer (optional): what changed, '
                  'what to look at...',
            ),
          ),
          const SizedBox(height: 10),
          Expanded(
            child: AppInsetBox(
              padding: EdgeInsets.zero,
              // Own Material so the ticked rows' ink shows above the
              // box's background colour.
              child: Material(
                type: MaterialType.transparency,
                child: _buildPreview(theme),
              ),
            ),
          ),
          if (_error != null) ...[
            const SizedBox(height: 8),
            AppInlineMessage(_error!),
          ],
          const SizedBox(height: 8),
          Row(
            children: [
              const Text('Also save:', style: TextStyle(fontSize: 12.5)),
              const SizedBox(width: 6),
              _formatToggle('.html page', _html, (v) => _html = v),
              _formatToggle('.md (Markdown)', _markdown, (v) {
                _markdown = v;
              }),
            ],
          ),
        ],
      ),
    );
  }

  Widget _formatToggle(String label, bool value, ValueChanged<bool> set) {
    return InkWell(
      borderRadius: BorderRadius.circular(AppRadii.control),
      onTap: () => setState(() => set(!value)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Checkbox(
            value: value,
            visualDensity: VisualDensity.compact,
            onChanged: (v) => setState(() => set(v ?? false)),
          ),
          Text(label, style: const TextStyle(fontSize: 12.5)),
          const SizedBox(width: 8),
        ],
      ),
    );
  }

  Widget _buildPreview(ThemeData theme) {
    if (_loading) {
      return const Center(child: CircularProgressIndicator(strokeWidth: 2));
    }
    final export = _export;
    if (export == null) return const SizedBox.shrink();
    if (export.files.isEmpty && export.skipped.isEmpty) {
      return const Center(
        child: Text(
          'No changes in this scope.',
          style: TextStyle(fontSize: 12),
        ),
      );
    }
    final brightness = theme.brightness;
    return ListView(
      padding: const EdgeInsets.symmetric(vertical: 4),
      children: [
        for (final f in export.files)
          Builder(
            builder: (_) {
              final stats = reviewFileStats(f);
              final entry = widget.tab.entryFor(f.path);
              final code = Text(
                f.statusCode,
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  color: entry?.displayKind.badgeColor(brightness),
                ),
              );
              final picked = _picked.contains(f.path);
              void toggle() => setState(
                () => picked ? _picked.remove(f.path) : _picked.add(f.path),
              );
              return ListTile(
                dense: true,
                visualDensity: VisualDensity.compact,
                onTap: _picking && !_saving ? toggle : null,
                leading: _picking
                    ? Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          StageCheckbox(
                            value: picked,
                            onChanged: _saving ? null : (_) => toggle(),
                          ),
                          const SizedBox(width: 4),
                          code,
                        ],
                      )
                    : code,
                title: Text(
                  f.path,
                  style: AppTheme.monoStyle(fontSize: 11.5),
                  overflow: TextOverflow.ellipsis,
                ),
                subtitle: f.note == null
                    ? null
                    : Text(
                        f.note!,
                        style: TextStyle(
                          fontSize: 11,
                          color: theme.colorScheme.primary,
                        ),
                      ),
                trailing: Text(
                  stats.isBinary
                      ? 'binary'
                      : '+${stats.added}  -${stats.removed}',
                  style: AppTheme.monoStyle(fontSize: 11.5),
                ),
              );
            },
          ),
        for (final s in export.skipped)
          ListTile(
            dense: true,
            visualDensity: VisualDensity.compact,
            leading: Icon(Icons.block, size: 15, color: theme.hintColor),
            title: Text(
              s.path,
              style: AppTheme.monoStyle(fontSize: 11.5, color: theme.hintColor),
              overflow: TextOverflow.ellipsis,
            ),
            subtitle: Text(
              'Not included: ${s.reason}',
              style: TextStyle(fontSize: 11, color: theme.hintColor),
            ),
          ),
      ],
    );
  }
}
