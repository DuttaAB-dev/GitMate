import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:smart_git_client/models/git_models.dart';
import 'package:smart_git_client/models/toolbar_models.dart';
import 'package:smart_git_client/services/git_runner.dart';
import 'package:smart_git_client/services/git_service.dart';
import 'package:smart_git_client/state/git_controller.dart';
import 'package:smart_git_client/ui/widgets/file_status_table.dart';
import 'package:smart_git_client/ui/widgets/top_toolbar.dart';
import 'package:smart_vcs_kit/smart_vcs_kit.dart';

class _FakeGitRunner extends GitRunner {
  _FakeGitRunner(this.onRun);

  final Future<CommandResult> Function(List<String> args) onRun;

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
  }) => onRun(args);
}

class _FakeGitService extends GitService {
  _FakeGitService({super.runner});

  @override
  Future<String> gitDir(String repoPath) async => '$repoPath/.git';

  @override
  Future<(GitBranchStatus, List<GitFileStatus>)> status(
    String repoPath, {
    String untrackedFiles = 'all',
    bool showIgnored = false,
    bool ignoreSubmodules = false,
  }) async => (const GitBranchStatus(head: 'main'), <GitFileStatus>[]);

  @override
  Future<RepoOperationState> operationState(String repoPath) async =>
      RepoOperationState.none;

  @override
  Future<List<GitRef>> refs(String repoPath) async => const [];
}

class _FakeController extends GitController {
  _FakeController({required super.gitService, this.tab});

  final RepoTabState? tab;

  @override
  RepoTabState? get activeTab => tab;
}

ToolbarActions _noopActions({
  VoidCallback? onStageAll,
  VoidCallback? onUnstageAll,
}) => ToolbarActions(
  onOpenRepository: () {},
  onClone: () {},
  onFetch: () {},
  onPull: () {},
  onPush: () {},
  onCommit: () {},
  onStageAll: onStageAll ?? () {},
  onUnstageAll: onUnstageAll ?? () {},
  onDiscard: () {},
  onBranch: () {},
  onMerge: () {},
  onRebase: () {},
  onStash: () {},
  onGraph: () {},
);

void main() {
  testWidgets(
    'active column header uses w700 without accent color',
    (tester) async {
      final service = _FakeGitService();
      final controller = GitController(gitService: service);
      addTearDown(controller.dispose);

      final tab = RepoTabState(
        repoRoot: '/tmp/fake_repo',
        sortColumn: FileSortColumn.status,
        files: const [
          GitFileStatus(
            path: 'a.dart',
            indexStatus: 'M',
            worktreeStatus: '.',
          ),
        ],
      );

      final theme = AppTheme.dark(accent: AppAccent.gitGreen);
      await tester.pumpWidget(
        MaterialApp(
          theme: theme,
          home: Scaffold(
            body: SizedBox(
              width: 900,
              height: 400,
              child: FileStatusTable(controller: controller, tab: tab),
            ),
          ),
        ),
      );

      final stText = tester.widget<Text>(find.text('St'));
      expect(stText.style?.fontWeight, FontWeight.w700);
      expect(stText.style?.color, isNull);

      final nameText = tester.widget<Text>(find.text('Name'));
      expect(nameText.style?.fontWeight, FontWeight.w600);
      expect(nameText.style?.color, isNull);

      final sortIcon = tester.widget<Icon>(find.byIcon(Icons.arrow_drop_up));
      expect(sortIcon.color, isNull);
    },
  );

  testWidgets(
    'Commit column renders short hash + subject and sorts by date',
    (tester) async {
      final runner = _FakeGitRunner((args) async {
        return const CommandResult(
          exitCode: 0,
          stdout:
              '\x1eaaaaaaa1111111\x1fAlice\x1f2026-01-05T10:00:00Z\x1fNewer change\x1f\nnewer.dart\x00'
              '\x1ebbbbbbb2222222\x1fBob\x1f2026-01-01T10:00:00Z\x1fOlder change\x1f\nolder.dart\x00',
          stderr: '',
          duration: Duration.zero,
          commandLine: 'git log',
        );
      });
      final service = _FakeGitService(runner: runner);
      final controller = GitController(gitService: service);
      addTearDown(controller.dispose);

      final tab = RepoTabState(
        repoRoot: '/tmp/fake_repo',
        branchStatus: const GitBranchStatus(head: 'main', oid: 'head123'),
        files: const [
          GitFileStatus(
            path: 'older.dart',
            indexStatus: '.',
            worktreeStatus: 'M',
          ),
          GitFileStatus(
            path: 'newer.dart',
            indexStatus: '.',
            worktreeStatus: 'M',
          ),
          GitFileStatus(
            path: 'untracked.dart',
            isUntracked: true,
          ),
        ],
      );

      final theme = AppTheme.dark(accent: AppAccent.gitGreen);
      await tester.pumpWidget(
        MaterialApp(
          theme: theme,
          home: Scaffold(
            body: SizedBox(
              width: 1100,
              height: 400,
              child: FileStatusTable(controller: controller, tab: tab),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Commit column renders 7-char hash and subject.
      expect(find.text('aaaaaaa'), findsOneWidget);
      expect(find.text('Newer change'), findsOneWidget);
      expect(find.text('bbbbbbb'), findsOneWidget);
      expect(find.text('Older change'), findsOneWidget);

      // Tap Commit header -> ascending (oldest first).
      await tester.tap(find.text('Commit'));
      await tester.pumpAndSettle();
      expect(tab.sortColumn, FileSortColumn.commit);
      expect(tab.sortAscending, isTrue);

      final olderY = tester.getTopLeft(find.text('older.dart')).dy;
      final newerY = tester.getTopLeft(find.text('newer.dart')).dy;
      expect(olderY, lessThan(newerY));

      // Tap Commit header again -> descending (newest first).
      await tester.tap(find.text('Commit'));
      await tester.pumpAndSettle();
      expect(tab.sortAscending, isFalse);

      final olderYDesc = tester.getTopLeft(find.text('older.dart')).dy;
      final newerYDesc = tester.getTopLeft(find.text('newer.dart')).dy;
      expect(newerYDesc, lessThan(olderYDesc));
    },
  );

  testWidgets(
    'Toolbar Graph button highlights when showLogView is true',
    (tester) async {
      final service = _FakeGitService();
      final tab = RepoTabState(
        repoRoot: '/tmp/fake_repo',
        showLogView: true,
      );
      final controller = _FakeController(gitService: service, tab: tab);
      addTearDown(controller.dispose);

      final theme = AppTheme.dark(accent: AppAccent.gitGreen);
      await tester.pumpWidget(
        MaterialApp(
          theme: theme,
          home: Scaffold(
            body: TopToolbar(
              controller: controller,
              actions: _noopActions(),
            ),
          ),
        ),
      );

      final graphText = tester.widget<Text>(find.text('Graph'));
      expect(graphText.style?.color, theme.colorScheme.primary);
      expect(graphText.style?.fontWeight, FontWeight.w600);
    },
  );

  test('allChangesStaged needs changes, all of them fully staged', () {
    bool staged(List<GitFileStatus> files) =>
        RepoTabState(repoRoot: '/tmp/fake_repo', files: files).allChangesStaged;
    const done = GitFileStatus(path: 'a', indexStatus: 'M');
    const clean = GitFileStatus(path: 'clean');

    expect(staged(const []), isFalse);
    expect(staged(const [clean]), isFalse);
    expect(staged(const [done]), isTrue);
    expect(
      staged(const [done, clean, GitFileStatus(path: 'i', isIgnored: true)]),
      isTrue,
    );
    for (final open in const [
      GitFileStatus(path: 'b', worktreeStatus: 'M'),
      GitFileStatus(path: 'b', indexStatus: 'M', worktreeStatus: 'M'),
      GitFileStatus(path: 'b', isUntracked: true),
      GitFileStatus(
        path: 'b',
        indexStatus: 'U',
        worktreeStatus: 'U',
        isConflicted: true,
      ),
    ]) {
      expect(staged([done, open]), isFalse, reason: open.xyBadge);
    }
  });

  for (final compact in [false, true]) {
    testWidgets(
      'Stage All becomes Unstage All once everything is staged '
      '(${compact ? 'menu bar' : 'own row'})',
      (tester) async {
        tester.view.physicalSize = const Size(1600, 600);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final tab = RepoTabState(repoRoot: '/tmp/fake_repo');
        final controller = _FakeController(
          gitService: _FakeGitService(),
          tab: tab,
        );
        addTearDown(controller.dispose);
        final calls = <String>[];
        final actions = _noopActions(
          onStageAll: () => calls.add('stage'),
          onUnstageAll: () => calls.add('unstage'),
        );

        Future<void> show(List<GitFileStatus> files) async {
          tab.files = files;
          await tester.pumpWidget(
            MaterialApp(
              theme: AppTheme.dark(accent: AppAccent.gitGreen),
              home: Scaffold(
                body: SizedBox(
                  height: 52,
                  // A new key rebuilds the toolbar for the new files.
                  key: UniqueKey(),
                  child: compact
                      ? MenuBarToolbarStrip(
                          controller: controller,
                          actions: actions,
                        )
                      : TopToolbar(controller: controller, actions: actions),
                ),
              ),
            ),
          );
        }

        final stage = find.byIcon(Icons.add_box_outlined);
        final unstage = find.byIcon(Icons.indeterminate_check_box_outlined);

        await show(const [
          GitFileStatus(path: 'a', indexStatus: 'M'),
          GitFileStatus(path: 'b', worktreeStatus: 'M'),
        ]);
        expect(unstage, findsNothing);
        await tester.tap(stage);
        expect(calls, ['stage']);

        await show(const [
          GitFileStatus(path: 'a', indexStatus: 'M'),
          GitFileStatus(path: 'b', indexStatus: 'M'),
        ]);
        expect(stage, findsNothing);
        if (!compact) expect(find.text('Unstage All'), findsOneWidget);
        await tester.tap(unstage);
        expect(calls, ['stage', 'unstage']);
      },
    );
  }

  test('The Discard tooltip names the selected files, up to ten', () {
    final tab = RepoTabState(repoRoot: '/tmp/fake_repo');
    final controller = _FakeController(
      gitService: _FakeGitService(),
      tab: tab,
    );
    addTearDown(controller.dispose);
    String tooltip() =>
        describeToolbarItem(ToolbarItem.discard, controller, _noopActions()).$1;

    expect(tooltip(), 'Discard selected file changes');
    tab.selectedPaths.addAll(['lib/ui/a.dart', 'b.txt']);
    expect(tooltip(), 'Discard selected file changes:\na.dart\nb.txt');
    tab.selectedPaths.addAll([for (var i = 1; i <= 10; i++) 'src/$i.c']);
    expect(tooltip(), endsWith('\n8.c\n… and 2 more'));
  });
}
