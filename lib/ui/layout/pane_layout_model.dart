import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

/// Dockable workspace panes. The center area (file table / log graph) is fixed.
enum DockPane {
  project(
    label: 'Project',
    icon: Icons.folder_copy_outlined,
    tooltip: 'Show Project pane',
  ),
  refs(
    label: 'Refs',
    icon: Icons.alt_route_outlined,
    tooltip: 'Show Refs pane',
  ),
  diff(
    label: 'Diff',
    icon: Icons.difference_outlined,
    tooltip: 'Show Diff pane',
  ),
  commit(
    label: 'Commit',
    icon: Icons.publish_outlined,
    tooltip: 'Show Commit pane',
  ),
  history(
    label: 'History',
    icon: Icons.history,
    tooltip: 'Show History pane',
  ),
  blame(
    label: 'Blame',
    icon: Icons.manage_search,
    tooltip: 'Show Blame pane',
  ),
  console(
    label: 'Console',
    icon: Icons.receipt_long_outlined,
    tooltip: 'Show Git command console',
  ),
  terminal(
    label: 'Terminal',
    icon: Icons.terminal,
    tooltip: 'Show terminal',
  );

  const DockPane({
    required this.label,
    required this.icon,
    required this.tooltip,
  });

  final String label;
  final IconData icon;
  final String tooltip;
}

/// Available dock locations around the fixed center area.
enum DockSlot {
  left(label: 'Left'),
  right(label: 'Right'),
  bottom(label: 'Bottom');

  const DockSlot({required this.label});

  final String label;
}

/// Immutable state for dockable pane placement, ordering, active tabs,
/// dock sizes, and minimized state. A dock is collapsed when all of its
/// panes are minimized.
@immutable
class PaneLayout {
  PaneLayout({
    required Map<DockSlot, List<DockPane>> docks,
    required Map<DockSlot, DockPane?> activePanes,
    required Map<DockSlot, double> dockSizes,
    Set<DockPane> minimized = const {},
    Map<DockSlot, bool>? collapsed,
  }) : docks = {
         for (final slot in DockSlot.values)
           slot: List<DockPane>.unmodifiable(
             (docks[slot] ?? const <DockPane>[]).where(isAvailable),
           ),
       },
       minimized = Set<DockPane>.unmodifiable({
         ...minimized,
         if (collapsed != null)
           for (final slot in DockSlot.values)
             if (collapsed[slot] ?? false) ...(docks[slot] ?? const []),
       }),
       activePanes = {
         for (final slot in DockSlot.values)
           slot: _normalizeActive(
             (docks[slot] ?? const <DockPane>[]).where(isAvailable).toList(),
             {
               ...minimized,
               if (collapsed != null)
                 for (final s in DockSlot.values)
                   if (collapsed[s] ?? false) ...(docks[s] ?? const []),
             },
             activePanes[slot],
           ),
       },
       dockSizes = {
         for (final slot in DockSlot.values)
           slot: clampDockSize(slot, dockSizes[slot] ?? defaultSizeFor(slot)),
       };

  factory PaneLayout.defaults() => PaneLayout(
    docks: const {
      DockSlot.left: [DockPane.project, DockPane.refs],
      DockSlot.right: [
        DockPane.diff,
        DockPane.commit,
        DockPane.history,
        DockPane.blame,
      ],
      DockSlot.bottom: [DockPane.console, DockPane.terminal],
    },
    minimized: const {DockPane.console, DockPane.terminal},
    activePanes: const {
      DockSlot.left: DockPane.project,
      DockSlot.right: DockPane.diff,
      DockSlot.bottom: null,
    },
    dockSizes: const {
      DockSlot.left: defaultLeftWidth,
      DockSlot.right: defaultRightWidth,
      DockSlot.bottom: defaultBottomHeight,
    },
  );

  /// Panes left out of every layout. The terminal has only been verified on
  /// Linux so far; elsewhere the external terminal action remains.
  @visibleForTesting
  static Set<DockPane> unavailablePanes = Platform.isLinux
      ? const {}
      : const {DockPane.terminal};

  static bool isAvailable(DockPane pane) => !unavailablePanes.contains(pane);

  static const double defaultLeftWidth = 240;
  static const double defaultRightWidth = 420;
  static const double defaultBottomHeight = 240;

  static double defaultSizeFor(DockSlot slot) => switch (slot) {
    DockSlot.left => defaultLeftWidth,
    DockSlot.right => defaultRightWidth,
    DockSlot.bottom => defaultBottomHeight,
  };

  static double clampDockSize(DockSlot slot, double size) => switch (slot) {
    DockSlot.left => size.clamp(160.0, 420.0),
    DockSlot.right => size.clamp(280.0, 900.0),
    DockSlot.bottom => size.clamp(120.0, 500.0),
  };

  static DockPane? _normalizeActive(
    List<DockPane> panes,
    Set<DockPane> minimized,
    DockPane? candidate,
  ) {
    final shown = panes.where((p) => !minimized.contains(p)).toList();
    if (shown.isEmpty) return null;
    if (candidate != null && shown.contains(candidate)) return candidate;
    return shown.first;
  }

  final Map<DockSlot, List<DockPane>> docks;
  final Map<DockSlot, DockPane?> activePanes;
  final Map<DockSlot, double> dockSizes;
  final Set<DockPane> minimized;

  List<DockPane> panesIn(DockSlot slot) => docks[slot] ?? const [];

  List<DockPane> shownPanesIn(DockSlot slot) =>
      panesIn(slot).where((p) => !minimized.contains(p)).toList();

  List<DockPane> minimizedPanesIn(DockSlot slot) =>
      panesIn(slot).where((p) => minimized.contains(p)).toList();

  /// Whether saved layout [json] already knows about the console pane.
  static bool jsonHasConsole(Object? json) {
    final docks = json is Map ? json['docks'] : null;
    return docks is Map &&
        docks.values.any((v) => v is List && v.contains(DockPane.console.name));
  }

  bool isMinimized(DockPane pane) => minimized.contains(pane);

  DockPane? activePaneIn(DockSlot slot) => activePanes[slot];

  double sizeOf(DockSlot slot) => dockSizes[slot] ?? defaultSizeFor(slot);

  /// A dock is collapsed exactly when all of its panes are minimized.
  bool isCollapsed(DockSlot slot) {
    final panes = panesIn(slot);
    if (panes.isEmpty) return false;
    return panes.every(minimized.contains);
  }

  DockSlot slotOf(DockPane pane) {
    for (final slot in DockSlot.values) {
      if (panesIn(slot).contains(pane)) return slot;
    }
    return DockSlot.left;
  }

  /// Whether [pane]'s dock is currently expanded (not collapsed).
  bool isDockExpandedFor(DockPane pane) => !isCollapsed(slotOf(pane));

  /// Moves [pane] into [target] dock (optionally at [index]). If [pane] is
  /// currently minimized, it stays minimized in [target]; otherwise it becomes
  /// active in [target].
  PaneLayout movePane(DockPane pane, DockSlot target, {int? index}) {
    final nextDocks = {
      for (final slot in DockSlot.values) slot: List<DockPane>.from(panesIn(slot)),
    };
    final source = slotOf(pane);
    final oldIndex = nextDocks[source]!.indexOf(pane);
    nextDocks[source]!.remove(pane);

    final dest = nextDocks[target]!;
    int insertAt;
    if (index == null) {
      insertAt = dest.length;
    } else if (source == target && oldIndex >= 0 && oldIndex < index) {
      insertAt = (index - 1).clamp(0, dest.length);
    } else {
      insertAt = index.clamp(0, dest.length);
    }
    dest.insert(insertAt, pane);

    final nextActive = Map<DockSlot, DockPane?>.from(activePanes);
    if (!minimized.contains(pane)) {
      nextActive[target] = pane;
    }
    if (nextActive[source] == pane) {
      nextActive[source] = null;
    }

    return PaneLayout(
      docks: nextDocks,
      activePanes: nextActive,
      dockSizes: dockSizes,
      minimized: minimized,
    );
  }

  /// Reorders a pane inside [slot].
  PaneLayout reorderPane(DockSlot slot, int oldIndex, int newIndex) {
    final list = List<DockPane>.from(panesIn(slot));
    if (oldIndex < 0 || oldIndex >= list.length) return this;
    final pane = list.removeAt(oldIndex);
    final targetIndex =
        (newIndex > oldIndex ? newIndex - 1 : newIndex).clamp(0, list.length);
    list.insert(targetIndex, pane);

    final nextDocks = {
      for (final s in DockSlot.values) s: s == slot ? list : panesIn(s),
    };
    return PaneLayout(
      docks: nextDocks,
      activePanes: activePanes,
      dockSizes: dockSizes,
      minimized: minimized,
    );
  }

  /// Un-minimizes [pane] (leaving other panes unchanged), selects it in its
  /// dock, and opens that dock.
  PaneLayout selectPane(DockPane pane) {
    final slot = slotOf(pane);
    final nextActive = Map<DockSlot, DockPane?>.from(activePanes);
    nextActive[slot] = pane;
    final nextMinimized = Set<DockPane>.from(minimized)..remove(pane);
    return PaneLayout(
      docks: docks,
      activePanes: nextActive,
      dockSizes: dockSizes,
      minimized: nextMinimized,
    );
  }

  /// Minimizes [pane] into its dock's side rail. The next shown pane becomes
  /// active; if it was the last shown pane, the dock collapses.
  PaneLayout minimizePane(DockPane pane) {
    if (minimized.contains(pane)) return this;
    final nextMinimized = Set<DockPane>.from(minimized)..add(pane);
    return PaneLayout(
      docks: docks,
      activePanes: activePanes,
      dockSizes: dockSizes,
      minimized: nextMinimized,
    );
  }

  /// Shows only [pane] in its dock: un-minimizes [pane], minimizes every other
  /// pane in that dock, and makes [pane] active.
  PaneLayout showOnlyPane(DockPane pane) {
    final slot = slotOf(pane);
    final nextMinimized = Set<DockPane>.from(minimized);
    for (final p in panesIn(slot)) {
      if (p == pane) {
        nextMinimized.remove(p);
      } else {
        nextMinimized.add(p);
      }
    }
    final nextActive = Map<DockSlot, DockPane?>.from(activePanes);
    nextActive[slot] = pane;
    return PaneLayout(
      docks: docks,
      activePanes: nextActive,
      dockSizes: dockSizes,
      minimized: nextMinimized,
    );
  }

  /// Opens a minimized [pane] from its side rail. If its dock already shows
  /// other panes, [pane] opens beside them as the active tab; if the dock is
  /// collapsed, only [pane] is shown (the rest stay in the rail).
  PaneLayout openFromRail(DockPane pane) {
    final slot = slotOf(pane);
    final dockOpen = shownPanesIn(slot).any((p) => p != pane);
    return dockOpen ? selectPane(pane) : showOnlyPane(pane);
  }

  /// Un-minimizes all panes in [slot], keeping the previous active pane if
  /// possible.
  PaneLayout showAllInDock(DockSlot slot) {
    final panes = panesIn(slot);
    if (panes.every((p) => !minimized.contains(p))) return this;
    final nextMinimized = Set<DockPane>.from(minimized)..removeAll(panes);
    return PaneLayout(
      docks: docks,
      activePanes: activePanes,
      dockSizes: dockSizes,
      minimized: nextMinimized,
    );
  }

  /// Un-minimizes those of [panes] that are in [slot] and selects [active],
  /// or shows every pane of the dock if none of them is there any more.
  PaneLayout showPanesInDock(
    DockSlot slot,
    Iterable<DockPane> panes, {
    DockPane? active,
  }) {
    final wanted = panes.where(panesIn(slot).contains).toSet();
    if (wanted.isEmpty) return showAllInDock(slot);
    return PaneLayout(
      docks: docks,
      activePanes: {...activePanes, slot: active},
      dockSizes: dockSizes,
      minimized: minimized.difference(wanted),
    );
  }

  PaneLayout setCollapsed(DockSlot slot, bool value) {
    if (value) {
      final panes = panesIn(slot);
      if (panes.isEmpty || panes.every(minimized.contains)) return this;
      final nextMinimized = Set<DockPane>.from(minimized)..addAll(panes);
      return PaneLayout(
        docks: docks,
        activePanes: activePanes,
        dockSizes: dockSizes,
        minimized: nextMinimized,
      );
    }
    return showAllInDock(slot);
  }

  PaneLayout setDockSize(DockSlot slot, double size) {
    final clamped = clampDockSize(slot, size);
    if (sizeOf(slot) == clamped) return this;
    final nextSizes = Map<DockSlot, double>.from(dockSizes);
    nextSizes[slot] = clamped;
    return PaneLayout(
      docks: docks,
      activePanes: activePanes,
      dockSizes: nextSizes,
      minimized: minimized,
    );
  }

  Map<String, dynamic> toJson() => {
    'version': 3,
    'docks': {
      for (final slot in DockSlot.values)
        slot.name: [for (final p in panesIn(slot)) p.name],
    },
    'activePanes': {
      for (final slot in DockSlot.values) slot.name: activePaneIn(slot)?.name,
    },
    'dockSizes': {
      for (final slot in DockSlot.values) slot.name: sizeOf(slot),
    },
    'minimized': [
      for (final p in DockPane.values)
        if (minimized.contains(p)) p.name,
    ],
  };

  static PaneLayout fromJson(Object? json) {
    if (json is! Map) return PaneLayout.defaults();
    final defaults = PaneLayout.defaults();

    DockPane? parsePane(Object? raw) {
      if (raw is! String) return null;
      for (final p in DockPane.values) {
        if (p.name == raw) return p;
      }
      return null;
    }

    const legacyInspectorExpansion = [
      DockPane.diff,
      DockPane.commit,
      DockPane.history,
      DockPane.blame,
    ];

    final seen = <DockPane>{};
    final docks = <DockSlot, List<DockPane>>{};
    final rawDocks = json['docks'];
    for (final slot in DockSlot.values) {
      final list = <DockPane>[];
      final rawList = rawDocks is Map ? rawDocks[slot.name] : null;
      if (rawList is List) {
        for (final item in rawList) {
          if (item == 'inspector') {
            for (final expanded in legacyInspectorExpansion) {
              if (seen.add(expanded)) list.add(expanded);
            }
            continue;
          }
          final p = parsePane(item);
          if (p != null && seen.add(p)) {
            list.add(p);
          }
        }
      }
      docks[slot] = list;
    }

    // Ensure every DockPane appears exactly once.
    for (final p in DockPane.values) {
      if (!seen.contains(p)) {
        final defaultSlot = defaults.slotOf(p);
        docks[defaultSlot]!.add(p);
      }
    }

    final minimized = <DockPane>{};
    final rawMinimized = json['minimized'];
    if (rawMinimized is List) {
      for (final item in rawMinimized) {
        final p = parsePane(item);
        if (p != null) minimized.add(p);
      }
    }
    // Layouts saved before these panes existed: start them minimized.
    for (final p in const [DockPane.console, DockPane.terminal]) {
      if (!seen.contains(p)) minimized.add(p);
    }

    // Convert legacy `collapsed` map: a collapsed dock minimizes all its panes.
    final rawCollapsed = json['collapsed'];
    if (rawCollapsed is Map) {
      for (final slot in DockSlot.values) {
        final v = rawCollapsed[slot.name];
        if (v is bool && v) {
          minimized.addAll(docks[slot]!);
        }
      }
    }

    final activePanes = <DockSlot, DockPane?>{};
    final rawActive = json['activePanes'];
    for (final slot in DockSlot.values) {
      final raw = rawActive is Map ? rawActive[slot.name] : null;
      final candidate = raw == 'inspector' ? DockPane.diff : parsePane(raw);
      activePanes[slot] = _normalizeActive(docks[slot]!, minimized, candidate);
    }

    final dockSizes = <DockSlot, double>{};
    final rawSizes = json['dockSizes'];
    for (final slot in DockSlot.values) {
      final v = rawSizes is Map ? rawSizes[slot.name] : null;
      dockSizes[slot] = v is num ? v.toDouble() : defaultSizeFor(slot);
    }

    return PaneLayout(
      docks: docks,
      activePanes: activePanes,
      dockSizes: dockSizes,
      minimized: minimized,
    );
  }

  /// Migrates legacy `leftPaneVisible`, `inspectorPaneVisible`, and
  /// `leftPaneMode` prefs into a [PaneLayout].
  static PaneLayout migrateLegacy({
    required bool leftPaneVisible,
    required bool inspectorPaneVisible,
    required String leftPaneMode,
    double? leftPaneWidth,
    double? rightPaneWidth,
  }) {
    final leftActive =
        leftPaneMode == 'refs' ? DockPane.refs : DockPane.project;
    return PaneLayout(
      docks: const {
        DockSlot.left: [DockPane.project, DockPane.refs],
        DockSlot.right: [
          DockPane.diff,
          DockPane.commit,
          DockPane.history,
          DockPane.blame,
        ],
        DockSlot.bottom: [DockPane.console, DockPane.terminal],
      },
      activePanes: {
        DockSlot.left: leftActive,
        DockSlot.right: DockPane.diff,
        DockSlot.bottom: null,
      },
      dockSizes: {
        DockSlot.left: leftPaneWidth ?? defaultLeftWidth,
        DockSlot.right: rightPaneWidth ?? defaultRightWidth,
        DockSlot.bottom: defaultBottomHeight,
      },
      minimized: {
        DockPane.console,
        DockPane.terminal,
        if (!leftPaneVisible) ...const [DockPane.project, DockPane.refs],
        if (!inspectorPaneVisible) ...const [
          DockPane.diff,
          DockPane.commit,
          DockPane.history,
          DockPane.blame,
        ],
      },
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! PaneLayout) return false;
    if (!setEquals(minimized, other.minimized)) return false;
    for (final slot in DockSlot.values) {
      if (!listEquals(panesIn(slot), other.panesIn(slot))) return false;
      if (activePaneIn(slot) != other.activePaneIn(slot)) return false;
      if (sizeOf(slot) != other.sizeOf(slot)) return false;
    }
    return true;
  }

  @override
  int get hashCode => Object.hash(
    Object.hashAllUnordered(minimized),
    Object.hashAll([
      for (final slot in DockSlot.values)
        Object.hash(
          Object.hashAll(panesIn(slot)),
          activePaneIn(slot),
          sizeOf(slot),
        ),
    ]),
  );
}
