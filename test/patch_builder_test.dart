import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:smart_git_client/services/git_runner.dart';
import 'package:smart_git_client/services/git_service.dart';
import 'package:smart_git_client/services/patch_builder.dart';
import 'package:smart_vcs_kit/smart_vcs_kit.dart';

class _IsolatedGitRunner extends GitRunner {
  _IsolatedGitRunner() : super(runner: SystemCommandRunner(executableName: 'git'));

  @override
  Map<String, String> buildEnvironment({
    bool readOnly = false,
    String? editor,
    Map<String, String>? extra,
  }) => {
    ...super.buildEnvironment(readOnly: readOnly, editor: editor, extra: extra),
    'GIT_CONFIG_GLOBAL': '/dev/null',
    'GIT_CONFIG_NOSYSTEM': '1',
  };
}

Future<void> _initRepo(GitService git, String repo) async {
  await git.init(repo, initialBranch: 'main');
  await git.setConfig(repo, 'user.name', 'Test', scope: 'local');
  await git.setConfig(repo, 'user.email', 't@e.st', scope: 'local');
}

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

  group('PatchBuilder real-git apply', () {
    late Directory tempRoot;
    late GitService git;

    setUp(() async {
      tempRoot = await Directory.systemTemp.createTemp('smart_git_patch_');
      git = GitService(runner: _IsolatedGitRunner());
    });

    tearDown(() async {
      await tempRoot.delete(recursive: true);
    });

    test('applies partial lines of a modified file and unstages part', () async {
      final repo = p.join(tempRoot.path, 'repo');
      await _initRepo(git, repo);
      final f = File(p.join(repo, 'a.txt'));
      await f.writeAsString('l1\nl2\nl3\nl4\n');
      await git.stageAll(repo);
      await git.commit(repo, message: 'base');

      await f.writeAsString('l1\nl2_mod\nl3_mod\nl4\n');
      final diff = await git.diffWorktree(repo, path: 'a.txt');
      final df = diff.files.single;
      final hunk = df.hunks.single;
      // Select only the first removed and first added line (l2 -> l2_mod)
      final firstRem = hunk.lines.indexWhere((l) => l.text == 'l2');
      final firstAdd = hunk.lines.indexWhere((l) => l.text == 'l2_mod');
      final patch = PatchBuilder.buildLinePatch(df, hunk, {firstRem, firstAdd});
      expect(patch, isNotNull);
      await git.applyPatch(repo, patch!, cached: true);

      final stagedAfter = await git.diffStaged(repo, path: 'a.txt');
      expect(stagedAfter.raw, contains('+l2_mod'));
      expect(stagedAfter.raw, isNot(contains('+l3_mod')));

      // Now unstage only l2_mod using reverse patch.
      final sf = stagedAfter.files.single;
      final sh = sf.hunks.single;
      final sRem = sh.lines.indexWhere((l) => l.text == 'l2');
      final sAdd = sh.lines.indexWhere((l) => l.text == 'l2_mod');
      final unstagePatch = PatchBuilder.buildLinePatch(
        sf,
        sh,
        {sRem, sAdd},
        reverse: true,
      );
      expect(unstagePatch, isNotNull);
      await git.applyPatch(repo, unstagePatch!, cached: true, reverse: true);

      final stagedFinal = await git.diffStaged(repo, path: 'a.txt');
      expect(stagedFinal.files, isEmpty);
    });

    test('applies one hunk of a multi-hunk file', () async {
      final repo = p.join(tempRoot.path, 'repo');
      await _initRepo(git, repo);
      final f = File(p.join(repo, 'multi.txt'));
      final base = '${List.generate(20, (i) => 'line${i + 1}').join('\n')}\n';
      await f.writeAsString(base);
      await git.stageAll(repo);
      await git.commit(repo, message: 'base');

      final mod = base
          .replaceFirst('line2\n', 'line2_mod\n')
          .replaceFirst('line18\n', 'line18_mod\n');
      await f.writeAsString(mod);

      final diff = await git.diffWorktree(repo, path: 'multi.txt');
      final df = diff.files.single;
      expect(df.hunks, hasLength(2));
      final patch = PatchBuilder.buildHunkPatch(df, df.hunks.first);
      expect(patch, isNotNull);
      await git.applyPatch(repo, patch!, cached: true);

      final staged = await git.diffStaged(repo, path: 'multi.txt');
      expect(staged.raw, contains('+line2_mod'));
      expect(staged.raw, isNot(contains('+line18_mod')));
    });

    test('applies selected lines of an untracked new file', () async {
      final repo = p.join(tempRoot.path, 'repo');
      await _initRepo(git, repo);
      await File(p.join(repo, 'init.txt')).writeAsString('init\n');
      await git.stageAll(repo);
      await git.commit(repo, message: 'base');

      await File(p.join(repo, 'new.txt')).writeAsString('a\nb\nc\n');
      final diff = await git.diffUntracked(repo, 'new.txt');
      final df = diff.files.single;
      final hunk = df.hunks.single;
      final patch = PatchBuilder.buildLinePatch(df, hunk, {0, 2});
      expect(patch, isNotNull);
      expect(patch, contains('new file mode'));
      expect(patch, contains('--- /dev/null'));
      await git.applyPatch(repo, patch!, cached: true);

      final staged = await git.diffStaged(repo, path: 'new.txt');
      expect(staged.raw, contains('+a'));
      expect(staged.raw, contains('+c'));
      expect(staged.raw, isNot(contains('+b')));
    });

    test('applies deleted file patch', () async {
      final repo = p.join(tempRoot.path, 'repo');
      await _initRepo(git, repo);
      final f = File(p.join(repo, 'del.txt'));
      await f.writeAsString('bye\n');
      await git.stageAll(repo);
      await git.commit(repo, message: 'base');

      await f.delete();
      final diff = await git.diffWorktree(repo, path: 'del.txt');
      final df = diff.files.single;
      final patch = PatchBuilder.buildHunkPatch(df, df.hunks.single);
      expect(patch, isNotNull);
      expect(patch, contains('deleted file mode'));
      expect(patch, contains('+++ /dev/null'));
      await git.applyPatch(repo, patch!, cached: true);

      final (_, files) = await git.status(repo);
      final del = files.singleWhere((s) => s.path == 'del.txt');
      expect(del.indexStatus, 'D');
    });

    test('applies change to last line with no trailing newline', () async {
      final repo = p.join(tempRoot.path, 'repo');
      await _initRepo(git, repo);
      final f = File(p.join(repo, 'nonl.txt'));
      await f.writeAsString('hello');
      await git.stageAll(repo);
      await git.commit(repo, message: 'base');

      await f.writeAsString('world');
      final diff = await git.diffWorktree(repo, path: 'nonl.txt');
      final df = diff.files.single;
      final patch = PatchBuilder.buildHunkPatch(df, df.hunks.single);
      expect(patch, isNotNull);
      expect(patch, contains(r'\ No newline at end of file'));
      await git.applyPatch(repo, patch!, cached: true);

      final staged = await git.diffStaged(repo, path: 'nonl.txt');
      expect(staged.raw, contains('-hello'));
      expect(staged.raw, contains('+world'));
      expect(staged.raw, contains(r'\ No newline at end of file'));
    });
  });
}
