import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:smart_git_client/models/git_models.dart';
import 'package:smart_git_client/services/git_runner.dart';
import 'package:smart_git_client/services/git_service.dart';
import 'package:smart_git_client/state/git_controller.dart';
import 'package:smart_git_client/ui/widgets/log_graph_view.dart';
import 'package:smart_git_client/ui/widgets/table_parts.dart';
import 'package:smart_vcs_kit/smart_vcs_kit.dart';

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

String _sha(int i) => i.toRadixString(16).padLeft(40, 'a');

class _LogService extends GitService {
  _LogService(this.commits) : super(runner: _NoopRunner());

  final List<GitCommit> commits;

  @override
  Future<List<GitCommit>> log(
    String repoPath, {
    List<String> refs = const [],
    bool all = false,
    int maxCount = 500,
    int skip = 0,
    String? path,
    bool follow = false,
    String? author,
    String? grep,
    String? pickaxe,
    String? since,
    String? until,
    bool firstParent = false,
    bool noMerges = false,
    bool topoOrder = true,
  }) async => commits;

  /// Holds the changed files back while set, as a slow repository would.
  Completer<void>? changedFilesGate;

  @override
  Future<List<GitChangedFile>> changedFiles(
    String repoPath,
    String sha, {
    bool renameDetection = true,
  }) async {
    await changedFilesGate?.future;
    return const [];
  }
}

GitCommit _commit(int i, {List<String> refs = const []}) => GitCommit(
  sha: _sha(i),
  parents: [_sha(i + 1)],
  authorName: 'Author $i',
  authorEmail: 'a@b',
  authorTime: DateTime(2026),
  committerName: 'c',
  committerEmail: 'c@d',
  commitTime: DateTime(2026),
  refs: refs,
  subject: 'Commit $i',
  body: '',
);

Future<void> _pump(
  WidgetTester tester,
  Size size, {
  List<GitCommit>? commits,
  Completer<void>? changedFilesGate,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.reset);
  final c = GitController(
    gitService: _LogService(commits ?? [for (var i = 0; i < 40; i++) _commit(i)])
      ..changedFilesGate = changedFilesGate,
  );
  addTearDown(c.dispose);
  final tab = RepoTabState(repoRoot: '/r/a')
    ..refs = const [
      GitRef(
        kind: GitRefKind.localBranch,
        fullName: 'refs/heads/x',
        shortName: 'x',
        sha: '',
      ),
    ];
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.dark(),
      home: ContextMenuHost(
        child: Scaffold(
          body: LogGraphView(controller: c, tab: tab, onClose: () {}),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Finder _row(int i) => find.ancestor(
  of: find.text('Commit $i'),
  matching: find.byType(TableRowSurface),
);

void main() {
  for (final width in const [1200.0, 900.0, 899.0, 640.0, 639.0, 420.0, 300.0]) {
    testWidgets('no filter is cut off at width $width', (tester) async {
      await _pump(tester, Size(width, 700));
      final more = find.byKey(const Key('graph_more_filters'));
      await tester.tap(more);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      for (final (name, control) in [
        ('scope', find.byType(AppDropdown<String>)),
        for (final hint in const [
          'Search message, author, SHA…',
          'Path filter…',
          'Author…',
          'Pickaxe (-S text)…',
        ])
          (hint, find.widgetWithText(TextField, hint)),
        ('toggle 1', find.byType(FilterChip).first),
        ('toggle 2', find.byType(FilterChip).last),
        ('more', more),
        ('since', find.text('Since…')),
        ('until', find.text('Until…')),
        ('refresh', find.byTooltip('Refresh log')),
        ('close', find.byTooltip('Back to files')),
      ]) {
        expect(control, findsOneWidget, reason: name);
        final rect = tester.getRect(control);
        expect(rect.left, greaterThanOrEqualTo(0), reason: name);
        expect(rect.right, lessThanOrEqualTo(width), reason: name);
        expect(control.hitTestable(), findsOneWidget, reason: name);
      }
      // Still usable, not squeezed to nothing.
      expect(
        tester
            .getSize(
              find.widgetWithText(TextField, 'Search message, author, SHA…'),
            )
            .width,
        greaterThan(70),
      );
    }, variant: TargetPlatformVariant.only(TargetPlatform.linux));
  }

  testWidgets('columns fit, then resize on their own and scroll', (
    tester,
  ) async {
    await _pump(tester, const Size(700, 600));
    double w(String key) => tester.getSize(find.byKey(Key(key))).width;
    expect(w('graph_table_content'), 700, reason: 'all columns fit at first');

    final author = w('graph_header_author');
    final subject = w('graph_header_subject');
    await tester.timedDrag(
      find.byKey(const Key('graph_resize_subject')),
      const Offset(150, 0),
      const Duration(milliseconds: 200),
    );
    await tester.pumpAndSettle();
    expect(w('graph_header_subject'), closeTo(subject + 150, 25));
    expect(w('graph_header_author'), author);
    expect(w('graph_table_content'), greaterThan(780));

    // The rows line up with their headers.
    final content = find.byKey(const Key('graph_table_content'));
    double x(Finder f) => tester.getTopLeft(f).dx;
    expect(
      x(find.text('Author 0')),
      closeTo(
        x(find.descendant(of: content, matching: find.text('Author'))),
        0.01,
      ),
    );

    // Shift+wheel-like sideways scrolling moves header and rows together.
    final before = x(find.text('Commit 1'));
    final pointer = TestPointer(1, PointerDeviceKind.mouse)
      ..hover(tester.getCenter(_row(3)));
    await tester.sendEventToBinding(pointer.scroll(const Offset(60, 0)));
    await tester.pumpAndSettle();
    expect(x(find.text('Commit 1')), closeTo(before - 60, 1));
    await tester.sendEventToBinding(pointer.scroll(const Offset(-60, 0)));
    await tester.pumpAndSettle();

    // Room to reach every handle.
    tester.view.physicalSize = const Size(1200, 600);
    await tester.pumpAndSettle();
    for (final column in const ['graph', 'author', 'date']) {
      final width = w('graph_header_$column');
      await tester.timedDrag(
        find.byKey(Key('graph_resize_$column')),
        const Offset(40, 0),
        const Duration(milliseconds: 200),
      );
      await tester.pumpAndSettle();
      expect(w('graph_header_$column'), greaterThan(width), reason: column);
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('rows alternate, hover and are outlined under their menu', (
    tester,
  ) async {
    await _pump(tester, const Size(900, 600));
    AnimatedContainer box(int i) => tester.widget(
      find.descendant(of: _row(i), matching: find.byType(AnimatedContainer)),
    );
    Color? color(int i) => (box(i).decoration! as BoxDecoration).color;
    expect(color(2), isNull);
    expect(color(1), isNotNull);
    expect(color(3), color(1));

    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    await mouse.moveTo(tester.getCenter(_row(2)));
    await tester.pumpAndSettle();
    expect(color(2), isNotNull);
    expect(color(2), isNot(color(1)));

    await tester.tap(_row(2), buttons: kSecondaryMouseButton);
    await tester.pumpAndSettle();
    expect(find.text('Copy SHA'), findsOneWidget);
    expect(box(2).foregroundDecoration, isNotNull);

    // Right-clicking another row moves the menu and the outline.
    await tester.tap(_row(1), buttons: kSecondaryMouseButton);
    await tester.pumpAndSettle();
    expect(box(2).foregroundDecoration, isNull);
    expect(box(1).foregroundDecoration, isNotNull);

    await tester.tapAt(const Offset(890, 590));
    await tester.pumpAndSettle();
    expect(find.text('Copy SHA'), findsNothing);
    expect(box(1).foregroundDecoration, isNull);
  });

  testWidgets('More is green only while one of its filters is set', (
    tester,
  ) async {
    for (final width in const [1200.0, 500.0]) {
      await _pump(tester, Size(width, 600));
      final more = find.byKey(const Key('graph_more_filters'));
      final green = Theme.of(tester.element(more)).colorScheme.primary;
      Color? color() {
        final icon = find.descendant(of: more, matching: find.byType(Icon));
        return tester.widget<Icon>(icon).color ??
            IconTheme.of(tester.element(icon)).color;
      }

      expect(color(), isNot(green), reason: '$width');
      await tester.tap(more);
      await tester.pumpAndSettle();
      await tester.enterText(find.widgetWithText(TextField, 'Author…'), 'x');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(color(), green, reason: '$width');
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('many refs leave room for the subject', (tester) async {
    await _pump(
      tester,
      const Size(420, 600),
      commits: [
        _commit(
          0,
          refs: [for (var i = 0; i < 4; i++) 'a-rather-long-branch-name-$i'],
        ),
      ],
    );
    expect(tester.takeException(), isNull);
    expect(tester.getSize(find.text('Commit 0')).width, greaterThan(20));
    // The first name is shortened, not cut off by the edge of its area.
    final chip = find.descendant(
      of: find.byType(TableRowSurface),
      matching: find.text('a-rather-long-branch-name-0'),
    );
    expect(
      tester.getRect(chip).right,
      lessThan(tester.getRect(find.text('Commit 0')).left),
    );
  });

  testWidgets('details lay out while the changed files are loading', (
    tester,
  ) async {
    final gate = Completer<void>();
    await _pump(tester, const Size(1000, 700), changedFilesGate: gate);
    await tester.tap(find.text('Commit 1'));
    await tester.pump();
    expect(tester.takeException(), isNull);
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(tester.takeException(), isNull);
    gate.complete();
    await tester.pumpAndSettle();
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });
}
