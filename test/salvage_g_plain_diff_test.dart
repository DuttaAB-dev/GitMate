import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:smart_git_client/models/git_models.dart';
import 'package:smart_git_client/services/git_runner.dart';
import 'package:smart_git_client/services/git_service.dart';
import 'package:smart_git_client/services/patch_builder.dart';
import 'package:smart_git_client/state/git_controller.dart';
import 'package:smart_git_client/ui/widgets/inspector_pane.dart';
import 'package:smart_vcs_kit/smart_vcs_kit.dart';

class _IsolatedGitRunner extends GitRunner {
  _IsolatedGitRunner(CommandRunner runner) : super(runner: runner);

  @override
  Map<String, String> buildEnvironment({
    bool readOnly = false,
    String? editor,
    Map<String, String>? extra,
  }) {
    return {
      ...super.buildEnvironment(readOnly: readOnly, editor: editor, extra: extra),
      'GIT_CONFIG_GLOBAL': '/dev/null',
      'GIT_CONFIG_NOSYSTEM': '1',
    };
  }
}

class _RecordingGitRunner extends GitRunner {
  final List<List<String>> calls = [];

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
    calls.add(List<String>.from(args));
    if (args.contains('diff')) {
      return CommandResult(
        commandLine: args.join(' '),
        exitCode: 0,
        stdout: '''diff --git a/a.txt b/a.txt
index 1111111..2222222 100644
--- a/a.txt
+++ b/a.txt
@@ -1,2 +1,2 @@
-old
+new
 line2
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
  test(
    'real git: hunk patch from plain diff applies with --cached when file has whitespace + real change',
    () async {
      final tempRoot = await Directory.systemTemp.createTemp('smart_git_g_');
      addTearDown(() => tempRoot.delete(recursive: true));

      final git = GitService(
        runner: _IsolatedGitRunner(SystemCommandRunner(executableName: 'git')),
      );
      final repo = p.join(tempRoot.path, 'repo');
      await git.init(repo, initialBranch: 'main');
      await git.setConfig(repo, 'user.name', 'Test', scope: 'local');
      await git.setConfig(repo, 'user.email', 't@e.st', scope: 'local');

      final file = File(p.join(repo, 'a.txt'));
      await file.writeAsString(
        'line1\n'
        'line2\n'
        'line3\n'
        'line4\n'
        'line5\n'
        'line6\n'
        'line7\n'
        'line8\n'
        'line9\n'
        'line10\n',
      );
      await git.stage(repo, ['a.txt']);
      await git.commit(repo, message: 'Initial');

      // Make a whitespace-only change on line 1 and a real change on line 10.
      await file.writeAsString(
        'line1   \n'
        'line2\n'
        'line3\n'
        'line4\n'
        'line5\n'
        'line6\n'
        'line7\n'
        'line8\n'
        'line9\n'
        'line10_changed\n',
      );

      final plainDiff = await git.diffWorktree(
        repo,
        path: 'a.txt',
        ignoreWhitespace: false,
        wordDiff: false,
      );
      expect(plainDiff.files, hasLength(1));
      final diffFile = plainDiff.files.single;
      expect(diffFile.hunks.length, greaterThanOrEqualTo(2));

      final realHunk = diffFile.hunks.last;
      final patch = PatchBuilder.buildHunkPatch(diffFile, realHunk);
      expect(patch, isNotNull);

      await git.applyPatch(repo, patch!, cached: true);

      final (_, files) = await git.status(repo);
      expect(files, hasLength(1));
      expect(files.single.indexStatus, 'M');
      expect(files.single.worktreeStatus, 'M');
    },
  );

  testWidgets(
    'InspectorPane omits -w and --word-diff for unstaged/staged diffs and shows inline note',
    (tester) async {
      final runner = _RecordingGitRunner();
      final git = GitService(runner: runner);
      final controller = GitController(gitService: git);
      addTearDown(controller.dispose);
      await controller.setDiffIgnoreWhitespace(true);
      await controller.setDiffWordDiff(true);
      await controller.setDiffContextLines(0);

      final tab = RepoTabState(repoRoot: '/tmp/fake_repo');
      tab.files = const [
        GitFileStatus(
          path: 'a.txt',
          indexStatus: 'M',
          worktreeStatus: 'M',
        ),
      ];
      tab.selectedPaths.add('a.txt');
      tab.focusedPath = 'a.txt';

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 700,
              height: 600,
              child: InspectorPane(controller: controller, tab: tab),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Unstaged diff call must NOT contain -w or --word-diff, and context >= 1 (-U3).
      final unstagedCalls = runner.calls.where((c) => c.contains('diff'));
      expect(unstagedCalls, isNotEmpty);
      for (final args in unstagedCalls) {
        expect(args, isNot(contains('-w')));
        expect(args.any((a) => a.startsWith('--word-diff')), isFalse);
        expect(args, isNot(contains('-U0')));
      }
      expect(
        find.text(
          'Whitespace / word-diff display options are not applied here so hunks can be staged.',
        ),
        findsOneWidget,
      );

      // Switch to Staged via the inline summary-row dropdown.
      runner.calls.clear();
      await tester.tap(find.byKey(const Key('diff_source_dropdown')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Staged').last);
      await tester.pumpAndSettle();
      final stagedCalls = runner.calls.where((c) => c.contains('diff'));
      expect(stagedCalls, isNotEmpty);
      for (final args in stagedCalls) {
        expect(args, contains('--cached'));
        expect(args, isNot(contains('-w')));
        expect(args.any((a) => a.startsWith('--word-diff')), isFalse);
        expect(args, isNot(contains('-U0')));
      }

      // Switch to vs HEAD — keeps displayDiffOptions and hides the staging note.
      runner.calls.clear();
      await tester.tap(find.byKey(const Key('diff_source_dropdown')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('vs HEAD').last);
      await tester.pumpAndSettle();
      final headCalls = runner.calls.where((c) => c.contains('diff'));
      expect(headCalls, isNotEmpty);
      expect(headCalls.last, contains('-w'));
      expect(headCalls.last.any((a) => a.startsWith('--word-diff')), isTrue);
      expect(
        find.text(
          'Whitespace / word-diff display options are not applied here so hunks can be staged.',
        ),
        findsNothing,
      );
    },
  );
}
