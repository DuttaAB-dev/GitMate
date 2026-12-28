import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smart_git_client/services/git_credentials.dart';
import 'package:smart_git_client/services/git_exception.dart';
import 'package:smart_git_client/services/git_runner.dart';
import 'package:smart_git_client/services/git_service.dart';
import 'package:smart_git_client/services/preferences_service.dart';
import 'package:smart_git_client/state/git_controller.dart';
import 'package:smart_vcs_kit/smart_vcs_kit.dart';

const _authStderr =
    "fatal: could not read Username for 'https://git.example.com': "
    'terminal prompts disabled\n';

const _offlineStderr =
    "fatal: unable to access 'https://172.16.1.250:8443/team/demo.git/': "
    'Failed to connect to 172.16.1.250 port 8443 after 120 ms: No route to host\n';

const _http403Stderr =
    "fatal: unable to access 'https://git.example.com/team/demo.git/': "
    'The requested URL returned error: 403\n';

const _hostKeyStderr =
    'Host key verification failed.\n'
    'fatal: Could not read from remote repository.\n';

GitException _ex(String stderr) => GitException.fromResult(
  stderr: stderr,
  stdout: '',
  exitCode: 128,
  commandLine: 'git fetch',
);

/// Fake Git runner for auth retry and offline tests.
class _FakeRemoteGitRunner extends GitRunner {
  _FakeRemoteGitRunner({
    this.failFetchWith,
    this.requirePassword,
  });

  String? failFetchWith;
  String? requirePassword;
  final List<Map<String, String>?> fetchEnvs = [];
  int approveCalls = 0;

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
  }) async {
    final cmd = args.isNotEmpty ? args.first : '';
    if (cmd == 'rev-parse') {
      return CommandResult(
        commandLine: 'git ${args.join(' ')}',
        stdout: args.contains('--show-toplevel')
            ? '/tmp/demo_repo\n'
            : '/tmp/demo_repo/.git\n',
        stderr: '',
        exitCode: 0,
        duration: const Duration(milliseconds: 1),
      );
    }
    if (cmd == 'status') {
      return const CommandResult(
        commandLine: 'git status',
        stdout: '# branch.oid 0123456\x00# branch.head main\x00',
        stderr: '',
        exitCode: 0,
        duration: Duration(milliseconds: 1),
      );
    }
    if (cmd == 'for-each-ref') {
      return const CommandResult(
        commandLine: 'git for-each-ref',
        stdout: '',
        stderr: '',
        exitCode: 0,
        duration: Duration(milliseconds: 1),
      );
    }
    if (cmd == 'remote') {
      return const CommandResult(
        commandLine: 'git remote -v',
        stdout:
            'origin\thttps://git.example.com/team/demo.git (fetch)\n'
            'origin\thttps://git.example.com/team/demo.git (push)\n',
        stderr: '',
        exitCode: 0,
        duration: Duration(milliseconds: 1),
      );
    }
    if (cmd == 'credential' && args.contains('approve')) {
      approveCalls++;
      return const CommandResult(
        commandLine: 'git credential approve',
        stdout: '',
        stderr: '',
        exitCode: 0,
        duration: Duration(milliseconds: 1),
      );
    }
    if (cmd == 'fetch') {
      fetchEnvs.add(environment);
      if (failFetchWith != null) {
        throw _ex(failFetchWith!);
      }
      if (requirePassword != null &&
          environment?['SMART_GIT_PASS'] != requirePassword) {
        throw _ex(_authStderr);
      }
      return const CommandResult(
        commandLine: 'git fetch',
        stdout: '',
        stderr: '',
        exitCode: 0,
        duration: Duration(milliseconds: 1),
      );
    }
    return CommandResult(
      commandLine: 'git ${args.join(' ')}',
      stdout: '',
      stderr: '',
      exitCode: 0,
      duration: const Duration(milliseconds: 1),
    );
  }
}

GitAuthCredential _cred(String password, {bool remember = true}) =>
    GitAuthCredential(
      username: 'dev',
      password: password,
      remember: remember,
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempSupport;

  setUp(() async {
    tempSupport = await Directory.systemTemp.createTemp('smart_git_auth_test_');
  });

  tearDown(() async {
    if (await tempSupport.exists()) {
      await tempSupport.delete(recursive: true);
    }
  });

  Future<GitController> makeController(_FakeRemoteGitRunner runner) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await PreferencesService.create();
    return GitController(
      gitService: GitService(runner: runner),
      prefs: prefs,
      credentials: GitCredentials(supportDir: tempSupport.path),
    );
  }

  group('GitException classification', () {
    test('recognises login and HTTP 401/403 failures', () {
      for (final stderr in [
        _authStderr,
        _http403Stderr,
        'fatal: Authentication failed for \'https://git.example.com/repo.git/\'',
        'Permission denied (publickey).',
        'Enter passphrase for key \'/home/user/.ssh/id_ed25519\':',
        "fatal: unable to access 'https://git.example.com/r.git/': "
            'The requested URL returned error: 401',
      ]) {
        expect(_ex(stderr).isAuthError, isTrue, reason: stderr);
        expect(_ex(stderr).isNetworkError, isFalse, reason: stderr);
      }
    });

    test('does not treat an unreachable server as a login failure', () {
      final ex = _ex(_offlineStderr);
      expect(ex.isAuthError, isFalse);
      expect(ex.isNetworkError, isTrue);
      expect(ex.message, contains('Remote unreachable'));
      expect(ex.message, contains('172.16.1.250:8443'));
    });

    test('recognises unknown SSH host keys', () {
      expect(_ex(_hostKeyStderr).isHostKeyError, isTrue);
    });

    test('recognises non-fast-forward and local changes errors', () {
      expect(
        _ex('! [rejected] main -> main (non-fast-forward)').kind,
        GitErrorKind.nonFastForward,
      );
      expect(
        _ex(
          'error: Your local changes to the following files would be '
          'overwritten by merge:\n\tlib/a.dart',
        ).kind,
        GitErrorKind.localChangesWouldBeOverwritten,
      );
    });
  });

  group('runWithAuthRetry', () {
    test('prompts, retries, remembers login, and calls credential approve', () async {
      final runner = _FakeRemoteGitRunner(requirePassword: 'secret');
      final controller = await makeController(runner);
      addTearDown(controller.dispose);

      var prompts = 0;
      controller.authPromptCallback = (_, _) async {
        prompts++;
        return _cred('secret', remember: true);
      };

      await controller.openRepository('/tmp/demo_repo');
      final tab = controller.activeTab!;
      await controller.fetchTab(tab);

      expect(prompts, 1);
      expect(runner.approveCalls, 1);
      expect(tab.lastError, isNull);
      expect(tab.autoFetchFailed, isFalse);

      // Second fetch reuses the session credential without re-prompting.
      await controller.fetchTab(tab);
      expect(prompts, 1);
      expect(runner.fetchEnvs.last?['SMART_GIT_PASS'], 'secret');
    });

    test('a rejected login prompts again', () async {
      final runner = _FakeRemoteGitRunner(requirePassword: 'secret');
      final controller = await makeController(runner);
      addTearDown(controller.dispose);

      final answers = [_cred('wrong', remember: false), _cred('secret', remember: false)];
      var prompts = 0;
      controller.authPromptCallback = (_, _) async => answers[prompts++];

      await controller.openRepository('/tmp/demo_repo');
      await controller.fetchTab(controller.activeTab!);

      expect(prompts, 2);
      expect(runner.approveCalls, 0);
      expect(controller.activeTab!.lastError, isNull);
    });

    test('cancelling rethrows without retrying again', () async {
      final runner = _FakeRemoteGitRunner(requirePassword: 'secret');
      final controller = await makeController(runner);
      addTearDown(controller.dispose);

      var prompts = 0;
      controller.authPromptCallback = (_, _) async {
        prompts++;
        return null;
      };

      await controller.openRepository('/tmp/demo_repo');
      await expectLater(
        () => controller.fetchTab(controller.activeTab!),
        throwsA(isA<GitException>()),
      );
      expect(prompts, 1);
    });

    test('simultaneous failures share one prompt', () async {
      final runner = _FakeRemoteGitRunner(requirePassword: 'secret');
      final controller = await makeController(runner);
      addTearDown(controller.dispose);

      final completer = Completer<GitAuthCredential?>();
      var prompts = 0;
      controller.authPromptCallback = (_, _) {
        prompts++;
        return completer.future;
      };

      Future<String> call() => controller.runWithAuthRetry(
        'https://git.example.com',
        (env) async {
          if (env?['SMART_GIT_PASS'] != 'secret') throw _ex(_authStderr);
          return 'ok';
        },
      );

      final both = Future.wait([call(), call()]);
      await Future<void>.delayed(Duration.zero);
      completer.complete(_cred('secret', remember: false));

      expect(await both, ['ok', 'ok']);
      expect(prompts, 1);
    });
  });

  group('offline and auto-fetch', () {
    test('network error sets offlineNotice without prompting', () async {
      final runner = _FakeRemoteGitRunner(failFetchWith: _offlineStderr);
      final controller = await makeController(runner);
      addTearDown(controller.dispose);

      var prompts = 0;
      controller.authPromptCallback = (_, _) async {
        prompts++;
        return _cred('unused');
      };

      await controller.openRepository('/tmp/demo_repo');
      final tab = controller.activeTab!;
      await expectLater(
        () => controller.fetchTab(tab),
        throwsA(isA<GitException>()),
      );

      expect(prompts, 0);
      expect(tab.offlineNotice, contains('Remote unreachable'));
      expect(tab.lastError, isNull);
    });

    test('a dismissed offline notice stays away until the user or remote acts', () async {
      final runner = _FakeRemoteGitRunner(failFetchWith: _offlineStderr);
      final controller = await makeController(runner);
      addTearDown(controller.dispose);
      await controller.openRepository('/tmp/demo_repo');
      final tab = controller.activeTab!;

      await controller.autoFetchTab(tab);
      expect(tab.offlineNotice, isNotNull);

      controller.dismissOfflineNotice(tab);
      await controller.autoFetchTab(tab);
      expect(tab.offlineNotice, isNull);
      expect(tab.autoFetchFailed, isTrue, reason: 'branch chip still warns');

      // Fetching by hand reports the problem again.
      await expectLater(
        () => controller.fetchTab(tab),
        throwsA(isA<GitException>()),
      );
      expect(tab.offlineNotice, isNotNull);

      // So does a new outage after the remote was reachable.
      controller.dismissOfflineNotice(tab);
      runner.failFetchWith = null;
      await controller.autoFetchTab(tab);
      runner.failFetchWith = _offlineStderr;
      await controller.autoFetchTab(tab);
      expect(tab.offlineNotice, isNotNull);
    });

    test('autoFetch uses non-interactive env and only flags branch chip', () async {
      final runner = _FakeRemoteGitRunner(failFetchWith: _authStderr);
      final controller = await makeController(runner);
      addTearDown(controller.dispose);

      var prompts = 0;
      controller.authPromptCallback = (_, _) async {
        prompts++;
        return _cred('unused');
      };

      await controller.openRepository('/tmp/demo_repo');
      final tab = controller.activeTab!;
      await controller.autoFetchTab(tab);

      expect(prompts, 0);
      expect(tab.autoFetchFailed, isTrue);
      expect(tab.lastError, isNull);
      expect(
        runner.fetchEnvs.last?['GIT_SSH_COMMAND'],
        'ssh -o BatchMode=yes',
      );
      expect(
        runner.fetchEnvs.last?['GIT_ASKPASS'],
        endsWith(Platform.isWindows ? 'askpass_silent.cmd' : 'askpass_silent.sh'),
      );
    });
  });
}
