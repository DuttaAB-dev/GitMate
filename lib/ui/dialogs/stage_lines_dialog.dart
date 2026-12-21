import 'package:material_ui/material_ui.dart';
import 'package:smart_vcs_kit/smart_vcs_kit.dart';

import '../../services/patch_builder.dart';
import '../../state/git_controller.dart';

/// Dialog allowing the user to select individual hunks or lines to stage,
/// unstage, or discard via `git apply`.
class StageLinesDialog extends StatefulWidget {
  const StageLinesDialog({
    super.key,
    required this.controller,
    required this.tab,
    required this.diffFile,
    required this.staged,
  });

  final GitController controller;
  final RepoTabState tab;
  final DiffFile diffFile;

  /// When `true`, shows staged diff and offers Unstage.
  /// When `false`, shows unstaged diff and offers Stage / Discard.
  final bool staged;

  static Future<void> show(
    BuildContext context, {
    required GitController controller,
    required RepoTabState tab,
    required DiffFile diffFile,
    required bool staged,
  }) {
    return showDialog<void>(
      context: context,
      builder: (_) => StageLinesDialog(
        controller: controller,
        tab: tab,
        diffFile: diffFile,
        staged: staged,
      ),
    );
  }

  @override
  State<StageLinesDialog> createState() => _StageLinesDialogState();
}

class _StageLinesDialogState extends State<StageLinesDialog> {
  final Map<int, Set<int>> _selected = {};
  String? _error;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    for (var h = 0; h < widget.diffFile.hunks.length; h++) {
      _selected[h] = {};
    }
  }

  bool? _hunkState(int hIdx) {
    final hunk = widget.diffFile.hunks[hIdx];
    final changeIndices = [
      for (var i = 0; i < hunk.lines.length; i++)
        if (hunk.lines[i].type == DiffLineType.added ||
            hunk.lines[i].type == DiffLineType.removed)
          i,
    ];
    if (changeIndices.isEmpty) return false;
    final sel = _selected[hIdx]!;
    if (sel.length == changeIndices.length) return true;
    if (sel.isNotEmpty) return null;
    return false;
  }

  void _toggleHunk(int hIdx, bool selectAll) {
    final hunk = widget.diffFile.hunks[hIdx];
    setState(() {
      final sel = _selected[hIdx]!;
      sel.clear();
      if (selectAll) {
        for (var i = 0; i < hunk.lines.length; i++) {
          if (hunk.lines[i].type == DiffLineType.added ||
              hunk.lines[i].type == DiffLineType.removed) {
            sel.add(i);
          }
        }
      }
    });
  }

  void _toggleLine(int hIdx, int lIdx) {
    setState(() {
      final sel = _selected[hIdx]!;
      if (sel.contains(lIdx)) {
        sel.remove(lIdx);
      } else {
        sel.add(lIdx);
      }
    });
  }

  int get _totalSelected =>
      _selected.values.fold(0, (sum, set) => sum + set.length);

  Future<void> _apply({required bool reverse}) async {
    final patches = <String>[];
    for (var h = 0; h < widget.diffFile.hunks.length; h++) {
      final sel = _selected[h]!;
      if (sel.isEmpty) continue;
      final patch = PatchBuilder.buildLinePatch(
        widget.diffFile,
        widget.diffFile.hunks[h],
        sel,
        reverse: reverse,
      );
      if (patch != null) patches.add(patch);
    }
    if (patches.isEmpty) return;

    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      for (final patch in patches) {
        await widget.controller.gitService.applyPatch(
          widget.tab.repoRoot,
          patch,
          cached: widget.staged || !reverse,
          reverse: reverse,
        );
      }
      await widget.controller.refreshTab(widget.tab);
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = e.toString();
          _busy = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final total = _totalSelected;

    return AppDialog(
      title: widget.staged ? 'Unstage lines' : 'Stage lines',
      subtitle: widget.diffFile.path,
      icon: Icons.difference_outlined,
      width: 780,
      height: 540,
      busy: _busy,
      scrollable: false,
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        if (!widget.staged)
          AppDestructiveButton(
            label: 'Discard selected',
            onPressed: _busy || total == 0 ? null : () => _apply(reverse: true),
          ),
        FilledButton(
          onPressed: _busy || total == 0
              ? null
              : () => _apply(reverse: widget.staged),
          child: Text(
            widget.staged
                ? 'Unstage $total line${total == 1 ? '' : 's'}'
                : 'Stage $total line${total == 1 ? '' : 's'}',
          ),
        ),
      ],
      child: Column(
        children: [
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: AppInlineMessage(_error!),
            ),
          Expanded(
            child: ListView.builder(
              itemCount: widget.diffFile.hunks.length,
              itemBuilder: (context, hIdx) {
                final hunk = widget.diffFile.hunks[hIdx];
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Container(
                      color: theme.colorScheme.surfaceContainerHighest
                          .withValues(alpha: 0.5),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      child: Row(
                        children: [
                          StageCheckbox(
                            value: _hunkState(hIdx),
                            onChanged: (v) => _toggleHunk(hIdx, v),
                            tooltip: 'Toggle hunk',
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              hunk.header,
                              style: AppTheme.monoStyle(
                                fontSize: 11.5,
                                color: theme.colorScheme.onSurface.withValues(
                                  alpha: 0.75,
                                ),
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                    ),
                    for (var lIdx = 0; lIdx < hunk.lines.length; lIdx++)
                      _buildLineRow(
                        theme,
                        isDark,
                        hIdx,
                        lIdx,
                        hunk.lines[lIdx],
                      ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildLineRow(
    ThemeData theme,
    bool isDark,
    int hIdx,
    int lIdx,
    DiffLine line,
  ) {
    final isChange =
        line.type == DiffLineType.added || line.type == DiffLineType.removed;
    final selected = _selected[hIdx]!.contains(lIdx);
    final bg = switch (line.type) {
      DiffLineType.added =>
        (isDark ? const Color(0xFF238636) : const Color(0xFF1A7F37))
            .withValues(alpha: selected ? 0.28 : 0.14),
      DiffLineType.removed =>
        (isDark ? const Color(0xFFDA3633) : const Color(0xFFCF222E))
            .withValues(alpha: selected ? 0.28 : 0.14),
      _ => Colors.transparent,
    };
    final prefix = switch (line.type) {
      DiffLineType.added => '+',
      DiffLineType.removed => '-',
      _ => ' ',
    };

    return Container(
      color: bg,
      padding: const EdgeInsets.symmetric(horizontal: 6),
      child: Row(
        children: [
          SizedBox(
            width: 28,
            child: isChange
                ? StageCheckbox(
                    value: selected,
                    onChanged: (_) => _toggleLine(hIdx, lIdx),
                  )
                : const SizedBox.shrink(),
          ),
          Expanded(
            child: Text(
              '$prefix${line.text}',
              style: AppTheme.monoStyle(fontSize: 12),
            ),
          ),
        ],
      ),
    );
  }
}
