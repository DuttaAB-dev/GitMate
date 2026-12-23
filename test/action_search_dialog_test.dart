import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smart_git_client/main.dart';
import 'package:smart_git_client/models/git_models.dart';
import 'package:smart_git_client/services/git_runner.dart';
import 'package:smart_git_client/services/git_service.dart';
import 'package:smart_git_client/services/preferences_service.dart';
import 'package:smart_git_client/services/window_channel.dart';
import 'package:smart_git_client/state/git_controller.dart';
import 'package:smart_git_client/ui/dialogs/action_search_dialog.dart';
import 'package:smart_git_client/ui/dialogs/search_extra_actions.dart';
import 'package:smart_git_client/ui/screens/settings_window_screen.dart';
import 'package:smart_git_client/ui/widgets/app_menu_bar.dart';
import 'package:smart_git_client/ui/widgets/hosting_settings_page.dart';
import 'package:smart_vcs_kit/smart_vcs_kit.dart';

class _FakeGitRunner extends GitRunner {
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
    commandLine: 'git ${args.join(' ')}',
    stdout: args.contains('--version') ? 'git version 2.47.0\n' : '',
    stderr: '',
    exitCode: 0,
    duration: Duration.zero,
  );
}

Future<GitController> _controller() async {
  SharedPreferences.setMockInitialValues({});
  final controller = GitController(
    gitService: GitService(runner: _FakeGitRunner()),
    prefs: await PreferencesService.create(),
  );
  addTearDown(controller.dispose);
  return controller;
}

RepoTabState _repoWithFiles() => RepoTabState(
  repoRoot: '/tmp/search_actions_repo',
  files: const [
    GitFileStatus(path: 'lib/a.dart', worktreeStatus: 'M'),
    GitFileStatus(path: 'lib/b.dart', worktreeStatus: 'M'),
    GitFileStatus(path: 'new.txt', isUntracked: true),
  ],
);

void _useWindow(WidgetTester tester, Size size) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
}

/// Builds the extra items with a context that can show dialogs.
Future<List<AppMenuSearchItem> Function()> _extras(
  WidgetTester tester,
  GitController controller, {
  ValueChanged<int>? onOpenSettingsPage,
}) async {
  late BuildContext context;
  await tester.pumpWidget(
    MaterialApp(
      home: Builder(
        builder: (c) {
          context = c;
          return const SizedBox();
        },
      ),
    ),
  );
  final windowService = WindowControlService(
    channel: gitWindowControlsChannel,
    windowTitle: gitWindowTitle,
  );
  addTearDown(windowService.dispose);
  return () => buildExtraSearchItems(
    context: context,
    controller: controller,
    windowService: windowService,
    onOpenSettingsPage: onOpenSettingsPage ?? (_) {},
    onBisectAction: (_) {},
  );
}

AppMenuCommand _find(List<AppMenuSearchItem> items, String label) =>
    items.singleWhere((i) => i.command.label == label).command;

void main() {
  group('row layout', () {
    AppMenuSearchItem item(String label, List<String> path, String? shortcut) =>
        AppMenuSearchItem(
          path: path,
          command: AppMenuCommand(
            label: label,
            shortcut: shortcut,
            onPressed: () {},
          ),
        );
    final items = [
      item('Pull', ['Repository'], 'F5'),
      item('Configure a rather long command name…', ['View', 'Appearance'],
          'Ctrl+Shift+PageDown'),
      item('Refresh', ['Branch'], null),
    ];

    Future<void> pump(WidgetTester tester, Size size) async {
      _useWindow(tester, size);
      await tester.pumpWidget(
        MaterialApp(home: ActionSearchDialog(items: items)),
      );
      await tester.pump();
    }

    testWidgets('shortcuts share the right edge, paths the left edge', (
      tester,
    ) async {
      await pump(tester, const Size(1280, 800));

      final shortcutRight = tester.getTopRight(find.text('F5')).dx;
      expect(
        tester.getTopRight(find.text('Ctrl+Shift+PageDown')).dx,
        shortcutRight,
      );
      // 4 margin + 10 padding inside the dialog's right edge.
      final dialogRight = tester
          .getTopRight(
            find
                .descendant(
                  of: find.byType(ActionSearchDialog),
                  matching: find.byType(ListView),
                )
                .first,
          )
          .dx;
      expect(shortcutRight, dialogRight - 14);

      final pathLeft = tester.getTopLeft(find.text('Repository')).dx;
      expect(tester.getTopLeft(find.text('View › Appearance')).dx, pathLeft);
      expect(tester.getTopLeft(find.text('Branch')).dx, pathLeft);
      for (final path in ['Repository', 'Branch']) {
        final align = tester.widget<Text>(find.text(path)).textAlign;
        expect(align == null || align == TextAlign.start, isTrue);
      }
    });

    testWidgets('fits a narrow window', (tester) async {
      await pump(tester, const Size(420, 500));
      expect(tester.takeException(), isNull);
    });
  });

  testWidgets('Escape closes the search while a row tooltip is open', (
    tester,
  ) async {
    late BuildContext context;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (c) {
            context = c;
            return const SizedBox.expand();
          },
        ),
      ),
    );
    var ran = false;
    showActionSearch(context, [
      AppMenuSearchItem(
        path: const ['File'],
        command: AppMenuCommand(
          label: 'New Tab',
          description: 'Open a start page.',
          onPressed: () => ran = true,
        ),
      ),
    ]);
    await tester.pumpAndSettle();

    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: Offset.zero);
    await mouse.moveTo(tester.getCenter(find.text('New Tab')));
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(find.text('Open a start page.'), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(ActionSearchDialog), findsNothing);
    expect(find.text('Open a start page.'), findsNothing);
    expect(ran, isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets('selected file actions follow the selection', (tester) async {
    final controller = await _controller();
    final tab = _repoWithFiles();
    controller.debugAddRepoTabs([tab]);
    final items = await _extras(tester, controller);

    for (final label in ['Edit in New Tab', 'Rename / Move…', 'Delete File…']) {
      expect(_find(items(), label).onPressed, isNull, reason: label);
    }

    tab.selectedPaths.add('lib/a.dart');
    for (final label in [
      'Show Diff in Tab',
      'Edit in New Tab',
      'Stage Hunks / Lines…',
      'Blame File',
      'Rename / Move…',
      'Untrack (Keep on Disk)',
      'Delete File…',
      'Ignore a.dart (.gitignore)',
      'Ignore *.dart (.gitignore)',
      'Ignore lib/ (.gitignore)',
    ]) {
      expect(_find(items(), label).onPressed, isNotNull, reason: label);
    }

    // Two files: only what works on several files at once.
    tab.selectedPaths.add('lib/b.dart');
    expect(_find(items(), 'Show Combined Diff').onPressed, isNotNull);
    expect(_find(items(), 'Untrack (Keep on Disk)').onPressed, isNotNull);
    expect(_find(items(), 'Rename / Move…').onPressed, isNull);

    // Git does not track the file yet.
    tab.selectedPaths
      ..clear()
      ..add('new.txt');
    expect(_find(items(), 'Edit in New Tab').onPressed, isNotNull);
    expect(_find(items(), 'Rename / Move…').onPressed, isNull);
    expect(_find(items(), 'Stage Hunks / Lines…').onPressed, isNull);
  });

  testWidgets('deleting a file asks first', (tester) async {
    final controller = await _controller();
    final tab = _repoWithFiles()..selectedPaths.add('lib/a.dart');
    controller.debugAddRepoTabs([tab]);
    final items = await _extras(tester, controller);

    _find(items(), 'Delete File…').onPressed!();
    await tester.pumpAndSettle();
    expect(find.text('Delete files?'), findsOneWidget);
    expect(find.textContaining('lib/a.dart'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.text('Delete files?'), findsNothing);
  });

  testWidgets('a file filter returns to the file list', (tester) async {
    final controller = await _controller();
    final tab = _repoWithFiles()..showLogView = true;
    controller.debugAddRepoTabs([tab]);
    final items = await _extras(tester, controller);

    _find(items(), 'Show Staged').onPressed!();
    expect(tab.filter, GitStatusFilter.staged);
    expect(tab.showLogView, isFalse);
    expect(_find(items(), 'Show Staged').checked, isTrue);
  });

  testWidgets('settings can be switched and pages opened', (tester) async {
    final controller = await _controller();
    int? opened;
    final items = await _extras(
      tester,
      controller,
      onOpenSettingsPage: (page) => opened = page,
    );

    final before = controller.diffIgnoreWhitespace;
    _find(items(), 'Ignore whitespace (-w)').onPressed!();
    expect(controller.diffIgnoreWhitespace, !before);
    expect(_find(items(), 'Ignore whitespace (-w)').checked, !before);

    final wrap = controller.editorSettings.wordWrap;
    _find(items(), 'Word Wrap').onPressed!();
    expect(controller.editorSettings.wordWrap, !wrap);

    _find(items(), 'Log page size…').onPressed!();
    expect(opened, SettingsWindowScreen.repoAndDiffPage);
  });

  testWidgets('every setting is in Search Actions', (tester) async {
    final controller = await _controller();
    final items = await _extras(tester, controller);
    final offered = {
      for (final i in items()) i.command.label.replaceAll('…', ''),
    };

    // Offered by the View menu, or not something to search for.
    const covered = {
      'Color Theme',
      'Preview',
      'Main Menu Position',
      'Window Controls Orientation',
      'Use macOS Global Menu Bar',
      'Show Project Pane',
      'Show Inspector Pane',
      'Show Toolbar',
      'Toolbar Position',
      'Toolbar Style',
      'Toolbar Buttons',
      'Reset toolbar',
      'Default Diff Layout',
      'Untracked files shown',
      'Show ignored files',
      'Save global Git config',
      'Detected CLI',
      // Listed as "Clear Recent Repositories".
      'Recent repositories',
    };

    _useWindow(tester, const Size(1280, 6000));
    final missing = <String>{};
    for (var page = 0; page < SettingsWindowScreen.shortcutsPage; page++) {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark(accent: AppAccent.gitGreen),
          home: SettingsWindowScreen(
            key: ValueKey(page),
            controller: controller,
            isStandaloneWindow: false,
            initialPage: page,
            hostingPageBuilder: (_) =>
                HostingSettingsPage(controller: controller),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final titles = {
        for (final row in tester.widgetList<AppSettingsRow>(
          find.byType(AppSettingsRow),
        ))
          row.title,
      };
      expect(titles, isNotEmpty, reason: 'page $page');
      for (final title in titles) {
        final name = title.replaceAll(' (one per line)', '');
        if (!offered.contains(name) && !covered.contains(title)) {
          missing.add('$page: $title');
        }
      }
    }
    expect(missing, isEmpty);
  });

  testWidgets('the app lists menu commands and the extra actions', (
    tester,
  ) async {
    _useWindow(tester, const Size(1280, 800));
    final controller = await _controller();
    await tester.pumpWidget(SmartGitApp(controller: controller));
    await tester.pump();
    tester
        .widget<AppMenuBar>(find.byType(AppMenuBar).first)
        .actions
        .onSearchActions();
    await tester.pumpAndSettle();

    final items = tester
        .widget<ActionSearchDialog>(find.byType(ActionSearchDialog))
        .items;
    expect(_find(items, 'Clone Repository…').onPressed, isNotNull);
    expect(_find(items, 'Close Other Tabs').onPressed, isNull);

    await tester.enterText(
      find.byKey(const Key('action_search_field')),
      'log page size',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Log page size…'));
    await tester.pumpAndSettle();
    expect(find.byType(SettingsWindowScreen), findsOneWidget);
    expect(find.text('Log page size'), findsOneWidget);
  });
}
