import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:smart_git_client/models/git_models.dart';
import 'package:smart_git_client/services/git_parsers.dart';
import 'package:smart_git_client/services/git_runner.dart';
import 'package:smart_git_client/services/git_service.dart';
import 'package:smart_git_client/state/git_controller.dart';
import 'package:smart_git_client/ui/widgets/directory_tree_pane.dart';
import 'package:smart_git_client/ui/widgets/refs_sidebar_pane.dart';
import 'package:smart_vcs_kit/smart_vcs_kit.dart';

/// Answers the commands that list stashes, worktrees and submodules.
class _FakeGitRunner extends GitRunner {
  /// The pushes, pulls and fetches that were run.
  final List<String> transfers = [];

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
    if (const {'push', 'pull', 'fetch'}.contains(args.first)) {
      transfers.add(args.where((a) => !a.startsWith('-')).join(' '));
    }
    return _answer(args);
  }

  CommandResult _answer(List<String> args) => CommandResult(
    commandLine: args.join(' '),
    exitCode: 0,
    stdout: switch (args.first) {
      'stash' =>
        'stash@{0}\x1f1234567890\x1f\x1fOn main: half done\x1e',
      'worktree' =>
        'worktree /tmp/wt\x00HEAD 9999999888\x00'
            'branch refs/heads/side\x00locked\x00\x00',
      'submodule' => '-fedcba9876 libs/x\n',
      _ => '',
    },
    stderr: '',
    duration: Duration.zero,
  );
}

class _FakeGitService extends GitService {
  _FakeGitService() : super(runner: _FakeGitRunner());

  final List<String> staged = [];
  final List<String> discarded = [];
  final List<String> deleted = [];

  @override
  Future<void> stage(String repoPath, List<String> paths) async =>
      staged.addAll(paths);

  @override
  Future<void> discard(
    String repoPath,
    List<String> paths, {
    List<String> untrackedPaths = const [],
  }) async {
    discarded.addAll(paths);
    deleted.addAll(untrackedPaths);
  }

  @override
  Future<String> gitDir(String repoPath) async => '$repoPath/.git';

  @override
  Future<(GitBranchStatus, List<GitFileStatus>)> status(
    String repoPath, {
    String untrackedFiles = 'all',
    bool showIgnored = false,
    bool ignoreSubmodules = false,
  }) async => (const GitBranchStatus(head: 'main'), _files);

  @override
  Future<RepoOperationState> operationState(String repoPath) async =>
      RepoOperationState.none;

  @override
  Future<List<GitRef>> refs(String repoPath) async => const [];

  @override
  Future<List<GitRemote>> remotes(String repoPath) async => const [
    GitRemote(name: 'origin', fetchUrl: 'https://x.test/a.git'),
    GitRemote(name: 'team/a', fetchUrl: 'https://x.test/b.git'),
  ];
}

const _files = [
  GitFileStatus(path: 'src/core/a.txt', worktreeStatus: 'M'),
  GitFileStatus(path: 'src/new.txt', isUntracked: true),
  GitFileStatus(path: 'src/both.txt', isConflicted: true, indexStatus: 'U'),
  GitFileStatus(path: 'src2/other.txt', worktreeStatus: 'M'),
];

Future<void> _pump(WidgetTester tester, Widget pane) async {
  tester.view.physicalSize = const Size(900, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.dark(accent: AppAccent.gitGreen),
      home: ContextMenuHost(
        child: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(width: 300, child: pane),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

/// Right-clicks [on] and returns the labels of the menu that opens.
Future<List<String>> _menu(WidgetTester tester, Finder on) async {
  await tester.tap(on, buttons: kSecondaryButton);
  await tester.pumpAndSettle();
  return [
    for (final item in tester.widgetList<ContextMenuItem>(
      find.byType(ContextMenuItem),
    ))
      item.label,
  ];
}

Future<void> _choose(WidgetTester tester, String label) async {
  await tester.tap(find.text(label));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('Project tree menu acts on the folder and what is below it', (
    tester,
  ) async {
    final service = _FakeGitService();
    final controller = GitController(gitService: service);
    addTearDown(controller.dispose);
    final tab = RepoTabState(repoRoot: '/tmp/repo', files: _files);
    await _pump(tester, DirectoryTreePane(controller: controller, tab: tab));

    // Not the folder src2, nor the conflicted file.
    final labels = await _menu(tester, find.text('src'));
    expect(labels, [
      'Stage Folder (2)',
      'Discard Folder Changes (2)…',
      'Show Folder Diff (1)',
      'Ignore Folder src/ (.gitignore)',
      'Expand All',
      'Collapse All',
      'Reveal Folder in File Manager',
      'Copy Folder Path',
    ]);
    await _choose(tester, 'Stage Folder (2)');
    expect(service.staged, ['src/core/a.txt', 'src/new.txt']);

    await _menu(tester, find.text('src'));
    await _choose(tester, 'Discard Folder Changes (2)…');
    expect(
      find.textContaining('1 untracked file will be deleted from disk.'),
      findsOneWidget,
    );
    expect(service.discarded, isEmpty);
    await _choose(tester, 'Discard');
    expect(service.discarded, ['src/core/a.txt']);
    expect(service.deleted, ['src/new.txt']);

    // Opening and closing everything keeps the repository itself open.
    expect(find.text('core'), findsNothing);
    await _menu(tester, find.text('repo'));
    await _choose(tester, 'Expand All');
    expect(find.text('core'), findsOneWidget);
    await _menu(tester, find.text('repo'));
    await _choose(tester, 'Collapse All');
    expect(find.text('core'), findsNothing);
    expect(find.text('src'), findsOneWidget);
  });

  testWidgets('Refs: headers and remotes have menus, every row a tooltip', (
    tester,
  ) async {
    final controller = GitController(gitService: _FakeGitService());
    addTearDown(controller.dispose);
    final tab = RepoTabState(repoRoot: '/tmp/repo')
      ..refs = [
        GitRef(
          fullName: 'refs/heads/main',
          shortName: 'main',
          kind: GitRefKind.localBranch,
          sha: 'abcdef1234',
          upstream: 'origin/main',
          ahead: 2,
          behind: 1,
          isHead: true,
          subject: 'Fix it',
          date: DateTime(2026, 5, 4, 3, 2),
        ),
        const GitRef(
          fullName: 'refs/heads/old',
          shortName: 'old',
          kind: GitRefKind.localBranch,
          sha: 'abcdef1234',
          upstream: 'origin/old',
          isUpstreamGone: true,
        ),
        const GitRef(
          fullName: 'refs/remotes/origin/dev',
          shortName: 'origin/dev',
          kind: GitRefKind.remoteBranch,
          sha: '7654321fff',
        ),
        const GitRef(
          fullName: 'refs/tags/v1',
          shortName: 'v1',
          kind: GitRefKind.tag,
          sha: '1111111aaa',
          peeledSha: '2222222bbb',
          subject: 'First',
        ),
      ];
    final fetched = <String?>[];
    await _pump(
      tester,
      RefsSidebarPane(
        controller: controller,
        tab: tab,
        onFetch: ({remote}) => fetched.add(remote),
      ),
    );

    for (final (text, tooltip) in const [
      (
        'main',
        'main (current branch)\n'
            'Upstream origin/main: 2 ahead, 1 behind\n'
            'abcdef1  Fix it\n'
            '2026-05-04 03:02',
      ),
      ('old', 'old\nUpstream origin/old no longer exists\nabcdef1'),
      ('origin', 'origin\nhttps://x.test/a.git'),
      ('origin/dev', 'origin/dev\n7654321'),
      ('v1', 'v1\n2222222  First'),
      ('On main: half done', 'On main: half done\nstash@{0}  1234567'),
      ('refs/heads/side', '/tmp/wt\nBranch side\n9999999\nLocked'),
      ('libs/x', 'libs/x\nfedcba9\nNot initialized'),
    ]) {
      expect(find.text(text), findsOneWidget, reason: text);
      final found = find.ancestor(
        of: find.text(text),
        matching: find.byType(Tooltip),
      );
      expect(tester.widget<Tooltip>(found).message, tooltip, reason: text);
    }

    for (final (header, labels) in const [
      ('Local Branches', ['New Branch…', 'Switch Branch…']),
      ('Remotes', ['Fetch All Remotes', 'Manage Remotes…']),
      ('Tags', ['Manage Tags…']),
      ('Stashes', ['Stash Changes…']),
      ('Worktrees', ['Manage Worktrees…']),
      (
        'Submodules',
        [
          'Submodule Init',
          'Submodule Update (Recursive)',
          'Submodule Sync',
        ],
      ),
    ]) {
      expect(await _menu(tester, find.text(header)), labels, reason: header);
    }
    await _menu(tester, find.text('Remotes'));
    await _choose(tester, 'Fetch All Remotes');
    expect(await _menu(tester, find.text('origin')), [
      'Fetch origin',
      'Copy URL',
      'Manage Remotes…',
    ]);
    await _choose(tester, 'Fetch origin');
    expect(fetched, [null, 'origin']);

    // A branch made from a ref starts there.
    expect(
      await _menu(tester, find.text('origin/dev')),
      containsAll(['Checkout', 'New branch from here…', 'Copy name']),
    );
    await _choose(tester, 'New branch from here…');
    expect(find.widgetWithText(TextField, 'origin/dev'), findsOneWidget);
  });

  testWidgets("Push and Pull use the branch's upstream", (tester) async {
    final service = _FakeGitService();
    final controller = GitController(gitService: service);
    addTearDown(controller.dispose);
    final tab = RepoTabState(repoRoot: '/tmp/repo')
      ..refs = GitParsers.parseRefs(
        'refs/heads/main\x1fa1\x1f\x1frefs/remotes/origin/main\x1f\x1f*\x1f\x1f\n'
        'refs/heads/mine\x1fa2\x1f\x1frefs/remotes/team/a/feat/x\x1f\x1f \x1f\x1f\n'
        'refs/heads/new\x1fa3\x1f\x1f\x1f\x1f \x1f\x1f\n',
      );
    final transfers = (service.runner as _FakeGitRunner).transfers;

    for (final (branch, action, command) in const [
      ('main', 'Push', 'push origin main'),
      ('main', 'Pull', 'pull origin'),
      ('mine', 'Push', 'push team/a mine'),
      ('mine', 'Pull', 'fetch team/a feat/x:mine'),
      ('new', 'Push', 'push origin new'),
    ]) {
      // Refreshing afterwards empties the list, as the fake has no refs.
      final refs = tab.refs;
      await _pump(tester, RefsSidebarPane(controller: controller, tab: tab));
      await _menu(tester, find.text(branch));
      await _choose(tester, action);
      expect(transfers, [command], reason: '$action $branch');
      expect(tab.lastError, isNull);
      transfers.clear();
      tab.refs = refs;
      await tester.pumpWidget(const SizedBox());
    }
  });
}
