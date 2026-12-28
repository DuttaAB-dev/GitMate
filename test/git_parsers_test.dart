import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:smart_git_client/models/git_models.dart';
import 'package:smart_git_client/services/git_parsers.dart';

void main() {
  group('GitParsers.parseStatusV2', () {
    test('parses branch header, modified, renamed, unmerged, untracked, ignored', () {
      final raw = [
        '# branch.oid abcdef1234567890',
        '# branch.head main',
        '# branch.upstream origin/main',
        '# branch.ab +2 -1',
        '# stash 3',
        '1 M. N... 100644 100644 100644 aaa bbb lib/staged.dart',
        '1 .M N... 100644 100644 100644 aaa bbb lib/unstaged.dart',
        '1 MM N... 100644 100644 100644 aaa bbb lib/both.dart',
        '2 R. N... 100644 100644 100644 aaa bbb R100 lib/new name.dart',
        'lib/old name.dart',
        'u UU N... 100644 100644 100644 100644 a b c lib/conflict.dart',
        '? docs/café notes.md',
        '! build/out',
      ].join('\x00');

      final (branch, files) = GitParsers.parseStatusV2(raw);
      expect(branch.head, 'main');
      expect(branch.oid, 'abcdef1234567890');
      expect(branch.upstream, 'origin/main');
      expect(branch.ahead, 2);
      expect(branch.behind, 1);
      expect(branch.stashCount, 3);
      expect(branch.isDetached, isFalse);
      expect(branch.isInitial, isFalse);

      expect(files, hasLength(7));
      expect(files[0].stageState, isTrue);
      expect(files[0].xyBadge, 'M·');
      expect(files[1].stageState, isFalse);
      expect(files[1].xyBadge, '·M');
      expect(files[2].stageState, isNull); // partially staged
      expect(files[2].isPartiallyStaged, isTrue);
      expect(files[3].path, 'lib/new name.dart');
      expect(files[3].origPath, 'lib/old name.dart');
      expect(files[3].displayKind, GitStatusKind.renamed);
      expect(files[4].isConflicted, isTrue);
      expect(files[4].conflictKind, 'UU');
      expect(files[5].isUntracked, isTrue);
      expect(files[5].path, 'docs/café notes.md');
      expect(files[6].isIgnored, isTrue);
    });

    test('parses empty initial repo and detached HEAD', () {
      const initial = '# branch.oid (initial)\x00# branch.head main\x00';
      final (b1, f1) = GitParsers.parseStatusV2(initial);
      expect(b1.isInitial, isTrue);
      expect(b1.head, 'main');
      expect(f1, isEmpty);

      const detached = '# branch.oid 1234567890abcdef\x00# branch.head (detached)\x00';
      final (b2, _) = GitParsers.parseStatusV2(detached);
      expect(b2.isDetached, isTrue);
      expect(b2.displayBranch, '1234567');
    });
  });

  group('GitParsers.parseLog', () {
    test('parses merge commit and empty body commit', () {
      const raw =
          'sha2\x1fsha1 parent2\x1fAlice\x1fa@b.c\x1f1700000000\x1fBob\x1fb@c.d\x1f1700000100\x1fHEAD -> main, tag: v1.0\x1fMerge branch\x1fLine 1\nLine 2\x1e'
          'sha1\x1f\x1fAlice\x1fa@b.c\x1f1699999000\x1fAlice\x1fa@b.c\x1f1699999000\x1f\x1fInitial\x1f\x1e';
      final commits = GitParsers.parseLog(raw);
      expect(commits, hasLength(2));
      expect(commits[0].isMerge, isTrue);
      expect(commits[0].parents, ['sha1', 'parent2']);
      expect(commits[0].refs, ['HEAD -> main', 'tag: v1.0']);
      expect(commits[0].body, 'Line 1\nLine 2');
      expect(commits[1].parents, isEmpty);
      expect(commits[1].body, isEmpty);
    });
  });

  group('GitParsers.parseRefs', () {
    test('parses local, remote, tag, and gone upstream', () {
      const raw =
          'refs/heads/main\x1fsha1\x1f\x1frefs/remotes/origin/main\x1f[ahead 2, behind 1]\x1f*\x1f1700000000\x1fSubject\n'
          'refs/heads/old\x1fsha2\x1f\x1frefs/remotes/origin/old\x1f[gone]\x1f \x1f1700000000\x1fOld\n'
          'refs/remotes/origin/main\x1fsha3\x1f\x1f\x1f\x1f \x1f1700000000\x1fRemote\n'
          'refs/tags/v1.0\x1fsha4\x1fpeeled4\x1f\x1f\x1f \x1f1700000000\x1fRelease\n';
      final refs = GitParsers.parseRefs(raw);
      expect(refs, hasLength(4));
      expect(refs[0].kind, GitRefKind.localBranch);
      expect(refs[0].isHead, isTrue);
      expect(refs[0].ahead, 2);
      expect(refs[0].behind, 1);
      expect(refs[0].upstream, 'origin/main');
      expect(refs[1].isUpstreamGone, isTrue);
      expect(refs[2].kind, GitRefKind.remoteBranch);
      expect(refs[3].kind, GitRefKind.tag);
      expect(refs[3].peeledSha, 'peeled4');
    });
  });

  group('GitParsers other parsers', () {
    test('parseNameStatusZ handles rename and modify', () {
      const raw = 'M\x00a.dart\x00R100\x00old.dart\x00new.dart\x00';
      final files = GitParsers.parseNameStatusZ(raw);
      expect(files, hasLength(2));
      expect(files[0].status, 'M');
      expect(files[0].path, 'a.dart');
      expect(files[1].status, 'R100');
      expect(files[1].oldPath, 'old.dart');
      expect(files[1].path, 'new.dart');
    });

    test('parseBlamePorcelain parses lines and caches commit metadata', () {
      const raw = '''
0123456789abcdef0123456789abcdef01234567 1 1 2
author Jane Doe
author-mail <jane@example.com>
author-time 1700000000
summary First commit
\tline one
0123456789abcdef0123456789abcdef01234567 2 2
\tline two
''';
      final lines = GitParsers.parseBlamePorcelain(raw);
      expect(lines, hasLength(2));
      expect(lines[0].author, 'Jane Doe');
      expect(lines[0].content, 'line one');
      expect(lines[1].author, 'Jane Doe');
      expect(lines[1].summary, 'First commit');
      expect(lines[1].content, 'line two');
    });

    test('parseStashList, parseWorktrees, parseSubmodules, parseRemotes, parseConfigList, parseLsTree', () {
      final stashes = GitParsers.parseStashList(
        'stash@{0}\x1fsha0\x1f1700000000\x1fWIP on main: quick save\x1e',
      );
      expect(stashes.single.index, 0);
      expect(stashes.single.branch, 'main');

      final wts = GitParsers.parseWorktrees(
        'worktree /repo\x00HEAD abc\x00branch refs/heads/main\x00\x00'
        'worktree /wt\x00HEAD def\x00detached\x00locked reason\x00\x00',
      );
      expect(wts, hasLength(2));
      expect(wts[1].isDetached, isTrue);
      expect(wts[1].lockReason, 'reason');

      final subs = GitParsers.parseSubmodules(' abc1234 libs/sub (v1.0)\n');
      expect(subs.single.path, 'libs/sub');
      expect(subs.single.describe, 'v1.0');

      final remotes = GitParsers.parseRemotes(
        'origin\thttps://example.com/a.git (fetch)\n'
        'origin\thttps://example.com/a.git (push)\n',
      );
      expect(remotes.single.name, 'origin');
      expect(remotes.single.fetchUrl, 'https://example.com/a.git');

      final cfg = GitParsers.parseConfigList(
        'local\x00user.name\nAlice\x00global\x00core.autocrlf\ninput\x00',
      );
      expect(cfg, hasLength(2));
      expect(cfg[0].scope, 'local');
      expect(cfg[0].value, 'Alice');

      final tree = GitParsers.parseLsTree(
        '100644 blob abcdef 42\tlib/main.dart\x00',
      );
      expect(tree.single.size, 42);
      expect(tree.single.path, 'lib/main.dart');
    });

    test('detectOperationState detects merge, rebase, cherry-pick', () async {
      final dir = await Directory.systemTemp.createTemp('git_op_state_');
      try {
        expect(
          GitParsers.detectOperationState(dir.path).kind,
          RepoOperationKind.none,
        );

        final mergeHead = File(p.join(dir.path, 'MERGE_HEAD'));
        await mergeHead.writeAsString('abc\n');
        expect(
          GitParsers.detectOperationState(dir.path).kind,
          RepoOperationKind.merging,
        );
        await mergeHead.delete();

        final cpHead = File(p.join(dir.path, 'CHERRY_PICK_HEAD'));
        await cpHead.writeAsString('abc\n');
        expect(
          GitParsers.detectOperationState(dir.path).kind,
          RepoOperationKind.cherryPicking,
        );
        await cpHead.delete();

        final rebaseDir = Directory(p.join(dir.path, 'rebase-merge'));
        await rebaseDir.create();
        await File(p.join(rebaseDir.path, 'interactive')).writeAsString('');
        await File(p.join(rebaseDir.path, 'msgnum')).writeAsString('2\n');
        await File(p.join(rebaseDir.path, 'end')).writeAsString('5\n');
        final state = GitParsers.detectOperationState(dir.path);
        expect(state.kind, RepoOperationKind.rebasing);
        expect(state.isInteractive, isTrue);
        expect(state.currentStep, 2);
        expect(state.totalSteps, 5);
      } finally {
        await dir.delete(recursive: true);
      }
    });
  });
}
