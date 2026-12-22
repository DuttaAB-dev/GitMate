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

  group('FileAuthorCache', () {
    test('batches paths into one git log call and caches results', () async {
      final runner = _FakeGitRunner((args) async {
        return const CommandResult(
          exitCode: 0,
          stdout: '\x1eAlice\x1f\na.dart\x00\x1eBob\x1f\nb.dart\x00',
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
              ? '\x1eAlice\x1f\na.dart\x00'
              : '\x1eCarol\x1f\na.dart\x00',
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
