import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_git_client/models/git_models.dart';
import 'package:smart_git_client/services/git_exception.dart';
import 'package:smart_git_client/services/git_runner.dart';
import 'package:smart_git_client/services/git_service.dart';
import 'package:smart_git_client/services/git_service_advanced.dart';
import 'package:smart_git_client/state/git_controller.dart';
import 'package:smart_git_client/ui/widgets/error_details.dart';

void main() {
  group('Task 1: ChangeSignal channels on GitController', () {
    test('notifyListeners fires all four signals and plain listeners', () {
      final controller = GitController();
      addTearDown(controller.dispose);

      var chrome = 0;
      var files = 0;
      var inspector = 0;
      var logs = 0;
      var plain = 0;

      controller.chromeChanges.addListener(() => chrome++);
      controller.fileChanges.addListener(() => files++);
      controller.inspectorChanges.addListener(() => inspector++);
      controller.logChanges.addListener(() => logs++);
      controller.addListener(() => plain++);

      controller.notifyListeners();

      expect(chrome, 1);
      expect(files, 1);
      expect(inspector, 1);
      expect(logs, 1);
      expect(plain, 1);
    });
  });

  group('Task 2: ErrorDetails widget and structured tab error', () {
    test('RepoTabState.setError stores GitException and exposes String lastError', () {
      final tab = RepoTabState(
        repoRoot: '/tmp/repo',
        branchStatus: const GitBranchStatus(),
        files: const [],
        operationState: RepoOperationState.none,
        refs: const [],
      );
      const ex = GitException(
        kind: GitErrorKind.unknown,
        message: 'Short error',
        stderr: 'fatal: something broke',
        exitCode: 128,
        commandLine: 'git fetch origin',
      );
      tab.setError(ex);
      expect(tab.lastError, 'Short error');
      expect(tab.lastErrorDetails, ex);

      tab.lastError = null;
      expect(tab.lastError, isNull);
      expect(tab.lastErrorDetails, isNull);
    });

    testWidgets('ErrorDetails expands to show command, exit code, and stderr', (
      tester,
    ) async {
      const ex = GitException(
        kind: GitErrorKind.unknown,
        message: 'Fetch failed',
        stderr: 'fatal: bad object',
        exitCode: 128,
        commandLine: 'git fetch origin',
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ErrorDetails.fromException(error: ex),
          ),
        ),
      );

      expect(find.text('Fetch failed'), findsOneWidget);
      expect(find.text('Command: git fetch origin'), findsNothing);

      await tester.tap(find.text('Details'));
      await tester.pumpAndSettle();

      expect(find.text('Command: git fetch origin'), findsOneWidget);
      expect(find.text('Exit code: 128'), findsOneWidget);
      expect(find.text('fatal: bad object'), findsOneWidget);
      expect(find.text('Copy Details'), findsOneWidget);
    });
  });

  group('Task 3: merge.conflictStyle diff3 real-git test', () {
    test('diff3 conflict style writes ||||||| markers into conflicted file', () async {
      final dir = await Directory.systemTemp.createTemp('salvage_q_diff3_');
      addTearDown(() async {
        if (await dir.exists()) await dir.delete(recursive: true);
      });

      final baseEnv = <String, String>{
        'GIT_CONFIG_GLOBAL': '/dev/null',
        'GIT_CONFIG_NOSYSTEM': '1',
      };
      Future<void> git(List<String> args) async {
        final res = await Process.run(
          'git',
          ['-c', 'user.name=Test', '-c', 'user.email=t@e.st', ...args],
          workingDirectory: dir.path,
          environment: baseEnv,
        );
        if (res.exitCode != 0) {
          fail('git ${args.join(' ')} failed: ${res.stderr}');
        }
      }

      await git(['init', '-b', 'main']);
      await git(['config', 'user.name', 'Test']);
      await git(['config', 'user.email', 't@e.st']);
      final file = File('${dir.path}/file.txt');
      await file.writeAsString('base\n');
      await git(['add', 'file.txt']);
      await git(['commit', '-m', 'base']);

      await git(['checkout', '-b', 'side']);
      await file.writeAsString('side\n');
      await git(['commit', '-am', 'side']);

      await git(['checkout', 'main']);
      await file.writeAsString('main\n');
      await git(['commit', '-am', 'main']);

      final runner = GitRunner();
      runner.extraConfig = const [
        '-c',
        'merge.conflictStyle=diff3',
        '-c',
        'rerere.enabled=true',
      ];
      final service = GitService(runner: runner);

      await expectLater(
        service.merge(dir.path, 'side'),
        throwsA(isA<GitException>()),
      );

      final content = await file.readAsString();
      expect(content, contains('|||||||'));
      expect(content, contains('base'));
    });
  });

  group('Task 4: SSH environment safety', () {
    test('buildEnvironmentForRemote sets safe GIT_SSH_COMMAND for remote ops', () {
      final runner = GitRunner(askPassScriptPath: '/tmp/askpass.sh');

      final interactive = runner.buildEnvironmentForRemote();
      expect(interactive['GIT_TERMINAL_PROMPT'], '0');
      expect(interactive['GIT_SSH_COMMAND'], 'ssh -o ConnectTimeout=20');
      expect(interactive['GIT_ASKPASS'], '/tmp/askpass.sh');
      expect(interactive['SSH_ASKPASS'], '/tmp/askpass.sh');
      expect(interactive['SSH_ASKPASS_REQUIRE'], 'force');

      final batch = runner.buildEnvironmentForRemote(batchMode: true);
      expect(batch['GIT_TERMINAL_PROMPT'], '0');
      expect(
        batch['GIT_SSH_COMMAND'],
        'ssh -o ConnectTimeout=20 -o BatchMode=yes',
      );

      final overridden = runner.buildEnvironmentForRemote(
        extra: const {'GIT_SSH_COMMAND': 'ssh -i /custom/key'},
      );
      expect(overridden['GIT_SSH_COMMAND'], 'ssh -i /custom/key');

      final local = runner.buildEnvironment();
      expect(local.containsKey('GIT_SSH_COMMAND'), isFalse);
      expect(local['GIT_TERMINAL_PROMPT'], '0');
    });
  });
}
