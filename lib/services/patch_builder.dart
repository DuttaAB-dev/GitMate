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
      var emitted = false;

      switch (line.type) {
        case DiffLineType.context:
          outLines.add(' ${line.text}');
          oldCount++;
          newCount++;
          emitted = true;
        case DiffLineType.added:
          if (selected) {
            outLines.add('+${line.text}');
            newCount++;
            changedCount++;
            emitted = true;
          } else if (reverse) {
            outLines.add(' ${line.text}');
            oldCount++;
            newCount++;
            emitted = true;
          }
        case DiffLineType.removed:
          if (selected) {
            outLines.add('-${line.text}');
            oldCount++;
            changedCount++;
            emitted = true;
          } else if (!reverse) {
            outLines.add(' ${line.text}');
            oldCount++;
            newCount++;
            emitted = true;
          }
        case DiffLineType.header:
          break;
      }

      if (emitted &&
          i + 1 < hunk.lines.length &&
          hunk.lines[i + 1].type == DiffLineType.header &&
          hunk.lines[i + 1].text.startsWith(r'\ No newline at end of file')) {
        outLines.add(hunk.lines[i + 1].text);
      }
    }

    if (changedCount == 0) return null;

    final isNewFile =
        file.changeKind == DiffChangeKind.added || file.oldPath == '/dev/null';
    final isDeletedFile = file.changeKind == DiffChangeKind.deleted ||
        file.newPath == '/dev/null';
    final oldPath = file.oldPath ?? file.path;
    final newPath = file.newPath ?? file.path;
    final buf = StringBuffer()..writeln('diff --git a/$oldPath b/$newPath');
    if (isNewFile) {
      buf
        ..writeln('new file mode ${file.newMode ?? '100644'}')
        ..writeln('--- /dev/null')
        ..writeln('+++ b/$newPath');
    } else if (isDeletedFile) {
      buf
        ..writeln('deleted file mode ${file.oldMode ?? '100644'}')
        ..writeln('--- a/$oldPath')
        ..writeln('+++ /dev/null');
    } else {
      buf
        ..writeln('--- a/$oldPath')
        ..writeln('+++ b/$newPath');
    }
    buf.writeln(
      '@@ -${hunk.oldStart},$oldCount +${hunk.newStart},$newCount @@',
    );
    for (final l in outLines) {
      buf.writeln(l);
    }
    return buf.toString();
  }
}
