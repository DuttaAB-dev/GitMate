import 'package:material_ui/material_ui.dart';
import 'package:smart_vcs_kit/smart_vcs_kit.dart';

import '../../state/git_controller.dart';

/// The open tabs: repositories, editors, diffs, and "New Tab" start pages.
class WorkspaceTabBar extends StatelessWidget {
  const WorkspaceTabBar({
    super.key,
    required this.controller,
    this.newTabShortcutLabel = 'Ctrl+T',
  });

  final GitController controller;
  final String newTabShortcutLabel;

  WorkspaceTabInfo _tab(int index) {
    final repo = controller.repoTabAt(index);
    final editor = controller.editorAt(index);
    final diff = controller.diffTabAt(index);
    return WorkspaceTabInfo(
      key: controller.tabKey(index),
      title: controller.tabTitle(index),
      tooltip: controller.tabTooltip(index) ?? 'Start page',
      icon: editor != null
          ? Icons.edit_note
          : diff != null
          ? Icons.difference_outlined
          : repo == null
          ? Icons.home_outlined
          : Icons.folder_special_outlined,
      dirtyCount: repo == null
          ? 0
          : repo.files.where((f) => !f.isIgnored).length,
      unsaved: editor?.isDirty ?? false,
      isBusy: repo?.isBusy ?? false,
      path: repo?.repoRoot ?? editor?.fullPath,
    );
  }

  @override
  Widget build(BuildContext context) => WorkspaceTabStrip(
    tabs: [for (var i = 0; i < controller.entries.length; i++) _tab(i)],
    activeIndex: controller.activeTabIndex,
    onSelect: controller.setActiveTab,
    onClose: controller.closeTab,
    onCloseOthers: controller.closeOtherTabs,
    onCloseToRight: controller.closeTabsToRight,
    onMove: controller.moveTab,
    onNewTab: controller.openNewTab,
    newTabShortcutLabel: newTabShortcutLabel,
  );
}
