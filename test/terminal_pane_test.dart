import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:smart_git_client/main.dart';
import 'package:smart_git_client/models/toolbar_models.dart';
import 'package:smart_git_client/services/git_runner.dart';
import 'package:smart_git_client/services/git_service.dart';
import 'package:smart_git_client/state/git_controller.dart';
import 'package:smart_git_client/ui/widgets/terminal_pane.dart';
import 'package:smart_vcs_kit/smart_vcs_kit.dart';

import 'support/fake_terminal.dart';

class _CountingRunner extends GitRunner {
  int statusCalls = 0;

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
    if (args.contains('status')) statusCalls++;
    return CommandResult(
      commandLine: args.join(' '),
      exitCode: 0,
      stdout: '',
      stderr: '',
      duration: Duration.zero,
    );
  }
}

void main() {
  late FakeTerminals shells;
  late _CountingRunner runner;
  late GitController c;
  final a = RepoTabState(repoRoot: '/r/a');
  final b = RepoTabState(repoRoot: '/r/b');

  Future<void> pumpApp(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    shells = FakeTerminals();
    runner = _CountingRunner();
    c = GitController(
      gitService: GitService(runner: runner),
      terminalLauncher: shells.launch,
    );
    addTearDown(c.dispose);
    a.terminal = null;
    b.terminal = null;
    c.debugAddRepoTabs([a, b]);
    await tester.pumpWidget(SmartGitApp(controller: c));
    await tester.pumpAndSettle();
  }

  Future<void> chord(
    WidgetTester tester,
    LogicalKeyboardKey modifier,
    LogicalKeyboardKey key,
  ) async {
    await tester.sendKeyDownEvent(modifier);
    await tester.sendKeyEvent(key);
    await tester.sendKeyUpEvent(modifier);
    await tester.pumpAndSettle();
  }

  Future<void> altF12(WidgetTester tester) =>
      chord(tester, LogicalKeyboardKey.altLeft, LogicalKeyboardKey.f12);

  testWidgets('opens from the bottom dock and gets the keyboard', (
    tester,
  ) async {
    await pumpApp(tester);
    expect(shells.started, isEmpty, reason: 'no shell until it is opened');

    await tester.tap(find.byKey(const Key('rail_pane_terminal')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('dock_tab_terminal')), findsOneWidget);
    expect(shells.started.single.spec.workingDirectory, '/r/b');
    expect(shells.started.single.spec.columns, greaterThan(80));

    // Ctrl+W is "delete word" here, not "close tab".
    await chord(
      tester,
      LogicalKeyboardKey.controlLeft,
      LogicalKeyboardKey.keyW,
    );
    expect(shells.started.single.input.toString(), contains('\x17'));
    expect(c.tabs, [a, b]);

    // Alt+F12 hides it and brings back the same shell.
    await altF12(tester);
    expect(find.byType(TerminalPane), findsNothing);
    expect(shells.started.single.closed, isFalse);
    await altF12(tester);
    expect(find.byType(TerminalPane), findsOneWidget);
    expect(shells.started, hasLength(1));
    expect(tester.takeException(), isNull);
  });

  testWidgets('each repository has its own shell; dock tabs keep it', (
    tester,
  ) async {
    await pumpApp(tester);
    c.toggleTerminal();
    await tester.pumpAndSettle();
    c.toggleConsole();
    await tester.pumpAndSettle();
    expect(find.byType(TerminalPane), findsNothing);
    c.selectPane(DockPane.terminal);
    await tester.pumpAndSettle();
    expect(shells.started, hasLength(1));

    c.setActiveTab(c.entries.length - 2);
    await tester.pumpAndSettle();
    expect(
      [for (final s in shells.started) s.spec.workingDirectory],
      ['/r/b', '/r/a'],
    );
    expect(shells.started.first.closed, isFalse);
  });

  testWidgets('a finished command refreshes the file list', (tester) async {
    await pumpApp(tester);
    c.toggleTerminal();
    await tester.pumpAndSettle();
    final before = runner.statusCalls;
    b.terminal!.terminal.textInput('\r');
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();
    expect(runner.statusCalls, greaterThan(before));
  });

  testWidgets('closing a tab asks before stopping a command', (tester) async {
    await pumpApp(tester);
    c.toggleTerminal();
    await tester.pumpAndSettle();
    final shell = shells.started.single..busy = true;

    final kept = c.closeTab(c.activeIndex);
    await tester.pumpAndSettle();
    expect(find.text('Stop Running Commands?'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    await kept;
    expect(c.tabs, [a, b]);
    expect(shell.closed, isFalse);

    final closed = c.closeTab(c.activeIndex);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Stop and Close'));
    await tester.pumpAndSettle();
    await closed;
    expect(c.tabs, [a]);
    expect(shell.closed, isTrue);
  });

  testWidgets('an idle shell is closed with its tab, without asking', (
    tester,
  ) async {
    await pumpApp(tester);
    c.toggleTerminal();
    await tester.pumpAndSettle();
    await c.closeOtherTabs(c.entries.indexWhere(
      (e) => e is RepoTabEntry && e.repo == a,
    ));
    await tester.pumpAndSettle();
    expect(shells.started.first.closed, isTrue);
  });

  testWidgets('fits the narrowest dock and shows an exit', (tester) async {
    await pumpApp(tester);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 160,
              height: 120,
              child: TerminalPane(controller: c, tab: a),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    shells.started.single.exit(2);
    await tester.pumpAndSettle();
    expect(find.text('Shell exited (code 2)'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.tap(find.byTooltip('Restart Terminal'));
    await tester.pumpAndSettle();
    expect(shells.started, hasLength(2));
    expect(find.text('/r/a'), findsOneWidget);
  });

  test('the toolbar no longer has a terminal button', () {
    expect(ToolbarItem.tryParse('terminal'), isNull);
  });
}
