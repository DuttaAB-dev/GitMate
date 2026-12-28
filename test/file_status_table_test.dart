import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:smart_git_client/models/git_models.dart';
import 'package:smart_git_client/services/git_service.dart';
import 'package:smart_git_client/state/git_controller.dart';
import 'package:smart_git_client/ui/widgets/file_status_table.dart';
import 'package:smart_git_client/ui/widgets/table_parts.dart';
import 'package:smart_vcs_kit/smart_vcs_kit.dart';

class _FakeGitService extends GitService {
  final List<String> stagedCalls = [];
  final List<String> unstagedCalls = [];

  @override
  Future<void> stage(String repoPath, List<String> paths) async {
    stagedCalls.addAll(paths);
  }

  @override
  Future<void> unstage(
    String repoPath,
    List<String> paths, {
    bool isUnborn = false,
  }) async {
    unstagedCalls.addAll(paths);
  }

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

void main() {
  testWidgets(
    'shows green plus for staged, minus for partial, header stages all',
    (tester) async {
      final service = _FakeGitService();
      final controller = GitController(gitService: service);
      addTearDown(controller.dispose);

      final tab = RepoTabState(
        repoRoot: '/tmp/fake_repo',
        files: const [
          GitFileStatus(
            path: 'staged.dart',
            indexStatus: 'M',
            worktreeStatus: '.',
          ),
          GitFileStatus(
            path: 'partial.dart',
            indexStatus: 'M',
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
            body: FileStatusTable(controller: controller, tab: tab),
          ),
        ),
      );

      // Checked row shows green plus icon.
      final plusIcon = tester.widget<Icon>(find.byIcon(Icons.add_rounded));
      expect(plusIcon.color, theme.colorScheme.primary);

      // Partially staged row + header (mixed) show minus icon.
      expect(find.byIcon(Icons.remove_rounded), findsNWidgets(2));

      // Each row's tooltip says what a click does: a partial one stages.
      String? rowTooltip(String file) => tester
          .widget<StageCheckbox>(
            find.descendant(
              of: find.ancestor(
                of: find.text(file),
                matching: find.byType(TableRowSurface),
              ),
              matching: find.byType(StageCheckbox),
            ),
          )
          .tooltip;
      expect(rowTooltip('staged.dart'), 'Unstage');
      expect(rowTooltip('partial.dart'), 'Stage');
      expect(rowTooltip('untracked.dart'), 'Stage');

      // Clicking the header checkbox (currently partial/null) stages all visible files.
      final headerCheckbox = find.byType(StageCheckbox).first;
      await tester.tap(headerCheckbox);
      await tester.pump();
      expect(
        service.stagedCalls,
        containsAll(['staged.dart', 'partial.dart', 'untracked.dart']),
      );
    },
  );

  testWidgets('sorting from Search Actions ends the author sort', (
    tester,
  ) async {
    final controller = GitController(gitService: _FakeGitService());
    addTearDown(controller.dispose);
    final tab = RepoTabState(
      repoRoot: '/tmp/fake_repo',
      files: const [
        GitFileStatus(path: 'a.dart', worktreeStatus: 'M'),
        GitFileStatus(path: 'b.dart', worktreeStatus: 'M'),
      ],
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark(accent: AppAccent.gitGreen),
        home: Scaffold(
          body: ListenableBuilder(
            listenable: controller,
            // Not const, so the table rebuilds with the controller.
            builder: (_, _) => FileStatusTable(
              controller: controller,
              tab: tab,
            ),
          ),
        ),
      ),
    );
    double y(String name) => tester.getTopLeft(find.text(name).first).dy;

    await tester.tap(find.byKey(const Key('col_header_author')));
    await tester.pump();
    expect(y('a.dart'), lessThan(y('b.dart')));

    // What "Sort by Name" does, chosen twice: descending.
    controller.toggleSort(tab, FileSortColumn.name);
    controller.toggleSort(tab, FileSortColumn.name);
    await tester.pump();
    expect(y('a.dart'), greaterThan(y('b.dart')));
  });
}
