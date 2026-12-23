import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:smart_git_client/models/git_models.dart';
import 'package:smart_git_client/services/git_runner.dart';
import 'package:smart_git_client/services/git_service.dart';
import 'package:smart_git_client/state/git_controller.dart';
import 'package:smart_git_client/ui/layout/dock_layout.dart';
import 'package:smart_git_client/ui/widgets/console_pane.dart';
import 'package:smart_git_client/ui/widgets/diff_tab_view.dart';
import 'package:smart_git_client/ui/widgets/file_status_table.dart';
import 'package:smart_git_client/ui/widgets/log_graph_view.dart';
import 'package:smart_git_client/ui/widgets/pinned_vertical_scrollbar.dart';
import 'package:smart_vcs_kit/smart_vcs_kit.dart';

CommandLogEntry _entry(String cmd, String? dir) => CommandLogEntry(
  timestamp: DateTime(2026),
  commandLine: cmd,
  exitCode: 0,
  stdout: '',
  stderr: '',
  duration: Duration.zero,
  workingDirectory: dir,
);

class _NoopRunner extends GitRunner {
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
  }) async => CommandResult(
    commandLine: args.join(' '),
    exitCode: 0,
    stdout: '',
    stderr: '',
    duration: Duration.zero,
  );
}

Widget _harness(PaneLayout initial, {void Function(PaneLayout)? onChanged}) {
  var layout = initial;
  return MaterialApp(
    home: Scaffold(
      body: ContextMenuHost(
        child: StatefulBuilder(
          builder: (context, setState) {
            void apply(PaneLayout l) {
              setState(() => layout = l);
              onChanged?.call(l);
            }

            return DockLayoutView(
              layout: layout,
              statusInfo: const Text('INFO'),
              center: const SizedBox.expand(),
              paneBuilder: (pane) => Text('BODY:${pane.name}'),
              onMovePane: (p, t, {index}) =>
                  apply(layout.movePane(p, t, index: index)),
              onSelectPane: (p) => apply(layout.selectPane(p)),
              onMinimizePane: (p) => apply(layout.minimizePane(p)),
              onShowOnlyPane: (p) => apply(layout.openFromRail(p)),
              onToggleDock: (s) =>
                  apply(layout.setCollapsed(s, !layout.isCollapsed(s))),
              onSetDockSize: (s, v) => apply(layout.setDockSize(s, v)),
            );
          },
        ),
      ),
    ),
  );
}

void main() {
  const consoleIcon = Key('rail_pane_console');

  testWidgets('status bar keeps its info and hosts the bottom dock controls', (
    tester,
  ) async {
    await tester.pumpWidget(
      _harness(
        PaneLayout.defaults()
            .minimizePane(DockPane.blame)
            .movePane(DockPane.blame, DockSlot.bottom),
      ),
    );
    final bar = find.byKey(const Key('status_bar'));
    expect(find.descendant(of: bar, matching: find.text('INFO')), findsOneWidget);
    // The pane icons, then the toggle at the right edge.
    final toggle = find.byKey(const Key('toggle_dock_bottom_button'));
    final rail = find.byKey(const Key('dock_rail_bottom'));
    expect(
      find.descendant(of: rail, matching: find.byType(IconButton)),
      findsNWidgets(3),
    );
    expect(tester.getRect(toggle).right, greaterThan(790));
    expect(
      tester.getCenter(find.byKey(consoleIcon)).dx,
      lessThan(tester.getCenter(toggle).dx),
    );

    for (final pane in ['console', 'terminal', 'blame']) {
      await tester.tap(find.byKey(Key('rail_pane_$pane')));
      await tester.pump();
      expect(find.text('BODY:$pane'), findsOneWidget);
    }
    // Everything is open: only the toggle is left, and the info stays.
    expect(
      find.descendant(of: rail, matching: find.byType(IconButton)),
      findsNothing,
    );
    expect(toggle, findsOneWidget);
    expect(find.text('INFO'), findsOneWidget);

    // Minimizing the last open tab hides the dock.
    for (final pane in ['blame', 'console', 'terminal']) {
      expect(find.byKey(const Key('dock_container_bottom')), findsOneWidget);
      await tester.tap(find.byKey(Key('minimize_pane_${pane}_button')));
      await tester.pump();
    }
    expect(find.byKey(const Key('dock_container_bottom')), findsNothing);
    expect(find.byKey(consoleIcon), findsOneWidget);
    expect(find.text('INFO'), findsOneWidget);
  });

  testWidgets('dropping before a tab accounts for minimized panes', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    PaneLayout? latest;
    await tester.pumpWidget(
      _harness(
        PaneLayout.defaults()
            .setDockSize(DockSlot.left, 400)
            .setDockSize(DockSlot.right, 600)
            .minimizePane(DockPane.diff),
        onChanged: (l) => latest = l,
      ),
    );
    final g = await tester.startGesture(
      tester.getCenter(find.byKey(const Key('dock_tab_refs'))),
    );
    await g.moveBy(const Offset(40, 0));
    await tester.pump();
    await g.moveTo(tester.getCenter(find.byKey(const Key('dock_tab_history'))));
    await tester.pump();
    await g.up();
    await tester.pumpAndSettle();
    expect(latest!.panesIn(DockSlot.right), [
      DockPane.diff,
      DockPane.commit,
      DockPane.refs,
      DockPane.history,
      DockPane.blame,
    ]);
  });

  test('each repository has its own console log', () {
    final c = GitController();
    addTearDown(c.dispose);
    final a = RepoTabState(repoRoot: '/r/a');
    final nested = RepoTabState(repoRoot: '/r/a/sub');
    final b = RepoTabState(repoRoot: '/r/ab');
    c.debugAddRepoTabs([a, nested, b]);
    c.addCommandLog(_entry('one', '/r/a'));
    c.addCommandLog(_entry('two', '/r/a/sub/x'));
    c.addCommandLog(_entry('three', '/r/ab'));
    c.addCommandLog(_entry('nowhere', null));
    c.addCommandLog(_entry('elsewhere', '/tmp'));
    List<String> cmds(RepoTabState t) =>
        [for (final e in t.commandLog) e.commandLine];
    expect(cmds(a), ['one']);
    expect(cmds(nested), ['two']);
    expect(cmds(b), ['three']);
    c.clearCommandLog(a);
    expect(cmds(a), isEmpty);
    expect(cmds(b), ['three']);

    c.toggleConsole();
    expect(c.consoleExpanded, isTrue);
    c.toggleConsole();
    expect(c.consoleExpanded, isFalse);
  });

  testWidgets('ConsolePane fits the narrowest dock', (tester) async {
    final c = GitController();
    addTearDown(c.dispose);
    final tab = RepoTabState(repoRoot: '/r/a')
      ..commandLog.add(_entry('git status --porcelain=v2', '/r/a'));
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 160,
              height: 300,
              child: ConsolePane(controller: c, tab: tab),
            ),
          ),
        ),
      ),
    );
    expect(find.text('1 command'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('graph view fits between open docks', (tester) async {
    final c = GitController(gitService: GitService(runner: _NoopRunner()));
    addTearDown(c.dispose);
    final tab = RepoTabState(repoRoot: '/r/a');
    addTearDown(tester.view.reset);
    tester.view.devicePixelRatio = 1;
    for (final size in const [Size(300, 170), Size(572, 424), Size(1200, 700)]) {
      tester.view.physicalSize = size;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: LogGraphView(controller: c, tab: tab, onClose: () {}),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: '$size');
      expect(
        tester.getRect(find.byTooltip('Back to files')).right,
        lessThanOrEqualTo(size.width),
      );
      await tester.tap(find.text('More'), warnIfMissed: false);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: '$size with filters');
    }
  });

  test('docks and their toggles are off while only the diff is shown', () {
    final c = GitController();
    addTearDown(c.dispose);
    final tab = RepoTabState(repoRoot: '/r/a');
    c.debugAddRepoTabs([tab]);
    expect(c.docksVisible, isTrue);
    c.setDiffExpanded(true);
    expect(c.docksVisible, isFalse);
    final before = c.paneLayout;
    c.toggleConsole();
    c.toggleLeftPane();
    c.toggleInspectorPane();
    expect(c.paneLayout, before);
    // The graph takes precedence over the expanded diff and has docks.
    tab.showLogView = true;
    expect(c.docksVisible, isTrue);
  });

  testWidgets('diff tab has its own status bar', (tester) async {
    final c = GitController();
    addTearDown(c.dispose);
    final diff = DiffTabState(
      key: 'k',
      title: 'a.txt',
      description: 'a.txt (staged)',
      content: (
        files: const [
          DiffFile(
            path: 'a.txt',
            hunks: [
              DiffHunk(
                header: '@@ -1 +1,2 @@',
                oldStart: 1,
                oldCount: 1,
                newStart: 1,
                newCount: 2,
                lines: [
                  DiffLine(
                    type: DiffLineType.context,
                    text: 'x',
                    oldLineNumber: 1,
                    newLineNumber: 1,
                  ),
                  DiffLine(
                    type: DiffLineType.added,
                    text: 'y',
                    newLineNumber: 2,
                  ),
                ],
              ),
            ],
          ),
        ],
        newFileText: null,
        unversionedPreview: null,
        error: null,
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: DiffTabView(controller: c, diff: diff)),
      ),
    );
    final bar = find.byKey(const Key('diff_status_bar'));
    expect(
      find.descendant(
        of: bar,
        matching: find.text('1 hunk  ·  1 added, 0 removed, 0 modified'),
      ),
      findsOneWidget,
    );
    expect(find.byKey(const Key('dock_rail_bottom')), findsNothing);
  });

  testWidgets('pill icons are equally far from the pill edges', (tester) async {
    await tester.pumpWidget(_harness(PaneLayout.defaults()));
    final tab = find.byKey(const Key('dock_tab_project'));
    final pill = tester.getRect(
      find.descendant(
        of: tab,
        matching: find.byWidgetPredicate(
          (w) => w is DecoratedBox &&
              (w.decoration as BoxDecoration).borderRadius != null,
        ),
      ),
    );
    final icon = tester.getRect(
      find.descendant(of: tab, matching: find.byIcon(DockPane.project.icon)),
    );
    final minus = tester.getRect(
      find.descendant(of: tab, matching: find.byIcon(Icons.remove)),
    );
    // The minus glyph fills only the middle of its box: ~2.5px blank a side.
    final right = pill.right - minus.right + 2.5;
    expect(right, closeTo(icon.left - pill.left, 1.0));
  });

  testWidgets('table scrollbar spans the list and stays at the visible edge', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final c = GitController(gitService: GitService(runner: _NoopRunner()));
    addTearDown(c.dispose);
    final tab = RepoTabState(repoRoot: '/r/a')
      ..files = [
        for (var i = 0; i < 80; i++)
          GitFileStatus(
            path: 'dir/file_$i.txt',
            indexStatus: ' ',
            worktreeStatus: 'M',
          ),
      ];
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(platform: TargetPlatform.linux),
        home: ContextMenuHost(
          child: Scaffold(body: FileStatusTable(controller: c, tab: tab)),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final list = tester.getRect(find.byType(ListView));
    final bar = find.descendant(
      of: find.byType(PinnedVerticalScrollbar),
      matching: find.byType(Scrollbar),
    );
    // Starts below the header row and reaches the bottom of the table.
    expect(tester.getRect(bar).top, list.top);
    expect(tester.getRect(bar).bottom, 400);

    // Dragging from the top of the visible right edge all the way down
    // reaches the last row, before and after scrolling sideways.
    final position = tester
        .state<ScrollableState>(
          find.descendant(
            of: find.byType(ListView),
            matching: find.byType(Scrollable),
          ),
        )
        .position;
    for (final sideways in [0.0, 60.0]) {
      tester
          .widget<SingleChildScrollView>(find.byType(SingleChildScrollView))
          .controller!
          .jumpTo(sideways);
      position.jumpTo(1);
      await tester.pump();
      // Let the bar fade in; a hidden one cannot be dragged.
      await tester.pump(const Duration(milliseconds: 400));
      final g = await tester.startGesture(
        Offset(396, list.top + 6),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump();
      await g.moveBy(Offset(0, list.height));
      await tester.pump();
      await g.up();
      await tester.pumpAndSettle();
      expect(position.pixels, position.maxScrollExtent, reason: '$sideways');
    }
  });
}
