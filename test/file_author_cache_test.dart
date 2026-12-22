import 'package:flutter_test/flutter_test.dart';
import 'package:smart_git_client/services/git_runner.dart';
import 'package:smart_git_client/state/file_author_cache.dart';
import 'package:smart_vcs_kit/smart_vcs_kit.dart';

class _FakeGitRunner extends GitRunner {
  _FakeGitRunner(this.onRun);

  final Future<CommandResult> Function(List<String> args) onRun;
  final List<List<String>> calls = [];

  @override
  Future<CommandResult> run(
    List<String> args, {
    String? workingDirectory,
    bool readOnly = false,
    bool isDiff = false,
    String? stdin,
    String? editor,
    Map<String, String>? environment,
    void Function(GitProgress progress)? onProgress,
    void Function(String line)? onStderrLine,
    CommandCancelToken? cancelToken,
    Duration? timeout,
    Set<int> allowedExitCodes = const {0},
  }) {
    calls.add(args);
    return onRun(args);
  }
}

void main() {
  group('FileAuthorCache.parseGitLogAuthors', () {
    test('extracts first (most recent) author per wanted path', () {
      const stdout =
          '\x1eAlice\x1f\na.dart\x00b.dart\x00'
          '\x1eBob\x1f\nb.dart\x00c.dart\x00';
      final result = FileAuthorCache.parseGitLogAuthors(stdout, {
        'a.dart',
        'b.dart',
        'c.dart',
      });
      expect(result, {
        'a.dart': 'Alice',
        'b.dart': 'Alice',
        'c.dart': 'Bob',
      });
    });

    test('ignores paths not in wantedPaths', () {
      const stdout = '\x1eAlice\x1f\nother.dart\x00a.dart\x00';
      final result = FileAuthorCache.parseGitLogAuthors(stdout, {'a.dart'});
      expect(result, {'a.dart': 'Alice'});
    });
  });

  group('FileAuthorCache.parseGitLogCommits', () {
    test('extracts first (most recent) commit info per wanted path', () {
      const stdout =
          '\x1e0123456789abcdef\x1fAlice\x1f2026-01-02T10:00:00Z\x1fFix bug\x1f\na.dart\x00b.dart\x00'
          '\x1efedcba9876543210\x1fBob\x1f2026-01-01T10:00:00Z\x1fInitial\x1f\nb.dart\x00c.dart\x00';
      final result = FileAuthorCache.parseGitLogCommits(stdout, {
        'a.dart',
        'b.dart',
        'c.dart',
      });
      expect(result['a.dart']?.shortHash, '0123456');
      expect(result['a.dart']?.author, 'Alice');
      expect(result['a.dart']?.subject, 'Fix bug');
      expect(result['b.dart']?.shortHash, '0123456');
      expect(result['c.dart']?.shortHash, 'fedcba9');
      expect(result['c.dart']?.author, 'Bob');
    });
  });

  group('FileAuthorCache', () {
    test('batches paths into one git log call and caches results', () async {
      final runner = _FakeGitRunner((args) async {
        return const CommandResult(
          exitCode: 0,
          stdout:
              '\x1e11111112222222\x1fAlice\x1f2026-01-02T00:00:00Z\x1fCommit A\x1f\na.dart\x00'
              '\x1e33333334444444\x1fBob\x1f2026-01-01T00:00:00Z\x1fCommit B\x1f\nb.dart\x00',
          stderr: '',
          duration: Duration.zero,
          commandLine: 'git log',
        );
      });
      final cache = FileAuthorCache();
      await cache.ensureLoaded(
        runner: runner,
        repoRoot: '/repo',
        headOid: 'head1',
        paths: ['a.dart', 'b.dart'],
      );

      expect(runner.calls.length, 1);
      expect(cache.authorFor('a.dart'), 'Alice');
      expect(cache.authorFor('b.dart'), 'Bob');
      expect(cache.commitFor('a.dart')?.shortHash, '1111111');
      expect(cache.commitFor('b.dart')?.subject, 'Commit B');

      // Second call for same HEAD and paths does not spawn git.
      await cache.ensureLoaded(
        runner: runner,
        repoRoot: '/repo',
        headOid: 'head1',
        paths: ['a.dart', 'b.dart'],
      );
      expect(runner.calls.length, 1);
    });

    test('invalidates cache when HEAD changes', () async {
      var callNum = 0;
      final runner = _FakeGitRunner((args) async {
        callNum++;
        return CommandResult(
          exitCode: 0,
          stdout: callNum == 1
              ? '\x1e11111112222222\x1fAlice\x1f2026-01-02T00:00:00Z\x1fFirst\x1f\na.dart\x00'
              : '\x1e55555556666666\x1fCarol\x1f2026-01-03T00:00:00Z\x1fSecond\x1f\na.dart\x00',
          stderr: '',
          duration: Duration.zero,
          commandLine: 'git log',
        );
      });
      final cache = FileAuthorCache();
      await cache.ensureLoaded(
        runner: runner,
        repoRoot: '/repo',
        headOid: 'head1',
        paths: ['a.dart'],
      );
      expect(cache.authorFor('a.dart'), 'Alice');

      await cache.ensureLoaded(
        runner: runner,
        repoRoot: '/repo',
        headOid: 'head2',
        paths: ['a.dart'],
      );
      expect(runner.calls.length, 2);
      expect(cache.authorFor('a.dart'), 'Carol');
    });
  });
}
