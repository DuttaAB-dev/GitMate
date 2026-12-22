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
      expect(layout.panesIn(DockSlot.bottom), [
        DockPane.console,
        DockPane.terminal,
      ]);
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
      expect(layout.panesIn(DockSlot.bottom), [
        DockPane.console,
        DockPane.terminal,
        DockPane.diff,
      ]);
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
      expect(migrated.activePaneIn(DockSlot.left), isNull);
      expect(migrated.sizeOf(DockSlot.left), 280);
      expect(migrated.sizeOf(DockSlot.right), 500);
    });

    test('minimizePane moves pane to minimized, picks next active, and collapses on last', () {
      var layout = PaneLayout.defaults().minimizePane(DockPane.project);
      expect(layout.isMinimized(DockPane.project), isTrue);
      expect(layout.shownPanesIn(DockSlot.left), [DockPane.refs]);
      expect(layout.minimizedPanesIn(DockSlot.left), [DockPane.project]);
      expect(layout.activePaneIn(DockSlot.left), DockPane.refs);
      expect(layout.isCollapsed(DockSlot.left), isFalse);

      layout = layout.minimizePane(DockPane.refs);
      expect(layout.isCollapsed(DockSlot.left), isTrue);
      expect(layout.activePaneIn(DockSlot.left), isNull);
    });

    test('showOnlyPane solos target pane and showAllInDock restores all', () {
      var layout = PaneLayout.defaults().setCollapsed(DockSlot.right, true);
      expect(layout.isCollapsed(DockSlot.right), isTrue);

      layout = layout.showOnlyPane(DockPane.history);
      expect(layout.isCollapsed(DockSlot.right), isFalse);
      expect(layout.shownPanesIn(DockSlot.right), [DockPane.history]);
      expect(layout.minimizedPanesIn(DockSlot.right), [
        DockPane.diff,
        DockPane.commit,
        DockPane.blame,
      ]);
      expect(layout.activePaneIn(DockSlot.right), DockPane.history);

      layout = layout.showAllInDock(DockSlot.right);
      expect(layout.minimizedPanesIn(DockSlot.right), isEmpty);
      expect(layout.activePaneIn(DockSlot.right), DockPane.history);
    });

    test('fromJson migrates old collapsed map into minimized set', () {
      final restored = PaneLayout.fromJson({
        'docks': {
          'left': ['project', 'refs'],
          'right': ['diff', 'commit', 'history', 'blame'],
          'bottom': [],
        },
        'collapsed': {
          'left': true,
          'right': false,
          'bottom': false,
        },
      });
      expect(restored.isCollapsed(DockSlot.left), isTrue);
      expect(restored.minimized, {
        DockPane.project,
        DockPane.refs,
        DockPane.console,
        DockPane.terminal,
      });
      expect(restored.activePaneIn(DockSlot.left), isNull);
    });

    test('movePane keeps a minimized pane minimized in its new dock', () {
      var layout = PaneLayout.defaults().minimizePane(DockPane.blame);
      layout = layout.movePane(DockPane.blame, DockSlot.bottom);
      expect(layout.slotOf(DockPane.blame), DockSlot.bottom);
      expect(layout.isMinimized(DockPane.blame), isTrue);
      expect(layout.isCollapsed(DockSlot.bottom), isTrue);
    });
  });

  group('openFromRail', () {
    test('opens beside already-open tabs when the dock is open', () {
      final layout = PaneLayout.defaults()
          .minimizePane(DockPane.history)
          .openFromRail(DockPane.history);
      expect(layout.isMinimized(DockPane.history), isFalse);
      expect(layout.isMinimized(DockPane.diff), isFalse);
      expect(layout.isMinimized(DockPane.commit), isFalse);
      expect(layout.activePaneIn(DockSlot.right), DockPane.history);
    });

    test('shows only that pane when the dock is collapsed', () {
      final layout = PaneLayout.defaults()
          .setCollapsed(DockSlot.right, true)
          .openFromRail(DockPane.blame);
      expect(layout.shownPanesIn(DockSlot.right), [DockPane.blame]);
      expect(layout.isMinimized(DockPane.diff), isTrue);
    });
  });

  group('console pane', () {
    test('defaults to the bottom dock, minimized', () {
      final l = PaneLayout.defaults();
      expect(l.panesIn(DockSlot.bottom), [
        DockPane.console,
        DockPane.terminal,
      ]);
      expect(l.isMinimized(DockPane.console), isTrue);
    });

    test('is added minimized to layouts saved without it', () {
      final old = PaneLayout.defaults().toJson()
        ..['docks'] = {
          'left': ['project', 'refs'],
          'right': ['commit', 'history', 'blame'],
          'bottom': ['diff'],
        }
        ..['minimized'] = <String>[];
      expect(PaneLayout.jsonHasConsole(old), isFalse);
      final l = PaneLayout.fromJson(old);
      expect(l.panesIn(DockSlot.bottom), [
        DockPane.diff,
        DockPane.console,
        DockPane.terminal,
      ]);
      expect(l.shownPanesIn(DockSlot.bottom), [DockPane.diff]);
    });

    test('an open console round-trips', () {
      final l = PaneLayout.defaults().selectPane(DockPane.console);
      expect(PaneLayout.jsonHasConsole(l.toJson()), isTrue);
      expect(PaneLayout.fromJson(l.toJson()), l);
    });
  });

  group('terminal pane', () {
    test('joins an open bottom dock minimized', () {
      final old = PaneLayout.defaults().selectPane(DockPane.console).toJson()
        ..['docks'] = {
          'left': ['project', 'refs'],
          'right': ['diff', 'commit', 'history', 'blame'],
          'bottom': ['console'],
        }
        ..['minimized'] = <String>[];
      final l = PaneLayout.fromJson(old);
      expect(l.shownPanesIn(DockSlot.bottom), [DockPane.console]);
      expect(l.minimizedPanesIn(DockSlot.bottom), [DockPane.terminal]);
    });

    test('is left out where it is not available', () {
      final before = PaneLayout.unavailablePanes;
      addTearDown(() => PaneLayout.unavailablePanes = before);
      final saved = PaneLayout.defaults().selectPane(DockPane.terminal);
      PaneLayout.unavailablePanes = const {DockPane.terminal};
      for (final l in [
        PaneLayout.defaults(),
        PaneLayout.fromJson(saved.toJson()),
      ]) {
        expect(l.panesIn(DockSlot.bottom), [DockPane.console]);
        expect(l.activePaneIn(DockSlot.bottom), isNull);
        expect(l.isCollapsed(DockSlot.bottom), isTrue);
      }
    });
  });
}
