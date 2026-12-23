import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:smart_git_client/main.dart';
import 'package:smart_git_client/services/git_runner.dart';
import 'package:smart_git_client/services/git_service.dart';
import 'package:smart_git_client/state/git_controller.dart';
import 'package:smart_git_client/ui/layout/dock_toggle.dart';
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
  testWidgets("each dock's toggle hides and shows it without moving", (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final c = _controller();
    await tester.pumpWidget(SmartGitApp(controller: c));
    await tester.pump();
    // Welcome has no docks to toggle.
    expect(find.byType(DockToggle), findsNothing);

    c.debugAddRepoTabs([RepoTabState(repoRoot: '/r/a')]);
    c.selectPane(DockPane.console);
    await tester.pump();
    // At the top outer corners, and at the far right of the status bar.
    final left = tester.getRect(_toggle(DockSlot.left));
    final right = tester.getRect(_toggle(DockSlot.right));
    final bottom = tester.getRect(_toggle(DockSlot.bottom));
    expect(left.left, lessThan(4));
    expect(right.right, greaterThan(1276));
    expect(left.top, right.top);
    final strip = tester.getRect(find.byKey(const Key('dock_tab_strip_left')));
    expect(strip.contains(left.center), isTrue);
    expect(bottom.right, greaterThan(1276));
    expect(bottom.bottom, greaterThan(796));

    // Fits the narrowest window the app allows.
    tester.view.physicalSize = const Size(960, 620);
    await tester.pump();
    expect(tester.takeException(), isNull);
    tester.view.physicalSize = const Size(1280, 800);
    await tester.pump();

    for (final slot in DockSlot.values) {
      final dock = find.byKey(Key('dock_container_${slot.name}'));
      final before = c.paneLayout;
      final spot = tester.getRect(_toggle(slot));
      expect(dock, findsOneWidget);
      expect(_filled(tester, slot), isTrue);
      await tester.tap(_toggle(slot));
      await tester.pump();
      expect(dock, findsNothing);
      expect(_filled(tester, slot), isFalse);
      expect(tester.getRect(_toggle(slot)), spot);
      await tester.tap(_toggle(slot));
      await tester.pump();
      expect(dock, findsOneWidget);
      expect(_filled(tester, slot), isTrue);
      expect(c.paneLayout, before);
      expect(tester.getRect(_toggle(slot)), spot);
    }

    // With some panes minimized the toggle is on the rail, in the same spot.
    c.minimizePane(DockPane.refs);
    await tester.pump();
    expect(_toggle(DockSlot.left), findsOneWidget);
    expect(tester.getRect(_toggle(DockSlot.left)), left);

    // The icon also follows a dock that closes with its last tab.
    c.minimizePane(DockPane.console);
    await tester.pump();
    expect(_filled(tester, DockSlot.bottom), isFalse);

    // A dock with no panes has nothing to show, so no toggle.
    c.movePane(DockPane.console, DockSlot.left);
    c.movePane(DockPane.terminal, DockSlot.left);
    await tester.pump();
    expect(_toggle(DockSlot.bottom), findsNothing);

    c.setDiffExpanded(true);
    await tester.pump();
    expect(find.byType(DockToggle), findsNothing);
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
