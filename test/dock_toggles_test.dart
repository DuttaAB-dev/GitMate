import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:smart_git_client/main.dart';
import 'package:smart_git_client/services/git_runner.dart';
import 'package:smart_git_client/services/git_service.dart';
import 'package:smart_git_client/state/git_controller.dart';
import 'package:smart_git_client/ui/widgets/dock_toggles.dart';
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

GitController _controller() {
  final c = GitController(gitService: GitService(runner: _FakeGitRunner()));
  addTearDown(c.dispose);
  return c;
}

Finder _toggle(DockSlot slot) => find.byKey(Key('toggle_dock_${slot.name}_button'));

bool _filled(WidgetTester tester, DockSlot slot) =>
    (tester
                .widget<CustomPaint>(
                  find.descendant(
                    of: _toggle(slot),
                    matching: find.byWidgetPredicate(
                      (w) => w is CustomPaint && w.painter is DockIconPainter,
                    ),
                  ),
                )
                .painter!
            as DockIconPainter)
        .open;

void main() {
  testWidgets('title bar toggles hide and show each dock', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final c = _controller();
    await tester.pumpWidget(SmartGitApp(controller: c));
    await tester.pump();
    // Welcome has no docks to toggle.
    expect(find.byType(DockToggles), findsNothing);

    c.debugAddRepoTabs([RepoTabState(repoRoot: '/r/a')]);
    c.selectPane(DockPane.console);
    await tester.pump();
    expect(
      tester.getCenter(_toggle(DockSlot.left)).dx,
      lessThan(tester.getCenter(_toggle(DockSlot.bottom)).dx),
    );
    expect(
      tester.getCenter(_toggle(DockSlot.bottom)).dx,
      lessThan(tester.getCenter(_toggle(DockSlot.right)).dx),
    );

    // Fits the narrowest window the app allows.
    tester.view.physicalSize = const Size(960, 620);
    await tester.pump();
    expect(tester.takeException(), isNull);
    tester.view.physicalSize = const Size(1280, 800);
    await tester.pump();

    for (final slot in DockSlot.values) {
      final dock = find.byKey(Key('dock_container_${slot.name}'));
      final before = c.paneLayout;
      expect(dock, findsOneWidget);
      expect(_filled(tester, slot), isTrue);
      await tester.tap(_toggle(slot));
      await tester.pump();
      expect(dock, findsNothing);
      expect(_filled(tester, slot), isFalse);
      await tester.tap(_toggle(slot));
      await tester.pump();
      expect(dock, findsOneWidget);
      expect(_filled(tester, slot), isTrue);
      expect(c.paneLayout, before);
    }

    // The icon also follows a dock that closes with its last tab.
    c.minimizePane(DockPane.console);
    await tester.pump();
    expect(_filled(tester, DockSlot.bottom), isFalse);

    // A dock with no panes has nothing to show.
    c.movePane(DockPane.console, DockSlot.left);
    c.movePane(DockPane.terminal, DockSlot.left);
    await tester.pump();
    final empty = c.paneLayout;
    await tester.tap(_toggle(DockSlot.bottom));
    await tester.pump();
    expect(c.paneLayout, empty);

    c.setDiffExpanded(true);
    await tester.pump();
    expect(find.byType(DockToggles), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 5));
  });

  test('showing a dock restores the tabs and selection it had', () {
    final c = _controller();
    c.debugAddRepoTabs([RepoTabState(repoRoot: '/r/a')]);
    c.minimizePane(DockPane.blame);
    c.selectPane(DockPane.history);
    final before = c.paneLayout;
    c.toggleDock(DockSlot.right);
    expect(c.paneLayout.isCollapsed(DockSlot.right), isTrue);
    c.toggleDock(DockSlot.right);
    expect(c.paneLayout, before);

    // Hidden tabs that have moved away since: show whatever is there.
    c.minimizePane(DockPane.refs);
    c.toggleDock(DockSlot.left);
    c.movePane(DockPane.project, DockSlot.right);
    c.toggleDock(DockSlot.left);
    expect(c.paneLayout.shownPanesIn(DockSlot.left), [DockPane.refs]);
  });
}
