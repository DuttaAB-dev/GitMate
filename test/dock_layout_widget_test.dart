import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:smart_git_client/ui/layout/dock_layout.dart';
import 'package:smart_git_client/ui/layout/pane_layout_model.dart';
import 'package:smart_vcs_kit/smart_vcs_kit.dart';

Widget _harness({
  required PaneLayout initial,
  void Function(PaneLayout)? onChanged,
}) {
  var layout = initial;
  return MaterialApp(
    home: Scaffold(
      body: ContextMenuHost(
        child: StatefulBuilder(
          builder: (context, setState) => DockLayoutView(
            layout: layout,
            center: const Center(child: Text('CENTER')),
            paneBuilder: (pane) => Center(child: Text('BODY:${pane.name}')),
            onMovePane: (pane, target, {index}) {
              setState(() {
                layout = layout.movePane(pane, target, index: index);
              });
              onChanged?.call(layout);
            },
            onSelectPane: (pane) {
              setState(() {
                layout = layout.selectPane(pane);
              });
              onChanged?.call(layout);
            },
            onMinimizePane: (pane) {
              setState(() {
                layout = layout.minimizePane(pane);
              });
              onChanged?.call(layout);
            },
            onShowOnlyPane: (pane) {
              setState(() {
                layout = layout.showOnlyPane(pane);
              });
              onChanged?.call(layout);
            },
            onToggleDock: (slot) {
              setState(() {
                layout = layout.setCollapsed(slot, !layout.isCollapsed(slot));
              });
              onChanged?.call(layout);
            },
            onSetDockSize: (slot, size) {
              setState(() {
                layout = layout.setDockSize(slot, size);
              });
              onChanged?.call(layout);
            },
          ),
        ),
      ),
    ),
  );
}

/// The smallest window the app allows; the docks give way below their size.
void _useSmallestWindow() {
  final view = TestWidgetsFlutterBinding.ensureInitialized()
      .platformDispatcher
      .views
      .first;
  setUp(() {
    view.devicePixelRatio = 1;
    view.physicalSize = const Size(960, 620);
  });
  tearDown(view.reset);
}

void main() {
  _useSmallestWindow();
  testWidgets('Project and Refs are tabs in the left dock', (tester) async {
    tester.view.physicalSize = const Size(960, 620);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      _harness(initial: PaneLayout.defaults().setDockSize(DockSlot.left, 360)),
    );

    expect(find.byKey(const Key('dock_tab_project')), findsOneWidget);
    expect(find.byKey(const Key('dock_tab_refs')), findsOneWidget);
    expect(find.text('BODY:project'), findsOneWidget);

    await tester.tap(find.byKey(const Key('dock_tab_refs')));
    await tester.pump();
    expect(find.text('BODY:refs'), findsOneWidget);
  });

  testWidgets('Collapsed rail appears when right dock is hidden', (
    tester,
  ) async {
    final hidden = PaneLayout.defaults().setCollapsed(DockSlot.right, true);
    await tester.pumpWidget(_harness(initial: hidden));

    expect(find.byKey(const Key('dock_rail_right')), findsOneWidget);
    expect(find.byKey(const Key('dock_container_right')), findsNothing);

    await tester.tap(find.byIcon(Icons.difference_outlined));
    await tester.pump();
    expect(find.byKey(const Key('dock_container_right')), findsOneWidget);
    expect(find.text('BODY:diff'), findsOneWidget);
  });

  testWidgets('Context menu Move to Bottom moves Diff to bottom dock', (
    tester,
  ) async {
    PaneLayout? latest;
    await tester.pumpWidget(
      _harness(
        initial: PaneLayout.defaults(),
        onChanged: (l) => latest = l,
      ),
    );

    final diffTab = find.byKey(const Key('dock_tab_diff'));
    expect(diffTab, findsOneWidget);

    await tester.tap(diffTab, buttons: kSecondaryMouseButton);
    await tester.pumpAndSettle();

    final moveToBottom = find.text('Move to Bottom');
    expect(moveToBottom, findsOneWidget);
    await tester.tap(moveToBottom);
    await tester.pumpAndSettle();

    expect(latest, isNotNull);
    expect(latest!.slotOf(DockPane.diff), DockSlot.bottom);
    expect(find.byKey(const Key('dock_container_bottom')), findsOneWidget);
    expect(find.byKey(const Key('dock_container_right')), findsOneWidget);
  });

  testWidgets('Canceling a tab drag clears all drop zone highlights', (
    tester,
  ) async {
    await tester.pumpWidget(_harness(initial: PaneLayout.defaults()));

    final start = tester.getCenter(find.byKey(const Key('dock_tab_diff')));
    final gesture = await tester.startGesture(start);
    await gesture.moveBy(const Offset(-40, 40));
    await tester.pump();

    expect(find.byKey(const Key('dock_drop_zone_bottom')), findsOneWidget);

    await gesture.cancel();
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('dock_drop_zone_left')), findsNothing);
    expect(find.byKey(const Key('dock_drop_zone_right')), findsNothing);
    expect(find.byKey(const Key('dock_drop_zone_bottom')), findsNothing);
  });

  testWidgets('Dropping a tab on a drop zone clears all drop zone highlights', (
    tester,
  ) async {
    await tester.pumpWidget(_harness(initial: PaneLayout.defaults()));

    final start = tester.getCenter(find.byKey(const Key('dock_tab_diff')));
    final gesture = await tester.startGesture(start);
    await gesture.moveBy(const Offset(-40, 40));
    await tester.pump();

    final dropZone = find.byKey(const Key('dock_drop_zone_bottom'));
    expect(dropZone, findsOneWidget);

    await gesture.moveTo(tester.getCenter(dropZone));
    await tester.pump();
    await gesture.up();
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('dock_drop_zone_left')), findsNothing);
    expect(find.byKey(const Key('dock_drop_zone_right')), findsNothing);
    expect(find.byKey(const Key('dock_drop_zone_bottom')), findsNothing);
  });

  testWidgets('Minimize button moves tab to rail, rail icon solos', (
    tester,
  ) async {
    await tester.pumpWidget(
      _harness(
        initial: PaneLayout.defaults()
            .setDockSize(DockSlot.left, 320)
            .setDockSize(DockSlot.right, 340),
      ),
    );

    // Minimize active tab (project) in left dock.
    await tester.tap(find.byKey(const Key('minimize_pane_project_button')));
    await tester.pump();

    expect(find.byKey(const Key('dock_rail_left')), findsOneWidget);
    expect(find.byKey(const Key('rail_pane_project')), findsOneWidget);
    expect(find.byKey(const Key('dock_container_left')), findsOneWidget);
    expect(find.byKey(const Key('dock_tab_refs')), findsOneWidget);
    expect(find.byKey(const Key('dock_tab_project')), findsNothing);
    expect(find.text('BODY:refs'), findsOneWidget);

    // Click rail icon for project -> solo-shows project, minimizes refs.
    await tester.tap(find.byKey(const Key('rail_pane_project')));
    await tester.pump();

    expect(find.byKey(const Key('dock_tab_project')), findsOneWidget);
    expect(find.byKey(const Key('dock_tab_refs')), findsNothing);
    expect(find.byKey(const Key('rail_pane_refs')), findsOneWidget);
    expect(find.text('BODY:project'), findsOneWidget);
  });

  testWidgets('A dock is open exactly while it has an open tab', (tester) async {
    await tester.pumpWidget(_harness(initial: PaneLayout.defaults()));

    for (final (slot, panes) in const [
      ('left', [DockPane.project, DockPane.refs]),
      ('right', [
        DockPane.diff,
        DockPane.commit,
        DockPane.history,
        DockPane.blame,
      ]),
    ]) {
      final dock = find.byKey(Key('dock_container_$slot'));
      for (final pane in panes) {
        expect(dock, findsOneWidget);
        await tester.tap(find.byKey(Key('minimize_pane_${pane.name}_button')));
        await tester.pump();
      }
      expect(dock, findsNothing);

      // The rail holds the toggle and the pane icons; its empty part does
      // nothing.
      final rail = find.byKey(Key('dock_rail_$slot'));
      expect(
        find.descendant(of: rail, matching: find.byType(IconButton)),
        findsNWidgets(panes.length + 1),
      );
      await tester.tapAt(tester.getRect(rail).bottomCenter - const Offset(0, 5));
      await tester.pump();
      expect(dock, findsNothing);

      // Opening a single tab brings the dock back.
      await tester.tap(find.byKey(Key('rail_pane_${panes.last.name}')));
      await tester.pump();
      expect(dock, findsOneWidget);
      expect(find.text('BODY:${panes.last.name}'), findsOneWidget);
    }
  });

  testWidgets('Overflow button appears at narrow width and keeps active tab visible', (
    tester,
  ) async {
    // Narrow right dock with 4 tabs (diff, commit, history, blame).
    final narrow = PaneLayout.defaults()
        .setDockSize(DockSlot.right, 280)
        .selectPane(DockPane.blame);
    await tester.pumpWidget(_harness(initial: narrow));

    // Active tab (blame) must remain visible even at narrow width.
    expect(find.byKey(const Key('dock_tab_blame')), findsOneWidget);
    final overflowBtn = find.byKey(const Key('dock_tab_overflow_right'));
    expect(overflowBtn, findsOneWidget);

    // Open overflow menu and pick Commit.
    await tester.tap(overflowBtn);
    await tester.pumpAndSettle();

    final commitItem = find.text('Commit');
    expect(commitItem, findsOneWidget);
    await tester.tap(commitItem);
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('dock_tab_commit')), findsOneWidget);
    expect(find.text('BODY:commit'), findsOneWidget);
  });

  testWidgets('Docks give way in a small window and come back', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1600, 1000);
    addTearDown(tester.view.reset);
    var saved = PaneLayout.defaults()
        .setDockSize(DockSlot.left, 400)
        .setDockSize(DockSlot.right, 800)
        .setDockSize(DockSlot.bottom, 480)
        .selectPane(DockPane.console);
    await tester.pumpWidget(
      _harness(initial: saved, onChanged: (l) => saved = l),
    );
    Size dock(DockSlot slot) =>
        tester.getSize(find.byKey(Key('dock_container_${slot.name}')));
    Size center() => tester.getSize(find.byKey(const ValueKey('dock_center')));
    void expectOwnSizes() {
      expect(dock(DockSlot.left).width, 400);
      expect(dock(DockSlot.right).width, 800);
      expect(dock(DockSlot.bottom).height, 480);
    }

    expectOwnSizes();
    // The smallest window the app allows, less its title and tab bars.
    tester.view.physicalSize = const Size(960, 540);
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(center().width, closeTo(320, 0.01));
    expect(center().height, closeTo(200, 0.01));
    expect(dock(DockSlot.left).width, greaterThanOrEqualTo(160));
    expect(dock(DockSlot.right).width, greaterThanOrEqualTo(280));

    tester.view.physicalSize = const Size(1600, 1000);
    await tester.pump();
    expectOwnSizes();

    // A splitter follows the cursor from where it is shown.
    tester.view.physicalSize = const Size(960, 540);
    await tester.pump();
    final drag = await tester.startGesture(
      tester.getCenter(find.byKey(const Key('dock_splitter_left'))),
      kind: PointerDeviceKind.mouse,
    );
    final before = dock(DockSlot.left).width;
    await drag.moveBy(const Offset(-10, 0));
    await tester.pump();
    final start = dock(DockSlot.left).width;
    await drag.moveBy(const Offset(-20, 0));
    await tester.pump();
    expect(start, inInclusiveRange(before - 10, before));
    expect(dock(DockSlot.left).width, closeTo(start - 20, 0.01));
    await drag.up();
    await tester.pump();
    expect(saved.sizeOf(DockSlot.left), closeTo(start - 20, 0.01));
    expect(saved.sizeOf(DockSlot.right), 800);
  });
}
