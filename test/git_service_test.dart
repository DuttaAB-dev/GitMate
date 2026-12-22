import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:smart_git_client/services/git_runner.dart';
import 'package:smart_git_client/services/git_service.dart';
import 'package:smart_vcs_kit/smart_vcs_kit.dart';

Future<void> _configureIdentity(GitService svc, String repo) async {
  await svc.setConfig(repo, 'user.name', 'Test', scope: 'local');
  await svc.setConfig(repo, 'user.email', 't@e.st', scope: 'local');
}

void main() {
  late Directory tempRoot;
  late GitService git;

  setUp(() async {
    tempRoot = await Directory.systemTemp.createTemp('smart_git_service_');
    final envRunner = SystemCommandRunner(executableName: 'git');
    git = GitService(
      runner: _IsolatedGitRunner(envRunner),
    );
  });

  tearDown(() async {
    await tempRoot.delete(recursive: true);
  });

  test('init, stage, commit, log, and partial applyPatch --cached', () async {
    final repo = p.join(tempRoot.path, 'repo');
    await git.init(repo, initialBranch: 'main');
    await _configureIdentity(git, repo);

    final file = File(p.join(repo, 'a.txt'));
    await file.writeAsString('line1\nline2\n');
    await git.stage(repo, ['a.txt']);
    await git.commit(repo, message: 'Initial commit');

    final commits1 = await git.log(repo);
    expect(commits1, hasLength(1));
    expect(commits1.single.subject, 'Initial commit');

    // Modify two lines, partially stage one via patch.
    await file.writeAsString('line1_mod\nline2_mod\n');
    const patch = '''
diff --git a/a.txt b/a.txt
--- a/a.txt
+++ b/a.txt
@@ -1,2 +1,2 @@
-line1
+line1_mod
 line2
''';
    await git.applyPatch(repo, patch, cached: true);

    final (_, files) = await git.status(repo);
    expect(files.single.indexStatus, 'M');
    expect(files.single.worktreeStatus, 'M');
    expect(files.single.stageState, isNull);

    await git.unstage(repo, ['a.txt']);
    final (_, afterUnstage) = await git.status(repo);
    expect(afterUnstage.single.stageState, isFalse);
  });

  test('diffUntracked handles exit code 1 and rename detected in status', () async {
    final repo = p.join(tempRoot.path, 'repo');
    await git.init(repo, initialBranch: 'main');
    await _configureIdentity(git, repo);

    await File(p.join(repo, 'old.txt')).writeAsString('hello world\n');
    await git.stageAll(repo);
    await git.commit(repo, message: 'Add old');

    // Untracked diff
    await File(p.join(repo, 'new_untracked.txt')).writeAsString('abc\ndef\n');
    final uDiff = await git.diffUntracked(repo, 'new_untracked.txt');
    expect(uDiff.files, hasLength(1));
    expect(uDiff.raw, contains('+abc'));

    // Rename detection
    await File(p.join(repo, 'old.txt')).rename(p.join(repo, 'renamed.txt'));
    await git.stageAll(repo);
    final (_, files) = await git.status(repo);
    final renamed = files.firstWhere((f) => f.path == 'renamed.txt');
    expect(renamed.indexStatus, 'R');
    expect(renamed.origPath, 'old.txt');
  });

  test('branch, switch, bare remote clone, push, fetch ahead/behind', () async {
    final bare = p.join(tempRoot.path, 'remote.git');
    final clone1 = p.join(tempRoot.path, 'c1');
    final clone2 = p.join(tempRoot.path, 'c2');

    await git.init(bare, bare: true, initialBranch: 'main');
    await git.clone(bare, clone1);
    await _configureIdentity(git, clone1);
    await File(p.join(clone1, 'README.md')).writeAsString('# Hello\n');
    await git.stageAll(clone1);
    await git.commit(clone1, message: 'Init README');
    await git.push(clone1, remote: 'origin', refspec: 'main', setUpstream: true);

    await git.clone(bare, clone2);
    await _configureIdentity(git, clone2);

    // Advance clone1 and push
    await File(p.join(clone1, 'README.md')).writeAsString('# Hello v2\n');
    await git.stageAll(clone1);
    await git.commit(clone1, message: 'Update README');
    await git.push(clone1);

    // Fetch in clone2 and check behind count
    await git.fetch(clone2, remote: 'origin');
    final (branch2, _) = await git.status(clone2);
    expect(branch2.behind, 1);
    expect(branch2.ahead, 0);

    // Pull fast-forward
    await git.pull(clone2, mode: PullMode.ffOnly);
    final (branch2After, _) = await git.status(clone2);
    expect(branch2After.behind, 0);

    // Branch & switch
    await git.createBranch(clone2, 'feature', checkout: true);
    expect(await git.currentBranch(clone2), 'feature');
  });

  test('discard handles unstaged, staged, staged+modified, staged new, and untracked files', () async {
    final repo = p.join(tempRoot.path, 'discard_repo');
    await git.init(repo, initialBranch: 'main');
    await _configureIdentity(git, repo);

    final fUnstaged = File(p.join(repo, 'unstaged.txt'));
    final fStaged = File(p.join(repo, 'staged.txt'));
    final fBoth = File(p.join(repo, 'both.txt'));
    await fUnstaged.writeAsString('base\n');
    await fStaged.writeAsString('base\n');
    await fBoth.writeAsString('base\n');
    await git.stageAll(repo);
    await git.commit(repo, message: 'base');

    // 1. Unstaged modification
    await fUnstaged.writeAsString('edited\n');
    // 2. Staged modification
    await fStaged.writeAsString('staged edit\n');
    await git.stage(repo, ['staged.txt']);
    // 3. Staged modification + further unstaged edit
    await fBoth.writeAsString('staged edit\n');
    await git.stage(repo, ['both.txt']);
    await fBoth.writeAsString('further edit\n');
    // 4. Staged new file
    final fNew = File(p.join(repo, 'new_staged.txt'));
    await fNew.writeAsString('new content\n');
    await git.stage(repo, ['new_staged.txt']);
    // 5. Untracked file
    final fUntracked = File(p.join(repo, 'untracked.txt'));
    await fUntracked.writeAsString('temp\n');

    await git.discard(
      repo,
      ['unstaged.txt', 'staged.txt', 'both.txt', 'new_staged.txt'],
      untrackedPaths: ['untracked.txt'],
    );

    final (_, files) = await git.status(repo);
    expect(files, isEmpty);
    expect(await fUnstaged.readAsString(), 'base\n');
    expect(await fStaged.readAsString(), 'base\n');
    expect(await fBoth.readAsString(), 'base\n');
    expect(await fNew.exists(), isFalse);
    expect(await fUntracked.exists(), isFalse);
  });

  test('diffRange with empty revB diffs revA against working tree', () async {
    final repo = p.join(tempRoot.path, 'diffrange_repo');
    await git.init(repo, initialBranch: 'main');
    await _configureIdentity(git, repo);

    final file = File(p.join(repo, 'a.txt'));
    await file.writeAsString('v1\n');
    await git.stageAll(repo);
    await git.commit(repo, message: 'v1');
    final headSha = (await git.log(repo)).single.sha;

    await file.writeAsString('v2\n');
    final diff = await git.diffRange(repo, headSha, '');
    expect(diff.files, hasLength(1));
    expect(diff.raw, contains('-v1'));
    expect(diff.raw, contains('+v2'));
  });
}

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
