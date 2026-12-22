import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:smart_git_client/services/git_runner.dart';
import 'package:smart_git_client/services/git_service.dart';
import 'package:smart_git_client/services/patch_builder.dart';
import 'package:smart_vcs_kit/smart_vcs_kit.dart';

class _IsolatedGitRunner extends GitRunner {
  _IsolatedGitRunner(CommandRunner runner) : super(runner: runner);

  @override
  Map<String, String> buildEnvironment({
    bool readOnly = false,
    String? editor,
    Map<String, String>? extra,
  }) {
    return {
      ...super.buildEnvironment(readOnly: readOnly, editor: editor, extra: extra),
      'GIT_CONFIG_GLOBAL': '/dev/null',
      'GIT_CONFIG_NOSYSTEM': '1',
    };
  }
}

void main() {
  late Directory tempRoot;
  late GitService git;

  setUp(() async {
    tempRoot = await Directory.systemTemp.createTemp('smart_git_stage_lines_');
    git = GitService(
      runner: _IsolatedGitRunner(SystemCommandRunner(executableName: 'git')),
    );
  });

  tearDown(() async {
    await tempRoot.delete(recursive: true);
  });

  test('stage non-contiguous lines across two hunks in descending order', () async {
    final repo = p.join(tempRoot.path, 'repo');
    await git.init(repo, initialBranch: 'main');
    await git.setConfig(repo, 'user.name', 'Test', scope: 'local');
    await git.setConfig(repo, 'user.email', 't@e.st', scope: 'local');

    final original = '${List.generate(30, (i) => 'line${i + 1}').join('\n')}\n';
    final file = File(p.join(repo, 'multi.txt'));
    await file.writeAsString(original);
    await git.stage(repo, ['multi.txt']);
    await git.commit(repo, message: 'Initial');

    // Modify two widely separated regions so git produces two distinct hunks.
    final lines = original.split('\n')..removeLast();
    lines[1] = 'line2-A';
    lines[2] = 'line3-skip';
    lines[25] = 'line26-skip';
    lines[26] = 'line27-B';
    await file.writeAsString('${lines.join('\n')}\n');

    final diff = await git.diffWorktree(repo, path: 'multi.txt');
    final diffFile = diff.files.single;
    expect(diffFile.hunks.length, 2);

    // Select only the first added line in hunk 0 ("line2-A") and the second
    // added line in hunk 1 ("line27-B") — non-contiguous across two hunks.
    final sel0 = <int>{
      for (var i = 0; i < diffFile.hunks[0].lines.length; i++)
        if (diffFile.hunks[0].lines[i].type == DiffLineType.added &&
            diffFile.hunks[0].lines[i].text == 'line2-A')
          i,
    };
    final sel1 = <int>{
      for (var i = 0; i < diffFile.hunks[1].lines.length; i++)
        if (diffFile.hunks[1].lines[i].type == DiffLineType.added &&
            diffFile.hunks[1].lines[i].text == 'line27-B')
          i,
    };
    expect(sel0, hasLength(1));
    expect(sel1, hasLength(1));

    // Apply in descending hunk order, matching StageLinesDialog._apply.
    final selections = [sel0, sel1];
    final patches = <String>[];
    for (var h = diffFile.hunks.length - 1; h >= 0; h--) {
      final patch = PatchBuilder.buildLinePatch(
        diffFile,
        diffFile.hunks[h],
        selections[h],
        reverse: false,
      );
      if (patch != null) patches.add(patch);
    }
    expect(patches, hasLength(2));

    for (final patch in patches) {
      await git.applyPatch(repo, patch, cached: true, reverse: false);
    }

    final stagedDiff = await git.diffStaged(repo, path: 'multi.txt');
    final stagedText = stagedDiff.raw;
    expect(stagedText, contains('+line2-A'));
    expect(stagedText, contains('+line27-B'));
    expect(stagedText, isNot(contains('+line3-skip')));
    expect(stagedText, isNot(contains('+line26-skip')));

    // Unselected changes stay in the working tree diff.
    final unstagedDiff = await git.diffWorktree(repo, path: 'multi.txt');
    final unstagedText = unstagedDiff.raw;
    expect(unstagedText, contains('+line3-skip'));
    expect(unstagedText, contains('+line26-skip'));
  });
}
