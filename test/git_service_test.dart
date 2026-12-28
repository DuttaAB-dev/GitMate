import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:smart_git_client/models/conflict_models.dart';
import 'package:smart_git_client/services/git_runner.dart';
import 'package:smart_git_client/services/git_service.dart';
import 'package:smart_git_client/state/git_controller.dart';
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

  group('staging many files', () {
    late String repo;
    late _RecordingGitRunner runner;
    late GitService svc;

    setUp(() async {
      repo = p.join(tempRoot.path, 'repo');
      runner = _RecordingGitRunner(
        SystemCommandRunner(executableName: 'git'),
        [],
      );
      svc = GitService(runner: runner);
      await svc.init(repo, initialBranch: 'main');
      await _configureIdentity(svc, repo);
      await File(p.join(repo, 'gone.txt')).writeAsString('bye\n');
      await File(p.join(repo, 'edit.txt')).writeAsString('old\n');
      await svc.stageAll(repo);
      await svc.commit(repo, message: 'Base');
    });

    int writers() =>
        runner.recordedArgs.where((a) => a.first == 'hash-object').length;

    Future<void> stagesLarge(
      Future<void> Function(List<String> paths) stage,
    ) async {
      await File(p.join(repo, 'gone.txt')).delete();
      await File(p.join(repo, 'edit.txt')).writeAsString('new\n');
      const size = GitService.parallelStageBytes ~/ 4;
      final names = ['a b.bin', 'ü.bin', '"quoted".bin', 'c.bin', 'd.bin', 'e.bin'];
      for (final (i, name) in names.indexed) {
        await File(p.join(repo, name)).writeAsBytes(List.filled(size, i));
      }
      // The link's target must not be read into the repository.
      final outside = File(p.join(tempRoot.path, 'outside.txt'));
      await outside.writeAsString('outside the repository\n');
      await Link(p.join(repo, 'link')).create(outside.path);

      await File(
        p.join(repo, '.git', 'info', 'exclude'),
      ).writeAsString('ignored.txt\n');
      await File(p.join(repo, 'ignored.txt')).writeAsString('ignored\n');

      await stage(['gone.txt', 'edit.txt', 'link', ...names]);

      if (Platform.numberOfProcessors > 2) expect(writers(), greaterThan(1));
      final (_, files) = await svc.status(repo);
      expect(
        {for (final f in files) f.path: '${f.indexStatus}${f.worktreeStatus}'},
        {
          'gone.txt': 'D.',
          'edit.txt': 'M.',
          'link': 'A.',
          for (final name in names) name: 'A.',
        },
      );
      for (final path in [outside.path, 'ignored.txt']) {
        final oid = await runner.run(
          ['hash-object', path],
          workingDirectory: repo,
        );
        final found = await runner.run(
          ['cat-file', '-e', oid.stdout.trim()],
          workingDirectory: repo,
          allowedExitCodes: const {0, 1, 128},
        );
        expect(found.exitCode, isNot(0), reason: path);
      }
    }

    test(
      'large selections are written in parallel and staged exactly',
      () => stagesLarge((paths) => svc.stage(repo, paths)),
    );

    test(
      'stageAll writes large files in parallel and stages them exactly',
      () => stagesLarge((_) => svc.stageAll(repo)),
    );

    test('small selections use git add alone', () async {
      for (var i = 0; i < 60; i++) {
        await File(p.join(repo, 'f$i.txt')).writeAsString('$i\n');
      }
      await svc.stage(repo, [for (var i = 0; i < 60; i++) 'f$i.txt']);
      expect(writers(), 0);
      final (_, files) = await svc.status(repo);
      expect(files, hasLength(60));
      expect(files.every((f) => f.stageState == true), isTrue);
    });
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

  test('renameDetection toggles -M vs --no-renames in diffCommit, diffRange, changedFiles', () async {
    final repo = p.join(tempRoot.path, 'rename_repo');
    await git.init(repo, initialBranch: 'main');
    await _configureIdentity(git, repo);

    await File(p.join(repo, 'old.txt')).writeAsString('line1\nline2\nline3\n');
    await git.stageAll(repo);
    await git.commit(repo, message: 'Add old');
    final sha1 = (await git.log(repo)).single.sha;

    await File(p.join(repo, 'old.txt')).rename(p.join(repo, 'new.txt'));
    await git.stageAll(repo);
    await git.commit(repo, message: 'Rename old to new');
    final sha2 = (await git.log(repo)).first.sha;

    // Rename detection ON
    final changedOn = await git.changedFiles(repo, sha2, renameDetection: true);
    expect(changedOn.single.status, startsWith('R'));
    final commitDiffOn = await git.diffCommit(repo, sha2, renameDetection: true);
    expect(commitDiffOn.raw, contains('rename from old.txt'));
    final rangeDiffOn = await git.diffRange(repo, sha1, sha2, renameDetection: true);
    expect(rangeDiffOn.raw, contains('rename from old.txt'));

    // Rename detection OFF
    final changedOff = await git.changedFiles(repo, sha2, renameDetection: false);
    expect(changedOff.map((f) => f.status).toSet(), {'D', 'A'});
    final commitDiffOff = await git.diffCommit(repo, sha2, renameDetection: false);
    expect(commitDiffOff.raw, isNot(contains('rename from old.txt')));
    final rangeDiffOff = await git.diffRange(repo, sha1, sha2, renameDetection: false);
    expect(rangeDiffOff.raw, isNot(contains('rename from old.txt')));
  });

  test('status passes --ignore-submodules=all when ignoreSubmodules is true', () async {
    final recordedArgs = <List<String>>[];
    final spyRunner = _RecordingGitRunner(
      SystemCommandRunner(executableName: 'git'),
      recordedArgs,
    );
    final spyGit = GitService(runner: spyRunner);
    final repo = p.join(tempRoot.path, 'sub_repo');
    await spyGit.init(repo, initialBranch: 'main');

    recordedArgs.clear();
    await spyGit.status(repo, ignoreSubmodules: false);
    expect(recordedArgs.single, isNot(contains('--ignore-submodules=all')));

    recordedArgs.clear();
    await spyGit.status(repo, ignoreSubmodules: true);
    expect(recordedArgs.single, contains('--ignore-submodules=all'));
  });

  test('resolveConflictPaths handles deleted-by-them and deleted-by-us via resolveByDelete', () async {
    Future<void> runGit(String repo, List<String> args) async {
      await git.runner.run(args, workingDirectory: repo);
    }

    Future<String> setupModifyDeleteConflict({
      required String name,
      required bool deleteOnOurs,
    }) async {
      final repo = p.join(tempRoot.path, name);
      await git.init(repo, initialBranch: 'main');
      await _configureIdentity(git, repo);
      final file = File(p.join(repo, 'conflict.txt'));
      await file.writeAsString('base\n');
      await git.stageAll(repo);
      await git.commit(repo, message: 'base');

      await git.createBranch(repo, 'feature', checkout: true);
      if (deleteOnOurs) {
        await file.writeAsString('modified on feature\n');
      } else {
        await file.delete();
      }
      await git.stageAll(repo);
      await git.commit(repo, message: 'feature change');

      await runGit(repo, ['checkout', 'main']);
      if (deleteOnOurs) {
        await file.delete();
      } else {
        await file.writeAsString('modified on main\n');
      }
      await git.stageAll(repo);
      await git.commit(repo, message: 'main change');

      try {
        await runGit(repo, ['merge', 'feature']);
      } catch (_) {
        // Expected merge conflict.
      }
      return repo;
    }

    final controller = GitController(gitService: git);

    // Deleted by them (UD): Use Theirs deletes file; Use Ours keeps file.
    final repoUdTheirs = await setupModifyDeleteConflict(
      name: 'ud_theirs',
      deleteOnOurs: false,
    );
    final tabUdTheirs = RepoTabState(repoRoot: repoUdTheirs);
    await controller.refreshTab(tabUdTheirs);
    await controller.resolveConflictPaths(
      tabUdTheirs,
      ['conflict.txt'],
      GitConflictAccept.theirs,
    );
    expect(File(p.join(repoUdTheirs, 'conflict.txt')).existsSync(), isFalse);
    expect(tabUdTheirs.files.where((f) => f.isConflicted), isEmpty);

    final repoUdOurs = await setupModifyDeleteConflict(
      name: 'ud_ours',
      deleteOnOurs: false,
    );
    final tabUdOurs = RepoTabState(repoRoot: repoUdOurs);
    await controller.refreshTab(tabUdOurs);
    await controller.resolveConflictPaths(
      tabUdOurs,
      ['conflict.txt'],
      GitConflictAccept.ours,
    );
    expect(File(p.join(repoUdOurs, 'conflict.txt')).existsSync(), isTrue);
    expect(tabUdOurs.files.where((f) => f.isConflicted), isEmpty);

    // Deleted by us (DU): Use Ours deletes file; Use Theirs keeps file.
    final repoDuOurs = await setupModifyDeleteConflict(
      name: 'du_ours',
      deleteOnOurs: true,
    );
    final tabDuOurs = RepoTabState(repoRoot: repoDuOurs);
    await controller.refreshTab(tabDuOurs);
    await controller.resolveConflictPaths(
      tabDuOurs,
      ['conflict.txt'],
      GitConflictAccept.ours,
    );
    expect(File(p.join(repoDuOurs, 'conflict.txt')).existsSync(), isFalse);
    expect(tabDuOurs.files.where((f) => f.isConflicted), isEmpty);

    final repoDuTheirs = await setupModifyDeleteConflict(
      name: 'du_theirs',
      deleteOnOurs: true,
    );
    final tabDuTheirs = RepoTabState(repoRoot: repoDuTheirs);
    await controller.refreshTab(tabDuTheirs);
    await controller.resolveConflictPaths(
      tabDuTheirs,
      ['conflict.txt'],
      GitConflictAccept.theirs,
    );
    expect(File(p.join(repoDuTheirs, 'conflict.txt')).existsSync(), isTrue);
    expect(tabDuTheirs.files.where((f) => f.isConflicted), isEmpty);
  });
}

class _RecordingGitRunner extends _IsolatedGitRunner {
  _RecordingGitRunner(super.runner, this.recordedArgs);
  final List<List<String>> recordedArgs;

  @override
  Future<CommandResult> run(
    List<String> args, {
    String? workingDirectory,
    String? stdin,
    bool readOnly = false,
    bool isDiff = false,
    Set<int> allowedExitCodes = const {0},
    Map<String, String>? environment,
    void Function(GitProgress)? onProgress,
    void Function(String)? onStderrLine,
    CommandCancelToken? cancelToken,
    String? editor,
    Duration? timeout,
  }) {
    recordedArgs.add(List.of(args));
    return super.run(
      args,
      workingDirectory: workingDirectory,
      stdin: stdin,
      readOnly: readOnly,
      isDiff: isDiff,
      allowedExitCodes: allowedExitCodes,
      environment: environment,
      onProgress: onProgress,
      onStderrLine: onStderrLine,
      cancelToken: cancelToken,
      editor: editor,
      timeout: timeout,
    );
  }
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
