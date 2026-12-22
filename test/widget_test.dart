import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:smart_git_client/main.dart';
import 'package:smart_git_client/services/git_runner.dart';
import 'package:smart_git_client/services/git_service.dart';
import 'package:smart_git_client/state/git_controller.dart';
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
  testWidgets('SmartGitApp renders welcome view with green accent and chrome', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final controller = GitController(
      gitService: GitService(runner: _FakeGitRunner()),
    );
    addTearDown(controller.dispose);

    await tester.pumpWidget(SmartGitApp(controller: controller));
    await tester.pump();

    expect(find.text('Smart Git Client'), findsWidgets);
    expect(find.text('Open Repository'), findsOneWidget);
    expect(find.text('Clone Repository'), findsOneWidget);
    expect(find.text('Init Repository'), findsOneWidget);
    // Welcome has a plain status bar: no console, no dock controls.
    expect(find.byKey(const Key('status_bar')), findsOneWidget);
    expect(find.byKey(const Key('rail_pane_console')), findsNothing);
    expect(find.byKey(const Key('expand_dock_bottom_button')), findsNothing);
    expect(find.text('File'), findsOneWidget);
    expect(find.text('Repository'), findsOneWidget);
    expect(find.text('Branch'), findsNWidgets(2)); // menu bar + toolbar

    final materialApp = tester.widget<MaterialApp>(find.byType(MaterialApp));
    expect(
      materialApp.darkTheme?.colorScheme.primary,
      AppAccent.gitGreen.darkPrimary,
    );
    expect(
      materialApp.theme?.colorScheme.primary,
      AppAccent.gitGreen.lightPrimary,
    );
  });
}
