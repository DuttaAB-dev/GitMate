import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smart_git_client/models/git_models.dart';
import 'package:smart_git_client/services/preferences_service.dart';
import 'package:smart_git_client/state/git_controller.dart';
import 'package:smart_git_client/ui/dialogs/conflict_resolver_dialog.dart';
import 'package:smart_git_client/ui/dialogs/merge_dialog.dart';
import 'package:smart_git_client/ui/dialogs/merge_tool_dialog.dart';
import 'package:smart_git_client/ui/dialogs/resolve_conflict_dialog.dart';
import 'package:smart_git_client/ui/widgets/file_editor_view.dart';
import 'package:smart_git_client/ui/widgets/inspector_pane.dart';
import 'package:smart_git_client/ui/widgets/operation_banner.dart';
import 'package:smart_vcs_kit/smart_vcs_kit.dart';

/// Unchanged lines between the two conflicting blocks.
final _middle = [for (var i = 0; i < 12; i++) 'same $i'].join('\n');

/// Renders the conflict UI on real Git merge conflicts (text with two blocks,
/// binary, modify/delete structural conflict) and resolves them through it.
void main() {
  late Directory root;
  late String repo;
  late GitController controller;

  Future<void> git(List<String> args, String cwd) async {
    final env = {
      'GIT_CONFIG_GLOBAL': Platform.isWindows ? 'NUL' : '/dev/null',
      'GIT_CONFIG_NOSYSTEM': '1',
      'GIT_AUTHOR_NAME': 'Test',
      'GIT_AUTHOR_EMAIL': 't@e.st',
      'GIT_COMMITTER_NAME': 'Test',
      'GIT_COMMITTER_EMAIL': 't@e.st',
    };
    final r = await Process.run(
      'git',
      ['-c', 'user.name=Test', '-c', 'user.email=t@e.st', ...args],
      workingDirectory: cwd,
      environment: env,
    );
    if (r.exitCode != 0 && args.first != 'merge') {
      fail('git ${args.join(' ')}: ${r.stderr}\n${r.stdout}');
    }
  }

  Future<void> setUpConflicts() async {
    root = await Directory.systemTemp.createTemp('smart_git_resolver_ui_');
    repo = p.join(root.path, 'repo');
    await Directory(repo).create();
    await git(['init', '-b', 'main'], repo);
    await git(['config', 'merge.conflictstyle', 'diff3'], repo);

    File(p.join(repo, 't.txt')).writeAsStringSync('a\nb\n$_middle\nj\nk\n');
    File(p.join(repo, 'gone.txt')).writeAsStringSync('x\n');
    File(p.join(repo, 'bin.dat')).writeAsBytesSync([0, 1, 2, 3]);
    await git(['add', '.'], repo);
    await git(['commit', '-m', 'base'], repo);

    await git(['checkout', '-b', 'feature'], repo);
    File(p.join(repo, 't.txt'))
        .writeAsStringSync('a\nB-THEIRS\n$_middle\nJ-THEIRS\nk\n');
    await git(['rm', 'gone.txt'], repo);
    File(p.join(repo, 'bin.dat')).writeAsBytesSync([0, 9, 9, 3]);
    await git(['add', '-A'], repo);
    await git(['commit', '-m', 'theirs'], repo);

    await git(['checkout', 'main'], repo);
    File(p.join(repo, 't.txt'))
        .writeAsStringSync('a\nB-OURS\n$_middle\nJ-OURS\nk\n');
    File(p.join(repo, 'gone.txt')).writeAsStringSync('x\nedit\n');
    File(p.join(repo, 'bin.dat')).writeAsBytesSync([0, 7, 7, 3]);
    await git(['add', '-A'], repo);
    await git(['commit', '-m', 'ours'], repo);

    // Produce real merge conflicts.
    await git(['merge', 'feature'], repo);

    SharedPreferences.setMockInitialValues({});
    controller = GitController(prefs: await PreferencesService.create());
    await controller.openRepository(repo);
  }

  Future<void> settle(WidgetTester tester, [bool Function()? done]) async {
    for (var i = 0; i < 80; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 40)),
      );
      await tester.pump(const Duration(milliseconds: 20));
      if (done != null && i > 2 && done()) break;
    }
    await tester.pump(const Duration(milliseconds: 250));
  }

  Future<void> pumpHost(WidgetTester tester, Widget Function() child) async {
    tester.view.physicalSize = const Size(1500, 1000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark(accent: AppAccent.gitGreen),
        home: Scaffold(body: Builder(builder: (_) => child())),
      ),
    );
  }

  tearDown(() async {
    controller.dispose();
    if (root.existsSync()) await root.delete(recursive: true);
  });

  testWidgets('banner and resolver resolve text, binary and structural conflicts', (
    tester,
  ) async {
    await tester.runAsync(setUpConflicts);
    final tab = controller.activeTab!;
    final conflicted = tab.files
        .where((f) => f.isConflicted)
        .map((f) => f.path)
        .toSet();
    expect(conflicted, {'t.txt', 'bin.dat', 'gone.txt'});
    expect(tab.operationState.kind, RepoOperationKind.merging);

    late BuildContext hostContext;
    await pumpHost(tester, () {
      return Builder(
        builder: (context) {
          hostContext = context;
          return ListenableBuilder(
            listenable: controller,
            builder: (_, _) => OperationBanner(
              controller: controller,
              tab: tab,
              onResolveAll: () {},
              onContinue: () {},
              onSkip: () {},
              onAbort: () {},
            ),
          );
        },
      );
    });
    expect(find.textContaining('Merging'), findsOneWidget);
    expect(find.textContaining('3 conflicts'), findsOneWidget);

    showConflictResolver(
      hostContext,
      controller: controller,
      tab: tab,
      focusPath: 't.txt',
    );
    await settle(tester, () => find.text('Conflict 1').evaluate().isNotEmpty);
    expect(tester.takeException(), isNull);

    expect(find.text('Conflict 1'), findsOneWidget);
    expect(find.text('Conflict 2'), findsOneWidget);
    expect(find.textContaining('unchanged line'), findsOneWidget);
    expect(find.text('Use Ours'), findsNWidgets(2));
    expect(find.textContaining('2 unresolved'), findsOneWidget);

    final save = find.byKey(const Key('conflict_save_resolve'));
    expect(tester.widget<ButtonStyleButton>(save).onPressed, isNull);

    await tester.tap(find.text('Use Theirs').first);
    await tester.pump();
    await tester.tap(find.text('Ours, then theirs').first);
    await tester.pump();
    expect(find.textContaining('All blocks decided'), findsOneWidget);

    await tester.tap(save);
    await settle(
      tester,
      () => !tab.files.any((f) => f.path == 't.txt' && f.isConflicted),
    );
    expect(tester.takeException(), isNull);
    expect(
      File(p.join(repo, 't.txt')).readAsStringSync(),
      'a\nB-THEIRS\n$_middle\nJ-OURS\nJ-THEIRS\nk\n',
    );

    // Moved on to binary conflict (bin.dat)
    await settle(tester, () => find.text('Use Theirs').evaluate().isNotEmpty);
    await tester.tap(find.text('Use Theirs'));
    await tester.pumpAndSettle();
    expect(find.text('Use Theirs (Whole File)'), findsOneWidget);
    await tester.tap(find.text('Resolve').last);
    await settle(
      tester,
      () => !tab.files.any((f) => f.path == 'bin.dat' && f.isConflicted),
    );
    expect(File(p.join(repo, 'bin.dat')).readAsBytesSync(), [0, 9, 9, 3]);

    // Structural conflict (gone.txt: modified by us, deleted by them)
    await settle(
      tester,
      () => find.byKey(const Key('conflict_keep_ours')).evaluate().isNotEmpty,
    );
    expect(find.byKey(const Key('conflict_keep_ours')), findsOneWidget);
    await tester.tap(find.byKey(const Key('conflict_keep_ours')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Resolve').last);
    await settle(
      tester,
      () => tab.files.every((f) => !f.isConflicted) && !tab.isRefreshing,
    );
    expect(tester.takeException(), isNull);
    expect(find.text('All conflicts resolved'), findsOneWidget);
    expect(File(p.join(repo, 'gone.txt')).existsSync(), isTrue);

    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(find.byType(ConflictResolverDialog), findsNothing);
  });

  testWidgets('quick resolve warns when markers remain', (tester) async {
    await tester.runAsync(setUpConflicts);
    final tab = controller.activeTab!;
    final entries = tab.files.where((f) => f.isConflicted).toList();
    await pumpHost(
      tester,
      () => ResolveConflictDialog(repoRoot: repo, entries: entries),
    );
    await tester.pump();
    expect(find.textContaining('still contains'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('merge and merge-tool dialogs lay out cleanly', (tester) async {
    await tester.runAsync(setUpConflicts);
    final tab = controller.activeTab!;
    late BuildContext ctx;
    await pumpHost(tester, () {
      return Builder(
        builder: (context) {
          ctx = context;
          return const SizedBox.shrink();
        },
      );
    });

    showDialog<void>(
      context: ctx,
      builder: (_) => MergeDialog(controller: controller, tab: tab),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('Unresolved conflicts already exist'), findsOne);
    expect(
      tester
          .widget<ButtonStyleButton>(find.widgetWithText(FilledButton, 'Merge'))
          .onPressed,
      isNull,
    );
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();

    showMergeToolDialog(ctx, controller);
    await tester.pumpAndSettle();
    await tester.tap(find.text('KDiff3'));
    await tester.pump();
    expect(find.textContaining('kdiff3 {base}'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'meld {mine}');
    await tester.pump();
    expect(find.textContaining('must contain {merged}'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('editor and inspector offer conflict resolver', (tester) async {
    await tester.runAsync(setUpConflicts);
    final tab = controller.activeTab!;
    await tester.runAsync(() => controller.openFileEditor(tab, 't.txt'));
    final editor = controller.activeEditor!;
    await pumpHost(
      tester,
      () => FileEditorView(controller: controller, editor: editor),
    );
    await tester.pump();
    expect(find.byKey(const Key('editor_conflict_notice')), findsOneWidget);
    expect(find.text('Open Resolver'), findsOneWidget);
    await tester.tap(find.text('Mark Resolved'));
    await tester.pumpAndSettle();
    expect(find.text('Conflict Markers Remain'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();

    controller.selectFile(tab, 't.txt');
    await pumpHost(
      tester,
      () => ListenableBuilder(
        listenable: controller,
        builder: (_, _) => InspectorPane(controller: controller, tab: tab),
      ),
    );
    await settle(tester);
    expect(find.text('Resolve…'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
