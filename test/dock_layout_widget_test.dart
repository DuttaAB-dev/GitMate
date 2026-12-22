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
            onShowAllInDock: (slot) {
              setState(() {
                layout = layout.showAllInDock(slot);
              });
              onChanged?.call(layout);
            },
            onSetCollapsed: (slot, collapsed) {
              setState(() {
                layout = layout.setCollapsed(slot, collapsed);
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

void main() {
  testWidgets('Project and Refs are tabs in the left dock', (tester) async {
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

  testWidgets('Minimize button moves tab to rail, rail icon solos, show-dock restores all', (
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

    // Click show-dock chevron -> un-minimizes all panes in left dock.
    await tester.tap(find.byKey(const Key('expand_dock_left_button')));
    await tester.pump();

    expect(find.byKey(const Key('dock_rail_left')), findsNothing);
    expect(find.byKey(const Key('dock_tab_project')), findsOneWidget);
    expect(find.byKey(const Key('dock_tab_refs')), findsOneWidget);
    expect(find.text('BODY:project'), findsOneWidget);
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
}
