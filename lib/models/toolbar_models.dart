import 'package:material_ui/material_ui.dart';

enum ToolbarStyle { iconAndLabel, iconOnly }

enum ToolbarPlacement { ownRow, menuBar }

/// Toolbar actions matching design spec D6.
enum ToolbarItem {
  openRepository(0, Icons.folder_open_outlined, 'Open', 'Open Repository'),
  clone(0, Icons.download_outlined, 'Clone', 'Clone Repository'),
  refresh(1, Icons.refresh_outlined, 'Refresh', 'Refresh'),
  fetch(1, Icons.sync_outlined, 'Fetch', 'Fetch'),
  pull(1, Icons.arrow_downward_outlined, 'Pull', 'Pull'),
  push(1, Icons.arrow_upward_outlined, 'Push', 'Push'),
  commit(1, Icons.check_circle_outline, 'Commit', 'Commit'),
  stageAll(1, Icons.add_box_outlined, 'Stage All', 'Stage All'),
  discard(1, Icons.undo_outlined, 'Discard', 'Discard'),
  branch(2, Icons.alt_route_outlined, 'Branch', 'Switch Branch'),
  merge(2, Icons.merge_outlined, 'Merge', 'Merge'),
  rebase(2, Icons.call_split_outlined, 'Rebase', 'Rebase'),
  stash(2, Icons.inventory_2_outlined, 'Stash', 'Stash'),
  graph(2, Icons.account_tree_outlined, 'Graph', 'Log / Graph'),
  terminal(3, Icons.terminal_outlined, 'Terminal', 'Open in Terminal');

  const ToolbarItem(this.group, this.icon, this.label, this.menuLabel);

  final int group;
  final IconData icon;
  final String label;
  final String menuLabel;
}
