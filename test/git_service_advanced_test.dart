import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:smart_git_client/models/git_models.dart';
import 'package:smart_git_client/services/git_credentials.dart';
import 'package:smart_git_client/services/git_exception.dart';
import 'package:smart_git_client/services/git_runner.dart';
import 'package:smart_git_client/services/git_service.dart';
import 'package:smart_git_client/services/git_service_advanced.dart';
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
  late Directory tempRoot;
  late GitService git;

  setUp(() async {
    tempRoot = await Directory.systemTemp.createTemp('smart_git_adv_');
    git = GitService(runner: _IsolatedGitRunner());
  });

  tearDown(() async {
    await tempRoot.delete(recursive: true);
  });

  test('merge conflict, conflictVersions, resolve, commit', () async {
    final repo = p.join(tempRoot.path, 'repo');
    await _initRepo(git, repo);

    final f = File(p.join(repo, 'file.txt'));
    await f.writeAsString('base\n');
    await git.stageAll(repo);
    await git.commit(repo, message: 'base');

    await git.createBranch(repo, 'side', checkout: true);
    await f.writeAsString('theirs\n');
    await git.stageAll(repo);
    await git.commit(repo, message: 'side change');

    await git.checkout(repo, 'main');
    await f.writeAsString('ours\n');
    await git.stageAll(repo);
    await git.commit(repo, message: 'main change');

    await expectLater(
      git.merge(repo, 'side'),
      throwsA(
        isA<GitException>().having(
          (e) => e.kind,
          'kind',
          GitErrorKind.mergeConflict,
        ),
      ),
    );

    final op = await git.operationState(repo);
    expect(op.kind, RepoOperationKind.merging);

    final versions = await git.conflictVersions(repo, 'file.txt');
    expect(versions.base?.trim(), 'base');
    expect(versions.ours?.trim(), 'ours');
    expect(versions.theirs?.trim(), 'theirs');

    await git.resolveUseTheirs(repo, 'file.txt');
    await git.commit(repo, message: 'Resolve conflict');
    expect((await git.operationState(repo)).kind, RepoOperationKind.none);
  });

  test('interactive rebase squashes 3 commits into 1 and rewords', () async {
    final repo = p.join(tempRoot.path, 'repo');
    await _initRepo(git, repo);

    final f = File(p.join(repo, 'a.txt'));
    await f.writeAsString('0\n');
    await git.stageAll(repo);
    await git.commit(repo, message: 'root');
    final rootSha = (await git.log(repo)).single.sha;

    for (var i = 1; i <= 3; i++) {
      await f.writeAsString('$i\n');
      await git.stageAll(repo);
      await git.commit(repo, message: 'c$i');
    }

    final toSquash = (await git.log(repo)).take(3).toList().reversed.toList();
    await git.interactiveRebase(repo, rootSha, [
      RebaseTodoItem(
        action: RebaseTodoAction.reword,
        sha: toSquash[0].sha,
        subject: toSquash[0].subject,
        newMessage: 'Combined commit',
      ),
      RebaseTodoItem(
        action: RebaseTodoAction.fixup,
        sha: toSquash[1].sha,
        subject: toSquash[1].subject,
      ),
      RebaseTodoItem(
        action: RebaseTodoAction.fixup,
        sha: toSquash[2].sha,
        subject: toSquash[2].subject,
      ),
    ]);

    final after = await git.log(repo);
    expect(after, hasLength(2));
    expect(after.first.subject, 'Combined commit');
  });

  test('stash push/pop with untracked files', () async {
    final repo = p.join(tempRoot.path, 'repo');
    await _initRepo(git, repo);
    await File(p.join(repo, 'a.txt')).writeAsString('hello\n');
    await git.stageAll(repo);
    await git.commit(repo, message: 'init');

    await File(p.join(repo, 'untracked.txt')).writeAsString('temp\n');
    await git.stashPush(repo, message: 'save temp', includeUntracked: true);
    expect(await File(p.join(repo, 'untracked.txt')).exists(), isFalse);

    final stashes = await git.stashList(repo);
    expect(stashes, hasLength(1));

    await git.stashPop(repo);
    expect(await File(p.join(repo, 'untracked.txt')).exists(), isTrue);
  });

  test('cherry-pick conflict detected and aborted', () async {
    final repo = p.join(tempRoot.path, 'repo');
    await _initRepo(git, repo);
    final f = File(p.join(repo, 'x.txt'));
    await f.writeAsString('v1\n');
    await git.stageAll(repo);
    await git.commit(repo, message: 'v1');

    await git.createBranch(repo, 'b', checkout: true);
    await f.writeAsString('b\n');
    await git.stageAll(repo);
    await git.commit(repo, message: 'b');
    final bSha = (await git.log(repo)).first.sha;

    await git.checkout(repo, 'main');
    await f.writeAsString('main\n');
    await git.stageAll(repo);
    await git.commit(repo, message: 'main');

    await expectLater(git.cherryPick(repo, [bSha]), throwsA(isA<GitException>()));
    expect((await git.operationState(repo)).kind, RepoOperationKind.cherryPicking);

    await git.cherryPickAbort(repo);
    expect((await git.operationState(repo)).kind, RepoOperationKind.none);
  });

  test('worktree add and remove', () async {
    final repo = p.join(tempRoot.path, 'repo');
    final wt = p.join(tempRoot.path, 'wt');
    await _initRepo(git, repo);
    await File(p.join(repo, 'a.txt')).writeAsString('x\n');
    await git.stageAll(repo);
    await git.commit(repo, message: 'init');

    await git.worktreeAdd(repo, wt, newBranch: 'wt-branch');
    final list = await git.worktreeList(repo);
    expect(list, hasLength(2));

    await git.worktreeRemove(repo, wt);
    final listAfter = await git.worktreeList(repo);
    expect(listAfter, hasLength(1));
  });

  test('askpass script outputs username and password correctly', () async {
    final creds = GitCredentials(supportDir: p.join(tempRoot.path, 'creds'));
    await creds.ensureScripts();

    final env = creds.authEnv(username: 'alice', password: 'secret-token');
    final userRes = await Process.run(
      creds.askPassScriptPath,
      const ["Username for 'https://example.com':"],
      environment: env,
    );
    expect((userRes.stdout as String).trim(), 'alice');

    final passRes = await Process.run(
      creds.askPassScriptPath,
      const ["Password for 'https://alice@example.com':"],
      environment: env,
    );
    expect((passRes.stdout as String).trim(), 'secret-token');
  });

  test('formatPatch with maxCount: 1 works on normal and root commits', () async {
    final repo = p.join(tempRoot.path, 'repo');
    final out1 = p.join(tempRoot.path, 'patches_root');
    final out2 = p.join(tempRoot.path, 'patches_second');
    await _initRepo(git, repo);

    final f = File(p.join(repo, 'a.txt'));
    await f.writeAsString('first\n');
    await git.stageAll(repo);
    await git.commit(repo, message: 'root commit');
    final rootSha = (await git.log(repo)).single.sha;

    await f.writeAsString('second\n');
    await git.stageAll(repo);
    await git.commit(repo, message: 'second commit');
    final secondSha = (await git.log(repo)).first.sha;

    final rootPatches = await git.formatPatch(repo, rootSha, out1, maxCount: 1);
    expect(rootPatches, hasLength(1));
    expect(await File(rootPatches.single).exists(), isTrue);
    expect(await File(rootPatches.single).readAsString(), contains('root commit'));

    final secondPatches = await git.formatPatch(repo, secondSha, out2, maxCount: 1);
    expect(secondPatches, hasLength(1));
    expect(await File(secondPatches.single).exists(), isTrue);
    expect(await File(secondPatches.single).readAsString(), contains('second commit'));
  });

  test('interactiveRebase keeps reword message across edit stop and continue', () async {
    final repo = p.join(tempRoot.path, 'repo');
    await _initRepo(git, repo);

    final f = File(p.join(repo, 'a.txt'));
    await f.writeAsString('0\n');
    await git.stageAll(repo);
    await git.commit(repo, message: 'root');
    final rootSha = (await git.log(repo)).single.sha;

    await f.writeAsString('1\n');
    await git.stageAll(repo);
    await git.commit(repo, message: 'first');
    final firstSha = (await git.log(repo)).first.sha;

    await f.writeAsString('2\n');
    await git.stageAll(repo);
    await git.commit(repo, message: 'second');
    final secondSha = (await git.log(repo)).first.sha;

    // Edit stops at first, then reword runs on second.
    await git.interactiveRebase(repo, rootSha, [
      RebaseTodoItem(
        action: RebaseTodoAction.edit,
        sha: firstSha,
        subject: 'first',
      ),
      RebaseTodoItem(
        action: RebaseTodoAction.reword,
        sha: secondSha,
        subject: 'second',
        newMessage: 'second reworded',
      ),
    ]);

    expect((await git.operationState(repo)).kind, RepoOperationKind.rebasing);
    await git.rebaseContinue(repo);
    expect((await git.operationState(repo)).kind, RepoOperationKind.none);

    final commits = await git.log(repo);
    expect(commits.first.subject, 'second reworded');
  });

  test('interactiveRebase rejects range containing merge commits', () async {
    final repo = p.join(tempRoot.path, 'repo');
    await _initRepo(git, repo);

    final f = File(p.join(repo, 'a.txt'));
    await f.writeAsString('base\n');
    await git.stageAll(repo);
    await git.commit(repo, message: 'base');
    final baseSha = (await git.log(repo)).single.sha;

    await git.createBranch(repo, 'side', checkout: true);
    await File(p.join(repo, 'b.txt')).writeAsString('side\n');
    await git.stageAll(repo);
    await git.commit(repo, message: 'side');

    await git.checkout(repo, 'main');
    await f.writeAsString('main\n');
    await git.stageAll(repo);
    await git.commit(repo, message: 'main');
    await git.merge(repo, 'side', noFf: true, message: 'merge side');

    final headSha = (await git.log(repo)).first.sha;
    await expectLater(
      git.interactiveRebase(repo, baseSha, [
        RebaseTodoItem(
          action: RebaseTodoAction.pick,
          sha: headSha,
          subject: 'merge side',
        ),
      ]),
      throwsA(
        isA<GitException>().having(
          (e) => e.stderr,
          'stderr',
          contains('merge'),
        ),
      ),
    );
  });

  test('merge with noCommit does not fast-forward and leaves merge pending', () async {
    final repo = p.join(tempRoot.path, 'repo');
    await _initRepo(git, repo);

    final f = File(p.join(repo, 'a.txt'));
    await f.writeAsString('base\n');
    await git.stageAll(repo);
    await git.commit(repo, message: 'base');

    await git.createBranch(repo, 'ff-branch', checkout: true);
    await f.writeAsString('feature\n');
    await git.stageAll(repo);
    await git.commit(repo, message: 'feature');

    await git.checkout(repo, 'main');
    await git.merge(repo, 'ff-branch', noCommit: true);

    expect((await git.operationState(repo)).kind, RepoOperationKind.merging);
  });
}
