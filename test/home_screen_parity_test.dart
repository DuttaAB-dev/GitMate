import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:smart_git_client/main.dart';
import 'package:smart_git_client/services/git_exception.dart';
import 'package:smart_git_client/services/git_runner.dart';
import 'package:smart_git_client/services/git_service.dart';
import 'package:smart_git_client/services/window_channel.dart';
import 'package:smart_git_client/state/git_controller.dart';
import 'package:smart_git_client/ui/widgets/error_details.dart';
import 'package:smart_git_client/ui/widgets/window_title_bar.dart';
import 'package:smart_vcs_kit/smart_vcs_kit.dart';

class _FakeGitRunner extends GitRunner {
  bool offline = false;
  final List<List<String>> fetches = [];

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
    if (args.first == 'fetch') {
      fetches.add(args);
      if (offline) {
        throw GitException.fromResult(
          stderr: "fatal: unable to access 'https://x.test/a.git/': "
              'Failed to connect to x.test port 443: Could not connect to server',
          stdout: '',
          exitCode: 128,
          commandLine: 'git fetch',
        );
      }
    }
    return CommandResult(
      commandLine: 'git ${args.join(' ')}',
      stdout: 'git version 2.47.0\n',
      stderr: '',
      exitCode: 0,
      duration: Duration.zero,
    );
  }
}

void main() {
  testWidgets(
    'HomeScreen wires onAmendCommit, onRenameBranch, onDeleteBranch, onDiagnostics',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final controller = GitController(
        gitService: GitService(runner: _FakeGitRunner()),
      );
      addTearDown(controller.dispose);

      await tester.pumpWidget(SmartGitApp(controller: controller));
      await tester.pump();

      final titleBar = tester.widget<WindowTitleBar>(
        find.byType(WindowTitleBar),
      );
      final actions = titleBar.menuActions;
      expect(actions.onAmendCommit, isNotNull);
      expect(actions.onRenameBranch, isNotNull);
      expect(actions.onDeleteBranch, isNotNull);
      expect(actions.onDiagnostics, isNotNull);
    },
  );

  testWidgets('The window can be dragged by anything in the title bar', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final calls = <String>[];
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(gitWindowControlsChannel, (call) async {
      calls.add(call.method);
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(gitWindowControlsChannel, null),
    );
    final controller = GitController(
      gitService: GitService(runner: _FakeGitRunner()),
    );
    addTearDown(controller.dispose);
    await tester.pumpWidget(SmartGitApp(controller: controller));
    await tester.pump();

    Future<List<String>> dragBy(Offset from, double distance) async {
      calls.clear();
      final mouse = await tester.startGesture(
        from,
        kind: PointerDeviceKind.mouse,
      );
      for (var moved = 0.0; moved < distance; moved++) {
        await mouse.moveBy(const Offset(1, 0));
      }
      await mouse.up();
      await tester.pump(kDoubleTapTimeout);
      return [...calls];
    }

    final bar = find.byType(WindowTitleBar);
    Finder inBar(Finder matching) =>
        find.descendant(of: bar, matching: matching);
    final settings = tester.getRect(
      find.byKey(const Key('titlebar_settings_button')),
    );
    final places = {
      'title': tester.getCenter(inBar(find.byType(WindowDragArea)).last),
      'menu': tester.getCenter(inBar(find.text('Branch'))),
      'settings': settings.center,
      'close': tester.getCenter(inBar(find.byTooltip('Close'))),
      'gap': settings.bottomCenter + const Offset(0, 2),
    };
    for (final MapEntry(key: name, value: place) in places.entries) {
      expect(await dragBy(place, 30), ['startDrag'], reason: name);
    }

    // An unsteady click is still a click.
    expect(await dragBy(places['close']!, 5), ['close']);
    await dragBy(places['menu']!, 5);
    await tester.pumpAndSettle();
    expect(find.text('New Branch…'), findsOneWidget);
  });

  testWidgets('HomeScreen error banner renders ErrorDetails for tab error', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final controller = GitController(
      gitService: GitService(runner: _FakeGitRunner()),
    );
    addTearDown(controller.dispose);

    final tmp = Directory.systemTemp.createTempSync('sgc_parity_');
    addTearDown(() => tmp.deleteSync(recursive: true));

    await controller.openRepository(tmp.path);
    final tab = controller.activeTab!;
    tab.setError(
      const GitException(
        kind: GitErrorKind.nonFastForward,
        commandLine: 'git push origin main',
        exitCode: 1,
        stderr: 'rejected: non-fast-forward',
        message: 'Push failed',
      ),
    );
    controller.notifyListeners();

    await tester.pumpWidget(SmartGitApp(controller: controller));
    await tester.pump();

    expect(find.byType(ErrorDetails), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(ErrorDetails),
        matching: find.text('Push failed'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('an unreachable remote is shown once and can be dismissed', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final controller = GitController(
      gitService: GitService(runner: _FakeGitRunner()),
    );
    addTearDown(controller.dispose);
    final tmp = Directory.systemTemp.createTempSync('sgc_offline_');
    addTearDown(() => tmp.deleteSync(recursive: true));

    await controller.openRepository(tmp.path);
    final tab = controller.activeTab!;
    tab.offlineNotice = 'Remote unreachable (https://x.test/).\nfatal: no route';
    await tester.pumpWidget(SmartGitApp(controller: controller));
    await tester.pump();

    final notice = find.textContaining('Remote unreachable');
    final banner = find.byKey(const Key('offline_banner'));
    expect(notice, findsOneWidget);

    // The icons at both ends are equally far from the bar's edges.
    final bar = tester.getRect(banner);
    final icon = tester.getRect(
      find.descendant(of: banner, matching: find.byIcon(Icons.cloud_off)),
    );
    final close = find.descendant(
      of: banner,
      matching: find.byIcon(Icons.close),
    );
    final closeRect = tester.getRect(close);
    expect(icon.left - bar.left, bar.right - closeRect.right);
    expect(icon.top - bar.top, bar.bottom - icon.bottom);
    expect(icon.top - bar.top, icon.left - bar.left);

    await tester.tap(close);
    await tester.pump();
    expect(notice, findsNothing);
  });

  testWidgets('Retry on the unreachable bar fetches, and success clears it', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final runner = _FakeGitRunner()..offline = true;
    final controller = GitController(gitService: GitService(runner: runner));
    addTearDown(controller.dispose);
    final tmp = Directory.systemTemp.createTempSync('sgc_retry_');
    addTearDown(() => tmp.deleteSync(recursive: true));
    await controller.openRepository(tmp.path);
    controller.activeTab!.offlineNotice = 'Remote unreachable (old).';
    await tester.pumpWidget(SmartGitApp(controller: controller));
    await tester.pump();

    final banner = find.byKey(const Key('offline_banner'));
    Future<void> retry() async {
      await tester.tap(
        find.descendant(of: banner, matching: find.text('Retry')),
      );
      // Lets the progress window close and the toast time out.
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(seconds: 1));
      }
    }

    await retry();
    expect(runner.fetches, hasLength(1));
    expect(runner.fetches.single, contains('--all'));
    expect(banner, findsOneWidget);

    runner.offline = false;
    await retry();
    expect(runner.fetches, hasLength(2));
    expect(banner, findsNothing);
  });
}
