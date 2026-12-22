import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smart_git_client/hosting/gitlab/glab_provider.dart';
import 'package:smart_git_client/hosting/provider_registry.dart';
import 'package:smart_git_client/hosting/remote_url.dart';
import 'package:smart_git_client/state/git_controller.dart';
import 'package:smart_git_client/ui/widgets/hosting_settings_page.dart';
import 'package:smart_git_client/ui/widgets/pull_requests_view.dart';
import 'package:smart_vcs_kit/smart_vcs_kit.dart';

class _FakeCommandRunner extends CommandRunner {
  _FakeCommandRunner(this.handler);

  final CommandResult Function(List<String> args, {String? stdin}) handler;
  final List<List<String>> calls = [];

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
    calls.add(args);
    return handler(args, stdin: stdin);
  }
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets('HostingSettingsPage renders GitLab section and saves config', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final runner = _FakeCommandRunner((args, {stdin}) {
      final cmdLine = 'glab ${args.join(' ')}';
      if (args.contains('--version')) {
        return CommandResult(
          exitCode: 0,
          stdout: 'glab version 1.50.0 (2025-01-01)\n',
          stderr: '',
          duration: Duration.zero,
          commandLine: cmdLine,
        );
      }
      if (args.length >= 4 && args[0] == 'auth' && args[1] == 'status') {
        final host = args[3];
        if (host == 'gitlab.com') {
          return CommandResult(
            exitCode: 0,
            stdout: 'Logged in to gitlab.com as alice\n',
            stderr: '',
            duration: Duration.zero,
            commandLine: cmdLine,
          );
        }
        return CommandResult(
          exitCode: 1,
          stdout: '',
          stderr: 'Not logged in to $host\n',
          duration: Duration.zero,
          commandLine: cmdLine,
        );
      }
      return CommandResult(
        exitCode: 0,
        stdout: '[]',
        stderr: '',
        duration: Duration.zero,
        commandLine: cmdLine,
      );
    });

    final glab = GlabProvider(commandRunner: runner);
    final registry = ProviderRegistry()..register(glab);
    final controller = GitController(hostingRegistry: registry);
    addTearDown(controller.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: HostingSettingsPage(controller: controller)),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('scheduled for Phase 15'), findsNothing);
    expect(find.text('GitLab (`glab` CLI)'), findsOneWidget);
    expect(find.text('glab version 1.50.0 (2025-01-01)'), findsOneWidget);
    expect(find.text('gitlab.com account'), findsOneWidget);
    expect(find.text('Signed in as alice'), findsOneWidget);
    expect(find.text('Manage…'), findsOneWidget);

    // Save custom glab path.
    final pathField = find.widgetWithText(TextField, 'System auto-detect').last;
    await tester.enterText(pathField, '/opt/bin/glab');
    await tester.tap(find.widgetWithText(FilledButton, 'Apply').last);
    await tester.pumpAndSettle();
    expect(glab.customExecutablePath, '/opt/bin/glab');

    // Save self-managed GitLab host and verify auth row appears.
    final hostsField = find.widgetWithText(TextField, 'gitlab.company.com');
    await tester.enterText(hostsField, 'git.acme.internal');
    await tester.tap(find.widgetWithText(OutlinedButton, 'Save Hosts').last);
    await tester.pumpAndSettle();
    expect(glab.selfManagedHosts, ['git.acme.internal']);
    expect(find.text('git.acme.internal account'), findsOneWidget);
  });

  testWidgets('PullRequestsView uses Merge Request wording for GitLab', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final runner = _FakeCommandRunner((args, {stdin}) {
      return CommandResult(
        exitCode: 0,
        stdout: '[]',
        stderr: '',
        duration: Duration.zero,
        commandLine: 'glab ${args.join(' ')}',
      );
    });
    final glab = GlabProvider(commandRunner: runner);
    final registry = ProviderRegistry()..register(glab);
    final controller = GitController(hostingRegistry: registry);
    addTearDown(controller.dispose);
    final tab = RepoTabState(repoRoot: '/tmp/fake-repo')
      ..hostingProvider = glab
      ..remoteUrl = RemoteUrl.tryParse('https://gitlab.com/acme/app.git');

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PullRequestsView(
            controller: controller,
            tab: tab,
            onClose: () {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Merge Requests'), findsOneWidget);
    expect(find.text('New MR'), findsOneWidget);
    expect(find.text('No matching merge requests.'), findsOneWidget);
    expect(find.text('Select a merge request to view details.'), findsOneWidget);

    // Squeezed between open docks: scrolls instead of overflowing, and the
    // close button stays on screen.
    tester.view.physicalSize = const Size(340, 300);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(tester.getRect(find.byTooltip('Close')).right, lessThan(340));
  });
}
