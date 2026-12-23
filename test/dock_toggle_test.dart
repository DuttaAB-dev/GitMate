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
    expect(find.byType(DockIcon), findsNothing);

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
    // The separator under it continues the tab strip's border.
    final strip = tester.getRect(find.byKey(const Key('dock_tab_strip_left')));
    final line = tester.getRect(find.byKey(const Key('dock_separator_left')));
    expect(line.bottom, strip.bottom);
    expect(left.bottom, lessThanOrEqualTo(line.top));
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

    // Minimizing a pane does not move it either.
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
    expect(find.byType(DockIcon), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('pane icons stay, and are accented while the pane is open', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final c = _controller();
    await tester.pumpWidget(SmartGitApp(controller: c));
    c.debugAddRepoTabs([RepoTabState(repoRoot: '/r/a')]);
    await tester.pump();
    final green = Theme.of(
      tester.element(find.byKey(const Key('dock_rail_left'))),
    ).colorScheme.primary;
    Finder icon(DockPane pane) => find.byKey(Key('rail_pane_${pane.name}'));
    void check() {
      for (final pane in DockPane.values) {
        final color = tester
            .widget<Icon>(
              find.descendant(of: icon(pane), matching: find.byType(Icon)),
            )
            .color;
        expect(
          color == green,
          !c.paneLayout.isMinimized(pane),
          reason: pane.name,
        );
      }
    }

    // Both side docks have every tab open.
    check();

    // A tab behind another comes to the front; the front one is minimized.
    await tester.tap(icon(DockPane.refs));
    await tester.pump();
    expect(c.paneLayout.activePaneIn(DockSlot.left), DockPane.refs);
    expect(c.paneLayout.isMinimized(DockPane.project), isFalse);
    await tester.tap(icon(DockPane.refs));
    await tester.pump();
    expect(c.paneLayout.isMinimized(DockPane.refs), isTrue);
    check();
    await tester.tap(icon(DockPane.refs));
    await tester.pump();
    expect(c.paneLayout.isMinimized(DockPane.refs), isFalse);
    check();

    // With little height left the rail scrolls instead of overflowing.
    c.selectPane(DockPane.console);
    c.setDockSize(DockSlot.bottom, 500);
    tester.view.physicalSize = const Size(1280, 760);
    await tester.pump();
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('the refs filter is as tall as the project search, and as dark', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final c = _controller();
    await tester.pumpWidget(SmartGitApp(controller: c));
    c.debugAddRepoTabs([RepoTabState(repoRoot: '/r/a')]);
    await tester.pump();

    // The drawn frame, which can be smaller than the field around it.
    double frameHeight(Finder field) => tester
        .getSize(
          find.descendant(
            of: field,
            matching: find.byWidgetPredicate(
              (w) => '${w.runtimeType}' == '_BorderContainer',
            ),
          ),
        )
        .height;
    Color? fill(Finder field) =>
        tester.widget<TextField>(field).decoration!.fillColor;

    final search = find.byKey(const Key('project_tree_search'));
    final dark = Theme.of(tester.element(search)).scaffoldBackgroundColor;
    expect(frameHeight(search), 28);
    expect(fill(search), dark);

    c.selectPane(DockPane.refs);
    await tester.pump();
    final refs = find.byKey(const Key('refs_filter'));
    expect(frameHeight(refs), 28);
    expect(fill(refs), dark);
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
