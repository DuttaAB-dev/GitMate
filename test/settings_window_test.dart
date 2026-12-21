import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smart_git_client/services/git_runner.dart';
import 'package:smart_git_client/services/git_service.dart';
import 'package:smart_git_client/services/preferences_service.dart';
import 'package:smart_git_client/state/git_controller.dart';
import 'package:smart_git_client/ui/screens/settings_window_screen.dart';
import 'package:smart_vcs_kit/smart_vcs_kit.dart';

class _FakeGitRunner extends GitRunner {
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
    if (args.contains('--version')) {
      return const CommandResult(
        commandLine: 'git --version',
        stdout: 'git version 2.47.0\n',
        stderr: '',
        exitCode: 0,
        duration: Duration.zero,
      );
    }
    return CommandResult(
      commandLine: 'git ${args.join(' ')}',
      stdout: '',
      stderr: '',
      exitCode: allowedExitCodes.contains(1) ? 1 : 0,
      duration: Duration.zero,
    );
  }
}

void main() {
  testWidgets('SettingsWindowScreen renders all 8 D5 tabs without overflow', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    SharedPreferences.setMockInitialValues({});
    final prefs = await PreferencesService.create();
    final controller = GitController(
      gitService: GitService(runner: _FakeGitRunner()),
      prefs: prefs,
    );
    addTearDown(controller.dispose);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark(accent: AppAccent.gitGreen),
        home: SettingsWindowScreen(
          controller: controller,
          isStandaloneWindow: false,
        ),
      ),
    );
    await tester.pumpAndSettle();

    for (final tabLabel in [
      'General',
      'Appearance & Fonts',
      'Window & Chrome',
      'Git',
      'Repository & Diff',
      'Editor',
      'Hosting',
      'Keyboard Shortcuts',
    ]) {
      await tester.tap(find.text(tabLabel));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: 'Tab: $tabLabel');
    }

    // Verify Git tab option presence and keyboard shortcut search works.
    await tester.enterText(find.byType(TextField), 'Commit');
    await tester.pump();
    expect(find.text('Commit Changes'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
