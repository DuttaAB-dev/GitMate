import 'package:material_ui/material_ui.dart';

/// Buttons that can be shown on the main toolbar, in display order (D6).
///
/// Settings is not a toolbar button: it lives at the trailing edge of the
/// title bar so it stays reachable when the toolbar is hidden.
enum ToolbarItem {
  openRepository('Open Repo', 'Open Repository', Icons.folder_open_outlined),
  clone('Clone', 'Clone Repository', Icons.cloud_download_outlined),
  refresh('Refresh', 'Refresh', Icons.refresh),
  fetch('Fetch', 'Fetch', Icons.sync_outlined),
  pull('Pull', 'Pull', Icons.download_outlined),
  push('Push', 'Push', Icons.upload_outlined),
  commit('Commit', 'Commit', Icons.publish_outlined),
  stageAll('Stage All', 'Stage All', Icons.add_box_outlined),
  discard('Discard', 'Discard Selected', Icons.undo),
  branch('Branch', 'Switch Branch', Icons.alt_route_outlined),
  merge('Merge', 'Merge', Icons.merge_outlined),
  rebase('Rebase', 'Rebase', Icons.rebase_edit),
  stash('Stash', 'Stash', Icons.inventory_2_outlined),
  graph('Graph', 'Log / Graph', Icons.account_tree_outlined),
  terminal('Terminal', 'Open in Terminal', Icons.terminal_outlined);

  const ToolbarItem(this.label, this.menuLabel, this.icon);

  /// Short caption shown under the icon.
  final String label;

  /// Longer name used in the "customize toolbar" menus.
  final String menuLabel;
  final IconData icon;

  /// Index of the group the item belongs to; a divider separates groups.
  int get group => switch (this) {
    openRepository || clone => 0,
    refresh || fetch || pull || push || commit || stageAll || discard => 1,
    branch || merge || rebase || stash || graph => 2,
    terminal => 3,
  };

  static ToolbarItem? tryParse(String name) {
    for (final v in values) {
      if (v.name == name) return v;
    }
    return null;
  }
}

enum ToolbarStyle {
  iconsAndLabels('Icons and Labels'),
  iconsOnly('Icons Only');

  const ToolbarStyle(this.label);
  final String label;
}

/// Where the toolbar buttons are shown.
enum ToolbarPlacement {
  /// A row of its own below the menu bar (optionally with captions).
  ownRow('Own Row Below Menu Bar'),

  /// Compact icon buttons on the menu bar row, after the menus. Saves a row
  /// of vertical space; buttons that don't fit collapse into an overflow
  /// menu.
  menuBar('In the Menu Bar');

  const ToolbarPlacement(this.label);
  final String label;

  static ToolbarPlacement parse(String? name) =>
      name == menuBar.name ? menuBar : ownRow;
}
