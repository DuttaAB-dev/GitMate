import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:smart_git_client/main.dart';
import 'package:smart_git_client/services/git_exception.dart';
import 'package:smart_git_client/services/git_runner.dart';
import 'package:smart_git_client/services/git_service.dart';
import 'package:smart_git_client/state/git_controller.dart';
import 'package:smart_git_client/ui/widgets/error_details.dart';
import 'package:smart_git_client/ui/widgets/window_title_bar.dart';
import 'package:smart_vcs_kit/smart_vcs_kit.dart';

class _FakeGitRunner extends GitRunner {
  @override
  Future<CommandResult> run(
    List<String> args, {
    String? workingDirectory,
    String? stdin,
    Map<String, String>? environment,
    String? editor,
    bool readOnly = false,
    bool isDiff = false,
    Set<int> allowedExitCodes = const {0},
    void Function(GitProgress progress)? onProgress,
    void Function(String line)? onStderrLine,
    CommandCancelToken? cancelToken,
    Duration? timeout,
  }) async {
    return CommandResult(
      commandLine: 'git ${args.join(' ')}',
      stdout: 'git version 2.47.0\n',
      stderr: '',
      exitCode: 0,
      duration: Duration.zero,
    );
  }
}

void main() {
  testWidgets(
    'HomeScreen wires onAmendCommit, onRenameBranch, onDeleteBranch, onDiagnostics',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final controller = GitController(
        gitService: GitService(runner: _FakeGitRunner()),
      );
      addTearDown(controller.dispose);

      await tester.pumpWidget(SmartGitApp(controller: controller));
      await tester.pump();

      final titleBar = tester.widget<WindowTitleBar>(
        find.byType(WindowTitleBar),
      );
      final actions = titleBar.menuActions;
      expect(actions.onAmendCommit, isNotNull);
      expect(actions.onRenameBranch, isNotNull);
      expect(actions.onDeleteBranch, isNotNull);
      expect(actions.onDiagnostics, isNotNull);
    },
  );

  testWidgets('HomeScreen error banner renders ErrorDetails for tab error', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final controller = GitController(
      gitService: GitService(runner: _FakeGitRunner()),
    );
    addTearDown(controller.dispose);

    final tmp = Directory.systemTemp.createTempSync('sgc_parity_');
    addTearDown(() => tmp.deleteSync(recursive: true));

    await controller.openRepository(tmp.path);
    final tab = controller.activeTab!;
    tab.setError(
      const GitException(
        kind: GitErrorKind.nonFastForward,
        commandLine: 'git push origin main',
        exitCode: 1,
        stderr: 'rejected: non-fast-forward',
        message: 'Push failed',
      ),
    );
    controller.notifyListeners();

    await tester.pumpWidget(SmartGitApp(controller: controller));
    await tester.pump();

    expect(find.byType(ErrorDetails), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(ErrorDetails),
        matching: find.text('Push failed'),
      ),
      findsOneWidget,
    );
  });
}
