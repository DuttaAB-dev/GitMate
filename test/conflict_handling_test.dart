import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:smart_git_client/models/conflict_models.dart';
import 'package:smart_git_client/models/git_models.dart';
import 'package:smart_vcs_kit/smart_vcs_kit.dart';

GitFileStatus _entry(
  String path, {
  String x = 'U',
  String y = 'U',
  bool conflicted = true,
}) => GitFileStatus(
  path: path,
  indexStatus: x,
  worktreeStatus: y,
  isConflicted: conflicted,
  conflictKind: conflicted ? '$x$y' : null,
);

void main() {
  group('ConflictDocument (Git markers)', () {
    const sample =
        'line1\n'
        '<<<<<<< HEAD\n'
        'line2-OURS\n'
        '||||||| merged common ancestors\n'
        'line2\n'
        '=======\n'
        'line2-THEIRS\n'
        '>>>>>>> feature\n'
        'line3\n';

    test('parses diff3/zdiff3 blocks with Git branch labels', () {
      final doc = ConflictDocument.parse(sample)!;
      expect(doc.hunks, hasLength(1));
      final h = doc.hunks.single;
      expect(h.mine, ['line2-OURS']);
      expect(h.base, ['line2']);
      expect(h.theirs, ['line2-THEIRS']);
      expect(h.mineLabel, 'HEAD');
      expect(h.theirsLabel, 'feature');
      expect(h.startLine, 1);
      expect(ConflictDocument.hasMarkers(sample), isTrue);
    });

    test('renders each choice and keeps unresolved blocks intact', () {
      final doc = ConflictDocument.parse(sample)!;
      String r(HunkChoice c, [List<String>? custom]) =>
          doc.render([HunkResolution(c, customLines: custom)]);
      expect(r(HunkChoice.mine), 'line1\nline2-OURS\nline3\n');
      expect(r(HunkChoice.theirs), 'line1\nline2-THEIRS\nline3\n');
      expect(r(HunkChoice.base), 'line1\nline2\nline3\n');
      expect(r(HunkChoice.none), 'line1\nline3\n');
      expect(
        r(HunkChoice.mineThenTheirs),
        'line1\nline2-OURS\nline2-THEIRS\nline3\n',
      );
      expect(
        r(HunkChoice.theirsThenMine),
        'line1\nline2-THEIRS\nline2-OURS\nline3\n',
      );
      expect(r(HunkChoice.custom, ['a', 'b']), 'line1\na\nb\nline3\n');
      expect(doc.render(const []), sample);
    });

    test('keeps CRLF endings and missing final newline', () {
      const crlf =
          'a\r\n<<<<<<< HEAD\r\nm\r\n=======\r\nt\r\n>>>>>>> branch\r\nz';
      final doc = ConflictDocument.parse(crlf)!;
      expect(doc.crlf, isTrue);
      expect(doc.trailingNewline, isFalse);
      expect(doc.hunks.single.base, isNull);
      expect(displayLines(doc.hunks.single.mine), ['m']);
      expect(
        doc.render(const [HunkResolution(HunkChoice.theirs)]),
        'a\r\nt\r\nz',
      );
      expect(doc.render(const []), crlf);
    });

    test('treats ======= inside the incoming side as content', () {
      const text =
          '<<<<<<< HEAD\nTitle\n=======\nHeading\n=======\n>>>>>>> branch\n';
      final doc = ConflictDocument.parse(text)!;
      expect(doc.hunks.single.theirs, ['Heading', '=======']);
    });

    test('rejects unterminated or out-of-order markers', () {
      expect(ConflictDocument.parse('<<<<<<< HEAD\na\n=======\nb\n'), isNull);
      expect(ConflictDocument.parse('<<<<<<< HEAD\n<<<<<<< HEAD\n'), isNull);
      expect(ConflictDocument.hasMarkers('no markers\n=======\n'), isFalse);
    });

    test('Latin-1 files round-trip byte for byte', () {
      final bytes = [0x63, 0x61, 0x66, 0xE9, 0x0A]; // "café\n" in Latin-1
      final (text, enc) = decodeConflictText(bytes);
      expect(enc, latin1);
      expect(encodeConflictText(text, enc), bytes);
      expect(decodeConflictText(utf8.encode('ü')).$2, utf8);
    });
  });

  group('Git conflict models', () {
    test('maps every unmerged XY code to GitConflictKind', () {
      expect(conflictKindOf(_entry('a', x: 'U', y: 'U')), GitConflictKind.bothModified);
      expect(conflictKindOf(_entry('a', x: 'A', y: 'A')), GitConflictKind.bothAdded);
      expect(conflictKindOf(_entry('a', x: 'D', y: 'D')), GitConflictKind.bothDeleted);
      expect(conflictKindOf(_entry('a', x: 'D', y: 'U')), GitConflictKind.deletedByUs);
      expect(conflictKindOf(_entry('a', x: 'U', y: 'D')), GitConflictKind.deletedByThem);
      expect(conflictKindOf(_entry('a', x: 'A', y: 'U')), GitConflictKind.addedByUs);
      expect(conflictKindOf(_entry('a', x: 'U', y: 'A')), GitConflictKind.addedByThem);
    });

    test('computes applicable resolve choices across content & structural conflicts', () {
      expect(
        applicableGitAccepts([
          (kind: GitConflictKind.bothModified, hasBase: true),
        ]),
        GitConflictAccept.values,
      );
      expect(
        applicableGitAccepts([
          (kind: GitConflictKind.bothModified, hasBase: false),
        ]),
        isNot(contains(GitConflictAccept.base)),
      );
      expect(
        applicableGitAccepts([
          (kind: GitConflictKind.bothDeleted, hasBase: true),
        ]),
        [GitConflictAccept.working],
      );
      expect(
        applicableGitAccepts([
          (kind: GitConflictKind.deletedByThem, hasBase: true),
        ]),
        isNot(contains(GitConflictAccept.base)),
      );
      expect(
        GitConflictAccept.theirs.labelFor(GitConflictKind.deletedByThem),
        'Accept deletion (theirs)',
      );
      expect(
        GitConflictAccept.ours.labelFor(GitConflictKind.deletedByThem),
        'Keep file (ours)',
      );
      expect(
        GitConflictAccept.theirs.deletesFor(GitConflictKind.deletedByThem),
        isTrue,
      );
      expect(
        GitConflictAccept.ours.deletesFor(GitConflictKind.deletedByThem),
        isFalse,
      );
      expect(
        GitConflictAccept.ours.deletesFor(GitConflictKind.deletedByUs),
        isTrue,
      );
      expect(
        GitConflictAccept.theirs.deletesFor(GitConflictKind.deletedByUs),
        isFalse,
      );
    });

    test('resolves modify/delete conflict both ways with real git', () async {
      final env = {
        ...Platform.environment,
        'GIT_CONFIG_GLOBAL': '/dev/null',
        'GIT_CONFIG_NOSYSTEM': '1',
      };
      Future<ProcessResult> git(String cwd, List<String> args) =>
          Process.run(
            'git',
            ['-c', 'user.name=Test', '-c', 'user.email=t@e.st', ...args],
            workingDirectory: cwd,
            environment: env,
          );

      Future<String> makeModifyDeleteRepo() async {
        final dir = await Directory.systemTemp.createTemp('sgc_md_');
        await git(dir.path, ['init', '-b', 'main']);
        await File('${dir.path}/file.txt').writeAsString('base\n');
        await git(dir.path, ['add', 'file.txt']);
        await git(dir.path, ['commit', '-m', 'base']);
        await git(dir.path, ['checkout', '-b', 'theirs']);
        await git(dir.path, ['rm', 'file.txt']);
        await git(dir.path, ['commit', '-m', 'delete']);
        await git(dir.path, ['checkout', 'main']);
        await File('${dir.path}/file.txt').writeAsString('ours\n');
        await git(dir.path, ['add', 'file.txt']);
        await git(dir.path, ['commit', '-m', 'modify']);
        final merge = await git(dir.path, ['merge', 'theirs']);
        expect(merge.exitCode, isNot(0));
        return dir.path;
      }

      final dirDelete = await makeModifyDeleteRepo();
      try {
        final rm = await git(dirDelete, ['rm', '--', 'file.txt']);
        expect(rm.exitCode, 0);
        expect(File('$dirDelete/file.txt').existsSync(), isFalse);
      } finally {
        await Directory(dirDelete).delete(recursive: true);
      }

      final dirKeep = await makeModifyDeleteRepo();
      try {
        final co = await git(dirKeep, ['checkout', '--ours', '--', 'file.txt']);
        expect(co.exitCode, 0);
        final add = await git(dirKeep, ['add', '--', 'file.txt']);
        expect(add.exitCode, 0);
        expect(File('$dirKeep/file.txt').existsSync(), isTrue);
        expect(File('$dirKeep/file.txt').readAsStringSync(), 'ours\n');
      } finally {
        await Directory(dirKeep).delete(recursive: true);
      }
    });

    test('summarizes content and structural conflicts separately', () {
      final s = GitConflictSummary.fromFiles([
        _entry('a.txt', x: 'U', y: 'U'),
        _entry('b.txt', x: 'A', y: 'A'),
        _entry('gone.txt', x: 'U', y: 'D'),
        _entry('clean.txt', x: 'M', y: '.', conflicted: false),
      ]);
      expect(s.content, 2);
      expect(s.structural, 1);
      expect(s.total, 3);
      expect(s.isEmpty, isFalse);
    });
  });

  group('merge tool command line', () {
    test('substitutes placeholders after splitting', () {
      expect(
        buildMergeToolArgs(
          'kdiff3 {base} {mine} "{theirs}" -o {merged}',
          base: '/a b/base',
          mine: '/m',
          theirs: '/t',
          merged: '/out file',
          windows: false,
        ),
        ['kdiff3', '/a b/base', '/m', '/t', '-o', '/out file'],
      );
      expect(
        buildMergeToolArgs(
          'TortoiseMerge /base:{base} /merged:%merged',
          base: r'C:\b',
          mine: '',
          theirs: '',
          merged: r'C:\m',
          windows: true,
        ),
        ['TortoiseMerge', r'/base:C:\b', r'/merged:C:\m'],
      );
      expect(splitCommandLine(r"a 'b c' d\ e", windows: false), [
        'a',
        'b c',
        'd e',
      ]);
    });
  });
}
