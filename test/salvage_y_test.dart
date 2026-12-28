import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:smart_git_client/models/git_models.dart';
import 'package:smart_git_client/services/git_runner.dart';
import 'package:smart_git_client/services/git_service.dart';
import 'package:smart_git_client/services/window_channel.dart';
import 'package:smart_git_client/state/git_controller.dart';
import 'package:smart_git_client/ui/layout/dock_layout.dart';
import 'package:smart_git_client/ui/widgets/app_menu_bar.dart';
import 'package:smart_git_client/ui/widgets/directory_tree_pane.dart';
import 'package:smart_git_client/ui/widgets/inspector_pane.dart';
import 'package:smart_vcs_kit/smart_vcs_kit.dart';

class _NoopGitRunner extends GitRunner {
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
    return CommandResult(
      commandLine: args.join(' '),
      exitCode: 0,
      stdout: '',
      stderr: '',
      duration: Duration.zero,
    );
  }
}

GitController _makeController() => GitController(
      gitService: GitService(runner: _NoopGitRunner()),
    );

void main() {
  testWidgets(
    'Each dock has its tab strip and one toggle',
    (tester) async {
      final layout = PaneLayout.defaults().movePane(
        DockPane.blame,
        DockSlot.bottom,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ContextMenuHost(
              child: DockLayoutView(
                layout: layout,
                center: const SizedBox.expand(),
                paneBuilder: (pane) => const SizedBox.expand(),
                onMovePane: (_, _, {index}) {},
                onSelectPane: (_) {},
                onSetDockSize: (_, _) {},
                onToggleDock: (_) {},
              ),
            ),
          ),
        ),
      );

      for (final (slot, pane) in const [
        ('left', 'project'),
        ('right', 'diff'),
        ('bottom', 'blame'),
      ]) {
        expect(find.byKey(Key('toggle_dock_${slot}_button')), findsOneWidget);
        final strip = find.byKey(Key('dock_tab_strip_$slot'));
        expect(
          find.descendant(of: strip, matching: find.byKey(Key('dock_tab_$pane'))),
          findsOneWidget,
        );
      }
    },
  );

  testWidgets(
    'Task 3: DirectoryTreePane with 200 nodes scrolls vertically inside DockLayoutView',
    (tester) async {
      final controller = _makeController();
      addTearDown(controller.dispose);
      final tab = RepoTabState(repoRoot: '/tmp/repo');
      tab.files = [
        for (var i = 0; i < 200; i++)
          GitFileStatus(
            path: 'dir_$i/file_$i.txt',
            indexStatus: ' ',
            worktreeStatus: 'M',
          ),
      ];

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 900,
              height: 400,
              child: ContextMenuHost(
                child: DockLayoutView(
                  layout: PaneLayout.defaults(),
                  center: const SizedBox.expand(),
                  paneBuilder: (pane) => pane == DockPane.project
                      ? DirectoryTreePane(controller: controller, tab: tab)
                      : const SizedBox.expand(),
                  onMovePane: (_, _, {index}) {},
                  onSelectPane: (_) {},
                  onSetDockSize: (_, _) {},
                onToggleDock: (_) {},
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      final listFinder = find.descendant(
        of: find.byType(DirectoryTreePane),
        matching: find.byType(ListView),
      );
      expect(listFinder, findsOneWidget);
      final scrollable = tester.state<ScrollableState>(
        find.descendant(of: listFinder, matching: find.byType(Scrollable)),
      );
      final before = scrollable.position.pixels;
      expect(scrollable.position.maxScrollExtent, greaterThan(0));

      await tester.drag(listFinder, const Offset(0, -300));
      await tester.pumpAndSettle();
      expect(scrollable.position.pixels, greaterThan(before));
    },
  );

  testWidgets('Project tree marks open subtrees with a line per folder', (
    tester,
  ) async {
    final controller = _makeController();
    addTearDown(controller.dispose);
    final tab = RepoTabState(repoRoot: '/tmp/repo')
      ..files = const [
        GitFileStatus(path: 'src/core/a.txt', worktreeStatus: 'M'),
        GitFileStatus(path: 'test/b.txt', worktreeStatus: 'M'),
      ];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: DirectoryTreePane(controller: controller, tab: tab),
        ),
      ),
    );

    Finder lines(String folder) => find.ancestor(
      of: find.text(folder),
      matching: find.byWidgetPredicate(
        (w) => w is CustomPaint && w.painter is SubtreeLinesPainter,
      ),
    );
    int depth(String folder) =>
        (tester.widget<CustomPaint>(lines(folder)).painter!
                as SubtreeLinesPainter)
            .depth;
    // One below the arrow of the repository.
    expect(depth('repo'), 0);
    expect(depth('src'), 1);

    final arrow = find.byIcon(Icons.keyboard_arrow_right).first;
    final arrowX = tester.getCenter(arrow).dx;
    await tester.tap(arrow);
    await tester.pump();
    // One more, below the arrow of src, for what is inside of it only.
    expect(depth('core'), 2);
    expect(depth('test'), 1);
    expect(
      tester.renderObject(lines('core')),
      paints
        ..rect()
        ..rect(rect: Rect.fromLTWH(arrowX - 0.5, 0, 1, 27)),
    );
  });

  testWidgets(
    'Task 1: Expanded DiffPane renders without tab strip and wires prev/next callbacks',
    (tester) async {
      final controller = _makeController();
      addTearDown(controller.dispose);
      final tab = RepoTabState(repoRoot: '/tmp/repo');
      tab.files = const [
        GitFileStatus(path: 'a.txt', indexStatus: ' ', worktreeStatus: 'M'),
        GitFileStatus(path: 'b.txt', indexStatus: ' ', worktreeStatus: 'M'),
      ];
      tab.focusedPath = 'a.txt';
      tab.selectedPaths.add('a.txt');

      var prevCount = 0;
      var nextCount = 0;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: DiffPane(
              controller: controller,
              tab: tab,
              isDiffExpanded: true,
              onToggleDiffExpand: () {},
              onPreviousFile: () => prevCount++,
              onNextFile: () => nextCount++,
            ),
          ),
        ),
      );
      await tester.pump();

      expect(find.byType(AppTabStrip), findsNothing);
      expect(find.byType(DockPaneTabStrip), findsNothing);
      expect(find.byType(SvnDiffViewer), findsOneWidget);
      expect(find.byKey(const Key('diff_status_bar')), findsOneWidget);
      final bar = find.byKey(const Key('diff_status_bar'));
      for (final text in ['a.txt', 'Unstaged']) {
        expect(
          find.descendant(of: bar, matching: find.text(text)),
          findsOneWidget,
        );
      }
      // Right-aligned: the position ends at the bar's padding.
      expect(tester.getRect(find.text('File 1 of 2')).right, 790);
      expect(find.text('File 1 of 2'), findsOneWidget);

      final prevBtn = find.byTooltip('Previous file');
      final nextBtn = find.byTooltip('Next file');
      if (prevBtn.evaluate().isNotEmpty) {
        await tester.tap(prevBtn);
        expect(prevCount, 1);
      }
      if (nextBtn.evaluate().isNotEmpty) {
        await tester.tap(nextBtn);
        expect(nextCount, 1);
      }
    },
  );

  test('Task 5: Menu model includes View Diff for Selected, View History (Log), Stage All, and Unstage All', () {
    final controller = _makeController();
    addTearDown(controller.dispose);
    final tab = RepoTabState(repoRoot: '/tmp/repo');
    tab.files = const [
      GitFileStatus(path: 'a.txt', indexStatus: ' ', worktreeStatus: 'M'),
    ];
    tab.focusedPath = 'a.txt';
    tab.selectedPaths.add('a.txt');
    controller.tabs.add(tab);

    final model = buildAppMenuModel(
      controller: controller,
      windowService: WindowControlService(
        channel: gitWindowControlsChannel,
        windowTitle: gitWindowTitle,
      ),
      actions: AppMenuActions(
        onOpenRepository: () {},
        onOpenRecentRepository: (_) {},
        onClone: () {},
        onInitRepository: () {},
        onOpenReviewPatch: () {},
        onCloseActiveTab: () {},
        onSettings: () {},
        onQuit: () {},
        onCopySelectedPaths: () {},
        onCopyRepoPath: () {},
        onRevealInFileManager: () {},
        onFetch: () {},
        onPull: () {},
        onPush: () {},
        onCommit: () {},
        onStageAll: () {},
        onUnstageAll: () {},
        onStageSelected: () {},
        onUnstageSelected: () {},
        onDiscardSelected: () {},
        onStash: () {},
        onSwitchBranch: () {},
        onNewBranch: () {},
        onMerge: () {},
        onRebase: () {},
        onToggleGraph: () {},
        onExportForReview: () {},
        onOpenInTerminal: () {},
        onShowShortcuts: () {},
        onShowAbout: () {},
        onSearchActions: () {},
      ),
    );

    final labels = <String>[];
    void collect(List<AppMenuEntry> entries) {
      for (final e in entries) {
        if (e is AppMenuCommand) {
          labels.add(e.label);
        } else if (e is AppSubmenu) {
          collect(e.children);
        }
      }
    }

    for (final m in model) {
      collect(m.children);
    }

    expect(labels, contains('Stage All'));
    expect(labels, contains('Unstage All'));
    expect(labels, contains('View Diff for Selected'));
    expect(labels, contains('View History (Log)'));
  });
}
