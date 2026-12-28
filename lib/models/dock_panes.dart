import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:smart_vcs_kit/smart_vcs_kit.dart';

/// Dockable workspace panes. The center area (file table / log graph) is fixed.
enum DockPane implements DockPaneInfo {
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

  @override
  final String label;
  @override
  final IconData icon;
  @override
  final String tooltip;
}

const _leftPanes = [DockPane.project, DockPane.refs];
const _rightPanes = [
  DockPane.diff,
  DockPane.commit,
  DockPane.history,
  DockPane.blame,
];

/// This app's panes and their default arrangement.
final DockPaneSet<DockPane> gitPanes = DockPaneSet(
  values: DockPane.values,
  defaultDocks: const {
    DockSlot.left: _leftPanes,
    DockSlot.right: _rightPanes,
    DockSlot.bottom: [DockPane.console, DockPane.terminal],
  },
  defaultActive: const {
    DockSlot.left: DockPane.project,
    DockSlot.right: DockPane.diff,
  },
  defaultMinimized: const {DockPane.console, DockPane.terminal},
  // The terminal has only been verified on Linux so far; elsewhere the
  // external terminal action remains.
  unavailable: Platform.isLinux ? const {} : const {DockPane.terminal},
  // Diff, commit, history and blame used to be one pane.
  replaced: const {'inspector': _rightPanes},
);

/// Migrates legacy `leftPaneVisible`, `inspectorPaneVisible`, and
/// `leftPaneMode` prefs into a [PaneLayout].
PaneLayout<DockPane> paneLayoutFromLegacyPrefs({
  required bool leftPaneVisible,
  required bool inspectorPaneVisible,
  required String leftPaneMode,
  double? leftPaneWidth,
  double? rightPaneWidth,
}) => PaneLayout(
  paneSet: gitPanes,
  docks: gitPanes.defaultDocks,
  activePanes: {
    DockSlot.left: leftPaneMode == 'refs' ? DockPane.refs : DockPane.project,
    DockSlot.right: DockPane.diff,
  },
  dockSizes: {
    DockSlot.left: ?leftPaneWidth,
    DockSlot.right: ?rightPaneWidth,
  },
  minimized: {
    ...gitPanes.defaultMinimized,
    if (!leftPaneVisible) ..._leftPanes,
    if (!inspectorPaneVisible) ..._rightPanes,
  },
);
