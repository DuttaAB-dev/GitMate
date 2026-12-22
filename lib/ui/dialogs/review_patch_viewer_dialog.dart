import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:smart_vcs_kit/smart_vcs_kit.dart';

import '../../state/git_controller.dart';

/// Lets the user pick a `.patch` / `.diff` file and shows it read-only.
Future<void> pickAndShowReviewPatch(
  BuildContext context,
  GitController controller,
) async {
  final file = await openFile(
    acceptedTypeGroups: const [
      XTypeGroup(label: 'Patch', extensions: ['patch', 'diff']),
      XTypeGroup(label: 'All files'),
    ],
  );
  if (file == null || !context.mounted) return;
  final String text;
  try {
    text = await File(file.path).readAsString();
  } catch (e) {
    if (context.mounted) {
      DesktopUtils.showToast(
        context,
        'Could not read ${p.basename(file.path)}: $e',
        isError: true,
      );
    }
    return;
  }
  if (!context.mounted) return;
  await showDialog<void>(
    context: context,
    builder: (_) => ReviewPatchViewerDialog(
      controller: controller,
      title: p.basename(file.path),
      patchText: text,
    ),
  );
}

/// The review header of a patch: comment lines before the first diff,
/// without their `# ` prefix.
String reviewPatchHeader(String patchText) {
  final out = <String>[];
  for (final line in patchText.replaceAll('\r\n', '\n').split('\n')) {
    if (line.startsWith('Index: ') ||
        line.startsWith('--- ') ||
        line.startsWith('diff ')) {
      break;
    }
    if (line == '#') {
      out.add('');
    } else if (line.startsWith('# ')) {
      out.add(line.substring(2));
    }
  }
  return out.join('\n').trim();
}

/// Read-only view of a review patch: its header plus the diff viewer.
class ReviewPatchViewerDialog extends StatefulWidget {
  const ReviewPatchViewerDialog({
    super.key,
    required this.controller,
    required this.title,
    required this.patchText,
  });

  final GitController controller;
  final String title;
  final String patchText;

  @override
  State<ReviewPatchViewerDialog> createState() =>
      _ReviewPatchViewerDialogState();
}

class _ReviewPatchViewerDialogState extends State<ReviewPatchViewerDialog> {
  late final String _header = reviewPatchHeader(widget.patchText);
  late final List<DiffFile> _files = UnifiedDiffParser.parse(widget.patchText);
  int _index = 0;

  bool _checking = false;
  bool _applying = false;
  bool? _appliesCleanly;
  String? _checkError;

  @override
  void initState() {
    super.initState();
    _checkPatch();
  }

  Future<void> _checkPatch() async {
    final tab = widget.controller.activeTab;
    if (tab == null || _files.isEmpty) return;
    setState(() {
      _checking = true;
      _appliesCleanly = null;
      _checkError = null;
    });
    try {
      await widget.controller.gitService.applyPatch(
        tab.repoRoot,
        widget.patchText,
        checkOnly: true,
      );
      if (mounted) {
        setState(() {
          _checking = false;
          _appliesCleanly = true;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _checking = false;
          _appliesCleanly = false;
          _checkError = e.toString();
        });
      }
    }
  }

  Future<void> _applyPatch() async {
    final tab = widget.controller.activeTab;
    if (tab == null) return;
    setState(() => _applying = true);
    try {
      await widget.controller.runCommand(
        tab,
        () => widget.controller.gitService.applyPatch(
          tab.repoRoot,
          widget.patchText,
        ),
      );
      if (!mounted) return;
      if (tab.lastError != null) {
        setState(() {
          _applying = false;
          _appliesCleanly = false;
          _checkError = tab.lastError;
        });
      } else {
        Navigator.pop(context);
        DesktopUtils.showToast(context, 'Patch applied.');
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _applying = false;
        _appliesCleanly = false;
        _checkError = e.toString();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final hasRepo = widget.controller.activeTab != null;
    return AppDialog(
      title: 'Review Patch',
      subtitle: widget.title,
      icon: Icons.rate_review_outlined,
      width: 1200,
      height: 800,
      insetPadding: const EdgeInsets.all(28),
      bodyPadding: EdgeInsets.zero,
      actions: [
        TextButton(
          onPressed: _applying ? null : () => Navigator.pop(context),
          child: const Text('Close'),
        ),
        if (hasRepo && _files.isNotEmpty)
          FilledButton.icon(
            icon: const Icon(Icons.check, size: 16),
            label: Text(_applying ? 'Applying…' : 'Apply'),
            onPressed: (_appliesCleanly == true && !_checking && !_applying)
                ? _applyPatch
                : null,
          ),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (hasRepo && _files.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 6, 18, 6),
              child: _checking
                  ? const Row(
                      children: [
                        SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                        SizedBox(width: 8),
                        Text(
                          'Checking patch against repository…',
                          style: TextStyle(fontSize: 12),
                        ),
                      ],
                    )
                  : _appliesCleanly == true
                  ? const AppInlineMessage(
                      'Applies cleanly',
                      kind: AppMessageKind.success,
                    )
                  : _checkError != null
                  ? AppInlineMessage(_checkError!)
                  : const SizedBox.shrink(),
            ),
          if (_header.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 4, 18, 10),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 150),
                child: AppInsetBox(
                  padding: const EdgeInsets.all(8),
                  child: SingleChildScrollView(
                    child: SizedBox(
                      width: double.infinity,
                      child: SelectableText(
                        _header,
                        style: AppTheme.monoStyle(fontSize: 11.5),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          const Divider(height: 1),
          Expanded(
            child: _files.isEmpty
                ? Center(
                    child: Text(
                      'This file contains no unified diff.',
                      style: TextStyle(fontSize: 12.5, color: theme.hintColor),
                    ),
                  )
                : Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SizedBox(
                        width: 260,
                        child: ListView.builder(
                          padding: const EdgeInsets.all(6),
                          itemCount: _files.length,
                          itemBuilder: (_, i) => ListTile(
                            dense: true,
                            selected: i == _index,
                            visualDensity: VisualDensity.compact,
                            selectedTileColor: theme.colorScheme.primary
                                .withValues(alpha: 0.12),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(
                                AppRadii.control,
                              ),
                            ),
                            title: Text(
                              _files[i].path,
                              style: AppTheme.monoStyle(fontSize: 11.5),
                              overflow: TextOverflow.ellipsis,
                            ),
                            onTap: () => setState(() => _index = i),
                          ),
                        ),
                      ),
                      const VerticalDivider(width: 1),
                      Expanded(
                        child: ListenableBuilder(
                          listenable: widget.controller,
                          builder: (_, _) => SvnDiffViewer(
                            diffFiles: [_files[_index]],
                            viewMode: widget.controller.diffViewMode,
                            onToggleViewMode: widget.controller.setDiffViewMode,
                            activeFilePath: _files[_index].path,
                            onPreviousFile: _index > 0
                                ? () => setState(() => _index--)
                                : null,
                            onNextFile: _index < _files.length - 1
                                ? () => setState(() => _index++)
                                : null,
                          ),
                        ),
                      ),
                    ],
                  ),
          ),
        ],
      ),
    );
  }
}
