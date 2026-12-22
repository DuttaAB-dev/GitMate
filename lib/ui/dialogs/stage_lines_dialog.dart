import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:smart_vcs_kit/smart_vcs_kit.dart';

import '../../services/patch_builder.dart';
import '../../state/git_controller.dart';

/// Opens the dialog for staging, unstaging, or discarding individual lines
/// of [diffFile] via `git apply`.
///
/// Selected lines are grouped into one patch per hunk and applied in
/// descending hunk order so line offsets never drift across hunks.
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

sealed class _Row {}

class _HunkRow extends _Row {
  _HunkRow(this.hunkIndex, this.hunk);
  final int hunkIndex;
  final DiffHunk hunk;
}

class _LineRow extends _Row {
  _LineRow(this.hunkIndex, this.lineIndex, this.line);
  final int hunkIndex;
  final int lineIndex;
  final DiffLine line;
}

class _StageLinesDialogState extends State<StageLinesDialog> {
  final Map<int, Set<int>> _selected = {};
  late final List<_Row> _rows;
  (int, int)? _lastClicked;
  bool _submitting = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _rows = [
      for (var h = 0; h < widget.diffFile.hunks.length; h++) ...[
        _HunkRow(h, widget.diffFile.hunks[h]),
        for (var l = 0; l < widget.diffFile.hunks[h].lines.length; l++)
          _LineRow(h, l, widget.diffFile.hunks[h].lines[l]),
      ],
    ];
    for (var h = 0; h < widget.diffFile.hunks.length; h++) {
      _selected[h] = {};
    }
    if (_totalChanged == 0) {
      _error = 'No text changes to select in this file.';
    }
  }

  bool _isChange(DiffLine line) =>
      line.type == DiffLineType.added || line.type == DiffLineType.removed;

  List<(int, int)> get _orderedIds => [
    for (final r in _rows)
      if (r is _LineRow && _isChange(r.line)) (r.hunkIndex, r.lineIndex),
  ];

  int get _totalSelected =>
      _selected.values.fold(0, (sum, set) => sum + set.length);

  int get _totalChanged => widget.diffFile.hunks.fold(
    0,
    (sum, h) => sum + h.lines.where(_isChange).length,
  );

  bool? _hunkState(int hIdx) {
    final hunk = widget.diffFile.hunks[hIdx];
    final changeCount = hunk.lines.where(_isChange).length;
    if (changeCount == 0) return false;
    final sel = _selected[hIdx]!;
    if (sel.length == changeCount) return true;
    if (sel.isNotEmpty) return null;
    return false;
  }

  void _toggleLine(int hIdx, int lIdx) {
    final id = (hIdx, lIdx);
    setState(() {
      final shift = HardwareKeyboard.instance.isShiftPressed;
      final anchor = _lastClicked;
      if (shift && anchor != null && anchor != id) {
        // Shift-click applies the anchor's state to the whole range.
        final ids = _orderedIds;
        final a = ids.indexOf(anchor);
        final b = ids.indexOf(id);
        if (a != -1 && b != -1) {
          final lo = a < b ? a : b;
          final hi = a < b ? b : a;
          final select = _selected[anchor.$1]!.contains(anchor.$2);
          for (var i = lo; i <= hi; i++) {
            final (rh, rl) = ids[i];
            if (select) {
              _selected[rh]!.add(rl);
            } else {
              _selected[rh]!.remove(rl);
            }
          }
        }
      } else {
        final sel = _selected[hIdx]!;
        if (!sel.remove(lIdx)) sel.add(lIdx);
      }
      _lastClicked = id;
    });
  }

  void _toggleHunk(int hIdx) {
    final hunk = widget.diffFile.hunks[hIdx];
    final changeIndices = [
      for (var i = 0; i < hunk.lines.length; i++)
        if (_isChange(hunk.lines[i])) i,
    ];
    setState(() {
      final sel = _selected[hIdx]!;
      if (sel.length == changeIndices.length) {
        sel.clear();
      } else {
        sel
          ..clear()
          ..addAll(changeIndices);
      }
    });
  }

  void _setAll(bool selectAll) {
    setState(() {
      for (var h = 0; h < widget.diffFile.hunks.length; h++) {
        final sel = _selected[h]!;
        sel.clear();
        if (selectAll) {
          final hunk = widget.diffFile.hunks[h];
          for (var i = 0; i < hunk.lines.length; i++) {
            if (_isChange(hunk.lines[i])) sel.add(i);
          }
        }
      }
    });
  }

  Future<void> _apply({required bool reverse}) async {
    final total = _totalSelected;
    if (total == 0) return;

    if (reverse && !widget.staged) {
      final ok = await showAppConfirmDialog(
        context,
        title: 'Discard selected lines?',
        message:
            'Permanently discard $total selected line'
            '${total == 1 ? '' : 's'} from ${widget.diffFile.path}?',
        confirmLabel: 'Discard',
        destructive: true,
      );
      if (!ok || !mounted) return;
    }

    // Build ONE patch per hunk and apply in descending hunk order so line
    // offsets never drift when earlier hunks are patched.
    final patches = <String>[];
    for (var h = widget.diffFile.hunks.length - 1; h >= 0; h--) {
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
      _submitting = true;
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
          _submitting = false;
          _error = 'Apply failed: $e';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final total = _totalSelected;
    final totalChanged = _totalChanged;
    final canSelect = totalChanged > 0;

    return AppDialog(
      title: widget.staged ? 'Unstage Selected Lines' : 'Stage Selected Lines',
      subtitle: widget.diffFile.path,
      icon: Icons.difference_outlined,
      width: 1000,
      height: 700,
      busy: _submitting,
      dismissible: !_submitting,
      scrollable: false,
      headerTrailing: [
        Text(
          '$total of $totalChanged changed line(s) selected',
          style: TextStyle(fontSize: 12, color: theme.hintColor),
        ),
        const SizedBox(width: 6),
        TextButton(
          onPressed: canSelect && !_submitting ? () => _setAll(true) : null,
          child: const Text('Select All'),
        ),
        TextButton(
          onPressed: canSelect && !_submitting ? () => _setAll(false) : null,
          child: const Text('Select None'),
        ),
      ],
      actions: [
        TextButton(
          onPressed: _submitting ? null : () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        if (!widget.staged)
          AppDestructiveButton(
            label: 'Discard selected',
            onPressed: _submitting || total == 0
                ? null
                : () => _apply(reverse: true),
          ),
        FilledButton.icon(
          icon: Icon(
            widget.staged ? Icons.remove_circle_outline : Icons.playlist_add,
            size: 16,
          ),
          label: Text(
            widget.staged
                ? 'Unstage $total line${total == 1 ? '' : 's'}'
                : 'Stage $total line${total == 1 ? '' : 's'}',
          ),
          onPressed: _submitting || total == 0
              ? null
              : () => _apply(reverse: widget.staged),
        ),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            widget.staged
                ? 'Tick the changes to unstage (click a hunk header to toggle '
                      'the hunk, Shift+click for a range). Unticked changes stay staged.'
                : 'Tick the changes to stage or discard (click a hunk header to '
                      'toggle the hunk, Shift+click for a range). Unticked changes '
                      'stay in your working tree.',
            style: TextStyle(fontSize: 11.5, color: theme.hintColor),
          ),
          const SizedBox(height: 8),
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(AppRadii.control),
              child: AppInsetBox(
                padding: EdgeInsets.zero,
                child: Material(
                  type: MaterialType.transparency,
                  child: _buildDiffList(theme),
                ),
              ),
            ),
          ),
          if (_error != null) ...[
            const SizedBox(height: 8),
            AppInlineMessage(_error!),
          ],
        ],
      ),
    );
  }

  Widget _buildDiffList(ThemeData theme) {
    if (_rows.isEmpty) {
      return const Center(child: Text('No changes.'));
    }
    final isDark = theme.brightness == Brightness.dark;
    final addBg = isDark ? const Color(0x283FB950) : const Color(0x221A7F37);
    final delBg = isDark ? const Color(0x28F85149) : const Color(0x22CF222E);
    final hunkBg = theme.colorScheme.surfaceContainerHighest.withValues(
      alpha: 0.6,
    );
    final gutter = AppTheme.monoStyle(fontSize: 11, color: theme.hintColor);
    final code = AppTheme.monoStyle(fontSize: 12, height: 1.35);

    return ListView.builder(
      itemCount: _rows.length,
      itemExtent: 22,
      itemBuilder: (context, i) {
        final row = _rows[i];
        switch (row) {
          case _HunkRow(:final hunkIndex, :final hunk):
            return InkWell(
              onTap: () => _toggleHunk(hunkIndex),
              child: Container(
                color: hunkBg,
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: Row(
                  children: [
                    StageCheckbox(
                      value: _hunkState(hunkIndex),
                      onChanged: (_) => _toggleHunk(hunkIndex),
                      tooltip: 'Toggle hunk',
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        hunk.header,
                        style: code.copyWith(
                          color: theme.colorScheme.onSurface.withValues(
                            alpha: 0.78,
                          ),
                        ),
                        overflow: TextOverflow.clip,
                        softWrap: false,
                      ),
                    ),
                  ],
                ),
              ),
            );
          case _LineRow(:final hunkIndex, :final lineIndex, :final line):
            final isChange = _isChange(line);
            final selected = _selected[hunkIndex]!.contains(lineIndex);
            final (marker, bg) = switch (line.type) {
              DiffLineType.added => ('+', addBg),
              DiffLineType.removed => ('-', delBg),
              _ => (' ', null),
            };
            final content = Row(
              children: [
                SizedBox(
                  width: 24,
                  child: isChange
                      ? StageCheckbox(
                          value: selected,
                          onChanged: (_) => _toggleLine(hunkIndex, lineIndex),
                        )
                      : null,
                ),
                SizedBox(
                  width: 44,
                  child: Text(
                    '${line.oldLineNumber ?? ''}',
                    textAlign: TextAlign.right,
                    style: gutter,
                  ),
                ),
                SizedBox(
                  width: 44,
                  child: Text(
                    '${line.newLineNumber ?? ''}',
                    textAlign: TextAlign.right,
                    style: gutter,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '$marker ${line.text.replaceAll('\r', '')}',
                    style: code.copyWith(
                      // Unselected changes are dimmed: they stay untouched.
                      color: isChange && !selected ? theme.hintColor : null,
                    ),
                    overflow: TextOverflow.clip,
                    softWrap: false,
                  ),
                ),
              ],
            );
            return Container(
              color: isChange && !selected ? bg?.withAlpha(16) : bg,
              child: isChange
                  ? InkWell(
                      onTap: () => _toggleLine(hunkIndex, lineIndex),
                      child: content,
                    )
                  : content,
            );
        }
      },
    );
  }
}
