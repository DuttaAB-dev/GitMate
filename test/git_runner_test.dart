import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:smart_git_client/services/git_exception.dart';
import 'package:smart_git_client/services/git_executable.dart';
import 'package:smart_git_client/services/git_runner.dart';
import 'package:smart_vcs_kit/smart_vcs_kit.dart';

class _FakeCommandRunner implements CommandRunner {
  _FakeCommandRunner(this.response);

  final CommandResult response;
  List<String>? lastArgs;
  Map<String, String>? lastEnv;

  @override
  Future<CommandResult> run(
    List<String> args, {
    String? workingDirectory,
    Map<String, String>? environment,
    String? stdin,
    void Function(String line)? onStderrLine,
    CommandCancelToken? cancelToken,
    Duration? timeout,
    String? executablePath,
  }) async {
    lastArgs = args;
    lastEnv = environment;
    return response;
  }
}

void main() {
  group('GitException.classify', () {
    final samples = <(String, String, GitErrorKind)>[
      (
        'notARepository',
        'fatal: not a git repository (or any of the parent directories): .git',
        GitErrorKind.notARepository,
      ),
      (
        'authFailed',
        'fatal: Authentication failed for https://example.com/repo.git/',
        GitErrorKind.authFailed,
      ),
      (
        'authFailed (ssh)',
        'git@github.com: Permission denied (publickey).',
        GitErrorKind.authFailed,
      ),
      (
        'hostKeyUnknown',
        'Host key verification failed.',
        GitErrorKind.hostKeyUnknown,
      ),
      (
        'network (dns)',
        'fatal: unable to access https://example.com/: Could not resolve host: example.com',
        GitErrorKind.network,
      ),
      (
        'network beats auth',
        'fatal: unable to access https://example.com/: Connection timed out (401)',
        GitErrorKind.network,
      ),
      (
        'nonFastForward',
        '! [rejected]        main -> main (non-fast-forward)',
        GitErrorKind.nonFastForward,
      ),
      (
        'mergeConflict',
        'Automatic merge failed; fix conflicts and then commit the result.',
        GitErrorKind.mergeConflict,
      ),
      (
        'indexLocked',
        'fatal: Unable to create .git/index.lock: File exists.',
        GitErrorKind.indexLocked,
      ),
      (
        'localChangesWouldBeOverwritten',
        'error: Your local changes to the following files would be overwritten by checkout:',
        GitErrorKind.localChangesWouldBeOverwritten,
      ),
      (
        'untrackedWouldBeOverwritten',
        'error: The following untracked working tree files would be overwritten by merge:',
        GitErrorKind.untrackedWouldBeOverwritten,
      ),
      (
        'nothingToCommit',
        'nothing to commit, working tree clean',
        GitErrorKind.nothingToCommit,
      ),
      (
        'detachedHead',
        'You are not currently on a branch.',
        GitErrorKind.detachedHead,
      ),
      ('unknown', 'something unexpected happened', GitErrorKind.unknown),
    ];

    for (final (name, stderr, expected) in samples) {
      test('classifies $name', () {
        expect(
          GitException.classify(stderr: stderr),
          expected,
        );
      });
    }
  });

  group('GitProgress.tryParse', () {
    test('parses receiving objects progress', () {
      final p = GitProgress.tryParse(
        'Receiving objects:  45% (9/20), 1.20 KiB | 1.20 MiB/s',
      );
      expect(p, isNotNull);
      expect(p!.phase, 'Receiving objects');
      expect(p.percent, 45);
    });

    test('returns null for non-progress text', () {
      expect(GitProgress.tryParse('Already up to date.'), isNull);
    });
  });

  group('GitVersion.parse', () {
    test('parses version and checks >= 2.30', () {
      final v = GitVersion.parse('git version 2.43.0');
      expect(v, isNotNull);
      expect(v!.major, 2);
      expect(v.minor, 43);
      expect(v.patch, 0);
      expect(v.isSupported, isTrue);

      final old = GitVersion.parse('git version 2.25.1');
      expect(old!.isSupported, isFalse);
    });
  });

  group('GitRunner', () {
    test('prepends base flags and diff flags and sets read-only env', () async {
      final fake = _FakeCommandRunner(
        const CommandResult(
          exitCode: 0,
          stdout: '',
          stderr: '',
          commandLine: 'git diff',
          duration: Duration.zero,
        ),
      );
      final runner = GitRunner(runner: fake, askPassScriptPath: '/tmp/ask.sh');
      await runner.run(const ['diff', 'HEAD'], isDiff: true, readOnly: true);

      expect(fake.lastArgs, contains('color.ui=false'));
      expect(fake.lastArgs, contains('core.quotepath=off'));
      expect(fake.lastArgs, contains('--no-ext-diff'));
      expect(fake.lastEnv?['GIT_TERMINAL_PROMPT'], '0');
      expect(fake.lastEnv?['GIT_OPTIONAL_LOCKS'], '0');
      expect(fake.lastEnv?['GIT_ASKPASS'], '/tmp/ask.sh');
      expect(fake.lastEnv?['SSH_ASKPASS_REQUIRE'], 'force');
    });

    test('throws GitException on non-zero exit', () async {
      final fake = _FakeCommandRunner(
        const CommandResult(
          exitCode: 128,
          stdout: '',
          stderr: 'fatal: not a git repository',
          commandLine: 'git status',
          duration: Duration.zero,
        ),
      );
      final runner = GitRunner(runner: fake);
      expect(
        () => runner.run(const ['status']),
        throwsA(
          isA<GitException>().having(
            (e) => e.kind,
            'kind',
            GitErrorKind.notARepository,
          ),
        ),
      );
    });

    test('real git --version and rev-parse in temp repo', () async {
      final temp = await Directory.systemTemp.createTemp('smart_git_test_');
      try {
        final runner = GitRunner();
        final ver = await GitExecutable.checkVersion(
          SystemCommandRunner(executableName: 'git'),
        );
        expect(ver, isNotNull);
        expect(ver!.isSupported, isTrue);

        await runner.run(
          const [
            '-c',
            'user.name=Test',
            '-c',
            'user.email=t@e.st',
            'init',
          ],
          workingDirectory: temp.path,
          environment: const {
            'GIT_CONFIG_GLOBAL': '/dev/null',
            'GIT_CONFIG_NOSYSTEM': '1',
          },
        );
        final top = await runner.run(
          const ['rev-parse', '--show-toplevel'],
          workingDirectory: temp.path,
          readOnly: true,
        );
        expect(top.stdout.trim(), temp.path);
      } finally {
        await temp.delete(recursive: true);
      }
    });
  });
}
