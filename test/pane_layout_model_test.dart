import 'package:flutter_test/flutter_test.dart';
import 'package:smart_git_client/ui/layout/pane_layout_model.dart';

void main() {
  group('PaneLayout', () {
    test('defaults place Project and Refs on left, Diff/Commit/History/Blame on right', () {
      final layout = PaneLayout.defaults();
      expect(layout.panesIn(DockSlot.left), [DockPane.project, DockPane.refs]);
      expect(layout.panesIn(DockSlot.right), [
        DockPane.diff,
        DockPane.commit,
        DockPane.history,
        DockPane.blame,
      ]);
      expect(layout.panesIn(DockSlot.bottom), isEmpty);
      expect(layout.activePaneIn(DockSlot.left), DockPane.project);
      expect(layout.activePaneIn(DockSlot.right), DockPane.diff);
      expect(layout.activePaneIn(DockSlot.bottom), isNull);
    });

    test('movePane moves a pane across docks and expands target', () {
      var layout = PaneLayout.defaults().setCollapsed(DockSlot.bottom, true);
      layout = layout.movePane(DockPane.diff, DockSlot.bottom);

      expect(layout.panesIn(DockSlot.right), [
        DockPane.commit,
        DockPane.history,
        DockPane.blame,
      ]);
      expect(layout.activePaneIn(DockSlot.right), DockPane.commit);
      expect(layout.panesIn(DockSlot.bottom), [DockPane.diff]);
      expect(layout.activePaneIn(DockSlot.bottom), DockPane.diff);
      expect(layout.isCollapsed(DockSlot.bottom), isFalse);
    });

    test('reorderPane reorders panes inside the same dock', () {
      final layout = PaneLayout.defaults().reorderPane(DockSlot.left, 1, 0);
      expect(layout.panesIn(DockSlot.left), [DockPane.refs, DockPane.project]);
    });

    test('collapse and selectPane update collapsed state and active tab', () {
      var layout = PaneLayout.defaults().setCollapsed(DockSlot.left, true);
      expect(layout.isCollapsed(DockSlot.left), isTrue);
      expect(layout.isDockExpandedFor(DockPane.project), isFalse);

      layout = layout.selectPane(DockPane.refs);
      expect(layout.isCollapsed(DockSlot.left), isFalse);
      expect(layout.activePaneIn(DockSlot.left), DockPane.refs);
    });

    test('JSON round-trip preserves assignment, order, active, sizes, collapsed', () {
      final original = PaneLayout.defaults()
          .movePane(DockPane.refs, DockSlot.bottom)
          .setDockSize(DockSlot.left, 300)
          .setDockSize(DockSlot.bottom, 180)
          .setCollapsed(DockSlot.right, true);

      final restored = PaneLayout.fromJson(original.toJson());
      expect(restored, original);
    });

    test('fromJson recovers missing panes without duplication', () {
      final restored = PaneLayout.fromJson({
        'docks': {
          'left': ['project', 'project'],
        },
      });
      final allPanes = [
        for (final slot in DockSlot.values) ...restored.panesIn(slot),
      ];
      expect(allPanes.toSet(), DockPane.values.toSet());
      expect(allPanes.length, DockPane.values.length);
    });

    test('fromJson migrates legacy inspector pane into 4 panes in place', () {
      final restored = PaneLayout.fromJson({
        'docks': {
          'left': ['project', 'refs'],
          'right': ['inspector'],
          'bottom': [],
        },
        'activePanes': {
          'left': 'project',
          'right': 'inspector',
        },
      });
      expect(restored.panesIn(DockSlot.right), [
        DockPane.diff,
        DockPane.commit,
        DockPane.history,
        DockPane.blame,
      ]);
      expect(restored.activePaneIn(DockSlot.right), DockPane.diff);
    });

    test('migrateLegacy maps old visibility and mode preferences', () {
      final migrated = PaneLayout.migrateLegacy(
        leftPaneVisible: false,
        inspectorPaneVisible: true,
        leftPaneMode: 'refs',
        leftPaneWidth: 280,
        rightPaneWidth: 500,
      );

      expect(migrated.isCollapsed(DockSlot.left), isTrue);
      expect(migrated.isCollapsed(DockSlot.right), isFalse);
      expect(migrated.activePaneIn(DockSlot.left), DockPane.refs);
      expect(migrated.sizeOf(DockSlot.left), 280);
      expect(migrated.sizeOf(DockSlot.right), 500);
    });
  });
}
