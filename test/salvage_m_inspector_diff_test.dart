import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:smart_git_client/models/git_models.dart';
import 'package:smart_git_client/services/git_runner.dart';
import 'package:smart_git_client/services/git_service.dart';
import 'package:smart_git_client/state/git_controller.dart';
import 'package:smart_git_client/ui/widgets/diff_tab_view.dart';
import 'package:smart_git_client/ui/widgets/inspector_pane.dart';
import 'package:smart_vcs_kit/smart_vcs_kit.dart';

class _TwoHunkGitRunner extends GitRunner {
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
    if (args.contains('diff')) {
      return CommandResult(
        commandLine: args.join(' '),
        exitCode: 0,
        stdout: '''diff --git a/a.txt b/a.txt
index 1111111..2222222 100644
--- a/a.txt
+++ b/a.txt
@@ -1,2 +1,2 @@
-old1
+new1
 line2
@@ -10,2 +10,2 @@
-old2
+new2
 line11
''',
        stderr: '',
        duration: Duration.zero,
      );
    }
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
  testWidgets(
    'InspectorPane Unstaged diff uses SvnDiffViewer with view mode toggle and Stage hunk per hunk',
    (tester) async {
      final controller = GitController(
        gitService: GitService(runner: _TwoHunkGitRunner()),
      );
      addTearDown(controller.dispose);

      final tab = RepoTabState(repoRoot: '/tmp/fake_repo');
      tab.files = const [
        GitFileStatus(
          path: 'a.txt',
          indexStatus: ' ',
          worktreeStatus: 'M',
        ),
      ];
      tab.selectedPaths.add('a.txt');
      tab.focusedPath = 'a.txt';

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 900,
              height: 600,
              child: InspectorPane(controller: controller, tab: tab),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(SvnDiffViewer), findsOneWidget);
      expect(find.text('Unified'), findsOneWidget);
      expect(find.text('Side by Side'), findsOneWidget);
      expect(find.text('Stage hunk'), findsNWidgets(2));
      expect(find.text('Discard'), findsNWidgets(2));
    },
  );

  group('Edit button', () {
    const editButton = Key('diff_edit_button');

    GitController newController() {
      final c = GitController(
        gitService: GitService(runner: _TwoHunkGitRunner()),
      );
      addTearDown(c.dispose);
      return c;
    }

    RepoTabState repoWith(String worktreeStatus) =>
        RepoTabState(repoRoot: '/tmp/fake_repo')
          ..files = [
            GitFileStatus(
              path: 'a.txt',
              indexStatus: ' ',
              worktreeStatus: worktreeStatus,
            ),
          ]
          ..focusedPath = 'a.txt';

    Future<void> pump(WidgetTester tester, Widget child) async {
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: child)));
      await tester.pumpAndSettle();
    }

    testWidgets('opens the diffed file in an editor tab', (tester) async {
      final c = newController();
      await pump(tester, InspectorPane(controller: c, tab: repoWith('M')));
      await tester.runAsync(() async {
        await tester.tap(find.byKey(editButton));
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
      expect(c.activeEditor?.relPath, 'a.txt');
    });

    testWidgets('is hidden for a deleted file', (tester) async {
      final c = newController();
      await pump(tester, InspectorPane(controller: c, tab: repoWith('D')));
      expect(find.byType(SvnDiffViewer), findsOneWidget);
      expect(find.byKey(editButton), findsNothing);
    });

    for (final (status, shown) in [('M', true), ('D', false)]) {
      testWidgets('in a working tree diff tab, status $status', (tester) async {
        final c = newController();
        await tester.runAsync(
          () => c.openWorkingCopyDiffTab(repoWith(status), 'a.txt'),
        );
        await pump(tester, DiffTabView(controller: c, diff: c.activeDiffTab!));
        expect(find.byKey(editButton), shown ? findsOneWidget : findsNothing);
        if (!shown) return;
        await tester.runAsync(() async {
          await tester.tap(find.byKey(editButton));
          await Future<void>.delayed(const Duration(milliseconds: 50));
        });
        expect(c.activeEditor?.relPath, 'a.txt');
      });
    }
  });
}
