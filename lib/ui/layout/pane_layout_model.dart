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
/// dock sizes, and collapsed state.
@immutable
class PaneLayout {
  PaneLayout({
    required Map<DockSlot, List<DockPane>> docks,
    required Map<DockSlot, DockPane?> activePanes,
    required Map<DockSlot, double> dockSizes,
    required Map<DockSlot, bool> collapsed,
  }) : docks = {
         for (final slot in DockSlot.values)
           slot: List<DockPane>.unmodifiable(docks[slot] ?? const []),
       },
       activePanes = {
         for (final slot in DockSlot.values)
           slot: _normalizeActive(
             docks[slot] ?? const [],
             activePanes[slot],
           ),
       },
       dockSizes = {
         for (final slot in DockSlot.values)
           slot: clampDockSize(slot, dockSizes[slot] ?? defaultSizeFor(slot)),
       },
       collapsed = {
         for (final slot in DockSlot.values) slot: collapsed[slot] ?? false,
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
      DockSlot.bottom: [],
    },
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
    collapsed: const {
      DockSlot.left: false,
      DockSlot.right: false,
      DockSlot.bottom: false,
    },
  );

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

  static DockPane? _normalizeActive(List<DockPane> panes, DockPane? candidate) {
    if (panes.isEmpty) return null;
    if (candidate != null && panes.contains(candidate)) return candidate;
    return panes.first;
  }

  final Map<DockSlot, List<DockPane>> docks;
  final Map<DockSlot, DockPane?> activePanes;
  final Map<DockSlot, double> dockSizes;
  final Map<DockSlot, bool> collapsed;

  List<DockPane> panesIn(DockSlot slot) => docks[slot] ?? const [];

  DockPane? activePaneIn(DockSlot slot) => activePanes[slot];

  double sizeOf(DockSlot slot) => dockSizes[slot] ?? defaultSizeFor(slot);

  bool isCollapsed(DockSlot slot) => collapsed[slot] ?? false;

  DockSlot slotOf(DockPane pane) {
    for (final slot in DockSlot.values) {
      if (panesIn(slot).contains(pane)) return slot;
    }
    return DockSlot.left;
  }

  /// Whether [pane]'s dock is currently expanded (not collapsed).
  bool isDockExpandedFor(DockPane pane) => !isCollapsed(slotOf(pane));

  /// Moves [pane] into [target] dock (optionally at [index]), making it active
  /// and expanding [target].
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
    nextActive[target] = pane;
    if (nextActive[source] == pane) {
      nextActive[source] =
          nextDocks[source]!.isEmpty ? null : nextDocks[source]!.first;
    }

    final nextCollapsed = Map<DockSlot, bool>.from(collapsed);
    nextCollapsed[target] = false;

    return PaneLayout(
      docks: nextDocks,
      activePanes: nextActive,
      dockSizes: dockSizes,
      collapsed: nextCollapsed,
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
      collapsed: collapsed,
    );
  }

  /// Selects [pane] in its dock and expands that dock if collapsed.
  PaneLayout selectPane(DockPane pane) {
    final slot = slotOf(pane);
    final nextActive = Map<DockSlot, DockPane?>.from(activePanes);
    nextActive[slot] = pane;
    final nextCollapsed = Map<DockSlot, bool>.from(collapsed);
    nextCollapsed[slot] = false;
    return PaneLayout(
      docks: docks,
      activePanes: nextActive,
      dockSizes: dockSizes,
      collapsed: nextCollapsed,
    );
  }

  PaneLayout setCollapsed(DockSlot slot, bool value) {
    if (isCollapsed(slot) == value) return this;
    final nextCollapsed = Map<DockSlot, bool>.from(collapsed);
    nextCollapsed[slot] = value;
    return PaneLayout(
      docks: docks,
      activePanes: activePanes,
      dockSizes: dockSizes,
      collapsed: nextCollapsed,
    );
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
      collapsed: collapsed,
    );
  }

  Map<String, dynamic> toJson() => {
    'version': 1,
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
    'collapsed': {
      for (final slot in DockSlot.values) slot.name: isCollapsed(slot),
    },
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

    final activePanes = <DockSlot, DockPane?>{};
    final rawActive = json['activePanes'];
    for (final slot in DockSlot.values) {
      final raw = rawActive is Map ? rawActive[slot.name] : null;
      final candidate = raw == 'inspector' ? DockPane.diff : parsePane(raw);
      activePanes[slot] = _normalizeActive(docks[slot]!, candidate);
    }

    final dockSizes = <DockSlot, double>{};
    final rawSizes = json['dockSizes'];
    for (final slot in DockSlot.values) {
      final v = rawSizes is Map ? rawSizes[slot.name] : null;
      dockSizes[slot] = v is num ? v.toDouble() : defaultSizeFor(slot);
    }

    final collapsed = <DockSlot, bool>{};
    final rawCollapsed = json['collapsed'];
    for (final slot in DockSlot.values) {
      final v = rawCollapsed is Map ? rawCollapsed[slot.name] : null;
      collapsed[slot] = v is bool ? v : false;
    }

    return PaneLayout(
      docks: docks,
      activePanes: activePanes,
      dockSizes: dockSizes,
      collapsed: collapsed,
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
        DockSlot.bottom: [],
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
      collapsed: {
        DockSlot.left: !leftPaneVisible,
        DockSlot.right: !inspectorPaneVisible,
        DockSlot.bottom: false,
      },
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! PaneLayout) return false;
    for (final slot in DockSlot.values) {
      if (!listEquals(panesIn(slot), other.panesIn(slot))) return false;
      if (activePaneIn(slot) != other.activePaneIn(slot)) return false;
      if (sizeOf(slot) != other.sizeOf(slot)) return false;
      if (isCollapsed(slot) != other.isCollapsed(slot)) return false;
    }
    return true;
  }

  @override
  int get hashCode => Object.hashAll([
    for (final slot in DockSlot.values)
      Object.hash(
        Object.hashAll(panesIn(slot)),
        activePaneIn(slot),
        sizeOf(slot),
        isCollapsed(slot),
      ),
  ]);
}
