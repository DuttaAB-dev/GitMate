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
    await tester.pumpWidget(_harness(initial: PaneLayout.defaults()));

    expect(find.byKey(const Key('dock_tab_project')), findsOneWidget);
    expect(find.byKey(const Key('dock_tab_refs')), findsOneWidget);
    expect(find.text('BODY:project'), findsOneWidget);

    await tester.tap(find.byKey(const Key('dock_tab_refs')));
    await tester.pump();
    expect(find.text('BODY:refs'), findsOneWidget);
  });

  testWidgets('Collapsed rail appears when Inspector dock is hidden', (
    tester,
  ) async {
    final hidden = PaneLayout.defaults().setCollapsed(DockSlot.right, true);
    await tester.pumpWidget(_harness(initial: hidden));

    expect(find.byKey(const Key('dock_rail_right')), findsOneWidget);
    expect(find.byKey(const Key('dock_container_right')), findsNothing);

    await tester.tap(find.byIcon(Icons.view_sidebar_outlined));
    await tester.pump();
    expect(find.byKey(const Key('dock_container_right')), findsOneWidget);
    expect(find.text('BODY:inspector'), findsOneWidget);
  });

  testWidgets('Context menu Move to Bottom moves Inspector to bottom dock', (
    tester,
  ) async {
    PaneLayout? latest;
    await tester.pumpWidget(
      _harness(
        initial: PaneLayout.defaults(),
        onChanged: (l) => latest = l,
      ),
    );

    final inspectorTab = find.byKey(const Key('dock_tab_inspector'));
    expect(inspectorTab, findsOneWidget);

    await tester.tap(inspectorTab, buttons: kSecondaryMouseButton);
    await tester.pumpAndSettle();

    final moveToBottom = find.text('Move to Bottom');
    expect(moveToBottom, findsOneWidget);
    await tester.tap(moveToBottom);
    await tester.pumpAndSettle();

    expect(latest, isNotNull);
    expect(latest!.slotOf(DockPane.inspector), DockSlot.bottom);
    expect(find.byKey(const Key('dock_container_bottom')), findsOneWidget);
    expect(find.byKey(const Key('dock_container_right')), findsNothing);
  });
}
