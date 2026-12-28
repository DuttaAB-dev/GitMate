import 'package:material_ui/material_ui.dart';
import 'package:smart_vcs_kit/smart_vcs_kit.dart';

import '../../state/git_controller.dart';
import 'app_menu_bar.dart';
import 'branch_chip.dart';
import 'hosting_status_chip.dart';
import 'top_toolbar.dart';

/// The kit's title bar with this app's menus, toolbar and branch.
class WindowTitleBar extends StatelessWidget {
  const WindowTitleBar({
    super.key,
    required this.controller,
    required this.windowService,
    required this.menuActions,
    required this.toolbarActions,
    required this.onSettings,
  });

  final GitController controller;
  final WindowControlService windowService;
  final AppMenuActions menuActions;
  final ToolbarActions toolbarActions;
  final VoidCallback onSettings;

  @override
  Widget build(BuildContext context) {
    final tab = controller.activeTab;
    return AppTitleBar(
      windowService: windowService,
      appName: 'Smart Git Client',
      title:
          tab?.displayName ??
          controller.activeEditor?.displayName ??
          controller.activeDiffTab?.title,
      menuBuilder: (context, {required compact}) => AppMenuBar(
        controller: controller,
        windowService: windowService,
        actions: menuActions,
        compact: compact,
      ),
      menuBarPlacement: controller.menuBarPlacement,
      controlsPosition: controller.windowControlsPosition,
      useMacOsGlobalMenuBar: controller.useMacOsGlobalMenuBar,
      toolbarEntries: controller.toolbarInMenuBar
          ? toolbarEntries(context, controller, toolbarActions)
          : null,
      onCustomizeToolbar: (position) =>
          showToolbarCustomizeMenu(context, controller, position),
      chips: [
        if (tab != null && tab.hostingProvider != null)
          HostingStatusChip(controller: controller, tab: tab),
        // With the toolbar row gone (hidden, or folded into the menu bar),
        // the branch chip moves to the title bar.
        if (tab != null && !controller.toolbarOnOwnRow)
          BranchChip(controller: controller, tab: tab),
      ],
      onSettings: onSettings,
    );
  }
}
