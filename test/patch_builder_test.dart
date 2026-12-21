import 'package:flutter_test/flutter_test.dart';
import 'package:smart_git_client/services/patch_builder.dart';
import 'package:smart_vcs_kit/smart_vcs_kit.dart';

void main() {
  const file = DiffFile(
    path: 'a.txt',
    oldPath: 'a.txt',
    newPath: 'a.txt',
    hunks: [
      DiffHunk(
        header: '@@ -1,4 +1,4 @@',
        oldStart: 1,
        oldCount: 4,
        newStart: 1,
        newCount: 4,
        lines: [
          DiffLine(type: DiffLineType.context, text: 'line1'),
          DiffLine(type: DiffLineType.removed, text: 'old2'),
          DiffLine(type: DiffLineType.removed, text: 'old3'),
          DiffLine(type: DiffLineType.added, text: 'new2'),
          DiffLine(type: DiffLineType.added, text: 'new3'),
          DiffLine(type: DiffLineType.context, text: 'line4'),
        ],
      ),
    ],
  );

  test('buildHunkPatch includes all changed lines', () {
    final patch = PatchBuilder.buildHunkPatch(file, file.hunks.first);
    expect(patch, contains('diff --git a/a.txt b/a.txt'));
    expect(patch, contains('@@ -1,4 +1,4 @@'));
    expect(patch, contains('-old2'));
    expect(patch, contains('-old3'));
    expect(patch, contains('+new2'));
    expect(patch, contains('+new3'));
  });

  test('forward partial patch turns unselected - into context and drops +', () {
    final patch = PatchBuilder.buildLinePatch(
      file,
      file.hunks.first,
      {1, 3}, // select -old2 and +new2 only
    );
    expect(patch, isNotNull);
    expect(patch, contains('@@ -1,4 +1,4 @@'));
    expect(patch, contains('-old2'));
    expect(patch, contains(' old3'));
    expect(patch, contains('+new2'));
    expect(patch, isNot(contains('new3')));
  });

  test('forward partial patch recomputes counts when only + is selected', () {
    final patch = PatchBuilder.buildLinePatch(
      file,
      file.hunks.first,
      {3}, // only +new2
    );
    expect(patch, isNotNull);
    // old: line1, old2(ctx), old3(ctx), line4 = 4
    // new: line1, old2(ctx), old3(ctx), new2(+), line4 = 5
    expect(patch, contains('@@ -1,4 +1,5 @@'));
    expect(patch, contains(' old2'));
    expect(patch, contains(' old3'));
    expect(patch, contains('+new2'));
  });

  test('reverse partial patch turns unselected + into context and drops -', () {
    final patch = PatchBuilder.buildLinePatch(
      file,
      file.hunks.first,
      {4}, // unstage/discard only +new3
      reverse: true,
    );
    expect(patch, isNotNull);
    // old: line1, new2(ctx), line4 = 3
    // new: line1, new2(ctx), new3(+), line4 = 4
    expect(patch, contains('@@ -1,3 +1,4 @@'));
    expect(patch, contains(' new2'));
    expect(patch, contains('+new3'));
    expect(patch, isNot(contains('old2')));
  });

  test('returns null when no changed line is selected', () {
    final patch = PatchBuilder.buildLinePatch(
      file,
      file.hunks.first,
      {0}, // context line
    );
    expect(patch, isNull);
  });
}
