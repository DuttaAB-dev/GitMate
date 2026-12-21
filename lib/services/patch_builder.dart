import 'package:smart_vcs_kit/smart_vcs_kit.dart';

/// Builds valid unified diff patches from selected hunks or lines for
/// `git apply --cached` (stage), `--cached -R` (unstage), or `-R` (discard).
class PatchBuilder {
  const PatchBuilder._();

  /// Builds a patch containing a single [hunk] of [file].
  static String? buildHunkPatch(DiffFile file, DiffHunk hunk) {
    final indices = <int>{
      for (var i = 0; i < hunk.lines.length; i++)
        if (hunk.lines[i].type == DiffLineType.added ||
            hunk.lines[i].type == DiffLineType.removed)
          i,
    };
    return buildLinePatch(file, hunk, indices);
  }

  /// Builds a patch from [selectedLineIndices] within [hunk].
  ///
  /// For forward/staging patches (`reverse == false`):
  /// - Selected `+` lines remain `+`
  /// - Selected `-` lines remain `-`
  /// - Unselected `-` lines become context (` `)
  /// - Unselected `+` lines are dropped
  ///
  /// For reverse patches (`reverse == true`, used with `git apply -R` to
  /// unstage or discard lines from the target tree):
  /// - Selected `+` lines remain `+`
  /// - Selected `-` lines remain `-`
  /// - Unselected `+` lines become context (` `)
  /// - Unselected `-` lines are dropped
  ///
  /// Returns `null` if no changed line is selected.
  static String? buildLinePatch(
    DiffFile file,
    DiffHunk hunk,
    Set<int> selectedLineIndices, {
    bool reverse = false,
  }) {
    final outLines = <String>[];
    var oldCount = 0;
    var newCount = 0;
    var changedCount = 0;

    for (var i = 0; i < hunk.lines.length; i++) {
      final line = hunk.lines[i];
      final selected = selectedLineIndices.contains(i);

      switch (line.type) {
        case DiffLineType.context:
          outLines.add(' ${line.text}');
          oldCount++;
          newCount++;
        case DiffLineType.added:
          if (selected) {
            outLines.add('+${line.text}');
            newCount++;
            changedCount++;
          } else if (reverse) {
            outLines.add(' ${line.text}');
            oldCount++;
            newCount++;
          }
        case DiffLineType.removed:
          if (selected) {
            outLines.add('-${line.text}');
            oldCount++;
            changedCount++;
          } else if (!reverse) {
            outLines.add(' ${line.text}');
            oldCount++;
            newCount++;
          }
        case DiffLineType.header:
          break;
      }
    }

    if (changedCount == 0) return null;

    final oldPath = file.oldPath ?? file.path;
    final newPath = file.newPath ?? file.path;
    final buf = StringBuffer()
      ..writeln('diff --git a/$oldPath b/$newPath')
      ..writeln('--- a/$oldPath')
      ..writeln('+++ b/$newPath')
      ..writeln(
        '@@ -${hunk.oldStart},$oldCount +${hunk.newStart},$newCount @@',
      );
    for (final l in outLines) {
      buf.writeln(l);
    }
    return buf.toString();
  }
}
