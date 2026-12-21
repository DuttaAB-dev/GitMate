import 'package:file_selector/file_selector.dart';
import 'package:material_ui/material_ui.dart';
import 'package:smart_vcs_kit/smart_vcs_kit.dart';

import '../../models/git_models.dart';
import '../../models/toolbar_models.dart';
import '../../state/git_controller.dart';
import '../widgets/command_console_bar.dart';
import '../widgets/directory_tree_pane.dart';
import '../widgets/file_status_table.dart';
import '../widgets/top_toolbar.dart';
import '../widgets/welcome_view.dart';
import '../widgets/window_title_bar.dart';
import '../widgets/workspace_tab_bar.dart';

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key, required this.controller});

  final GitController controller;

  Future<void> _openRepository(BuildContext context) async {
    final dir = await getDirectoryPath(confirmButtonText: 'Open Repository');
    if (dir == null) return;
    final opened = await controller.openFolderOrChildren(dir);
    if (opened == 0 && context.mounted) {
      final shouldInit = await showAppConfirmDialog(
        context,
        title: 'Not a Git repository',
        message: 'No Git repository was found at:\n$dir\n\nInitialize one here?',
        confirmLabel: 'Initialize',
      );
      if (shouldInit) {
        await controller.initRepository(dir);
      }
    }
  }

  Future<void> _initRepository(BuildContext context) async {
    final dir = await getDirectoryPath(confirmButtonText: 'Initialize Here');
    if (dir == null) return;
    await controller.initRepository(dir);
  }

  void _handleToolbarItem(BuildContext context, ToolbarItem item) {
    final tab = controller.activeTab;
    switch (item) {
      case ToolbarItem.openRepository:
        _openRepository(context);
      case ToolbarItem.refresh:
        controller.refreshActive();
      case ToolbarItem.stageAll:
        if (tab != null) controller.stageAll(tab);
      default:
        DesktopUtils.showToast(
          context,
          '${item.menuLabel} will be available in upcoming phases.',
        );
    }
  }

  void _toggleTheme() {
    final next = controller.themeMode == ThemeMode.dark
        ? ThemeMode.light
        : ThemeMode.dark;
    controller.setThemeMode(next);
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final tab = controller.activeTab;
        return Scaffold(
          body: Column(
            children: [
              WindowTitleBar(
                controller: controller,
                onToggleTheme: _toggleTheme,
              ),
              if (controller.toolbarVisible)
                TopToolbar(
                  controller: controller,
                  onItemPressed: (item) => _handleToolbarItem(context, item),
                ),
              WorkspaceTabBar(
                controller: controller,
                onNewTab: controller.showWelcomeTab,
              ),
              Expanded(
                child: tab == null
                    ? WelcomeView(
                        controller: controller,
                        onOpenRepository: () => _openRepository(context),
                        onCloneRepository: () => DesktopUtils.showToast(
                          context,
                          'Clone dialog arrives in Phase 11.',
                        ),
                        onInitRepository: () => _initRepository(context),
                      )
                    : _RepositoryWorkspace(controller: controller, tab: tab),
              ),
              CommandConsoleBar(controller: controller),
            ],
          ),
        );
      },
    );
  }
}

class _RepositoryWorkspace extends StatelessWidget {
  const _RepositoryWorkspace({required this.controller, required this.tab});

  final GitController controller;
  final RepoTabState tab;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Row(
      children: [
        if (controller.leftPaneVisible) ...[
          SizedBox(
            width: controller.leftPaneWidth,
            child: Column(
              children: [
                AppTabStrip(
                  tabs: const [
                    AppTabItem('Files', icon: Icons.folder_outlined),
                    AppTabItem('Refs', icon: Icons.alt_route_outlined),
                  ],
                  selectedIndex: controller.leftPaneMode.index,
                  onSelected: (i) =>
                      controller.setLeftPaneMode(LeftPaneMode.values[i]),
                ),
                Expanded(
                  child: controller.leftPaneMode == LeftPaneMode.files
                      ? DirectoryTreePane(controller: controller, tab: tab)
                      : _SimpleRefsList(refs: tab.refs),
                ),
              ],
            ),
          ),
          _PaneSplitter(
            onDrag: (dx) =>
                controller.setLeftPaneWidth(controller.leftPaneWidth + dx),
          ),
        ],
        Expanded(
          child: Column(
            children: [
              if (tab.operationState.isInProgress)
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 6,
                  ),
                  color: const Color(0xFFD29922).withValues(alpha: 0.16),
                  child: Text(
                    '${tab.operationState.label} in progress',
                    style: const TextStyle(fontSize: 12),
                  ),
                ),
              if (tab.lastError != null)
                Padding(
                  padding: const EdgeInsets.all(8),
                  child: AppInlineMessage(tab.lastError!),
                ),
              Expanded(
                child: FileStatusTable(
                  controller: controller,
                  tab: tab,
                  onOpenHistory: (_) =>
                      controller.setInspectorTab(InspectorTab.history),
                  onOpenBlame: (_) =>
                      controller.setInspectorTab(InspectorTab.blame),
                ),
              ),
            ],
          ),
        ),
        if (controller.inspectorPaneVisible) ...[
          _PaneSplitter(
            onDrag: (dx) =>
                controller.setRightPaneWidth(controller.rightPaneWidth - dx),
          ),
          SizedBox(
            width: controller.rightPaneWidth,
            child: Column(
              children: [
                AppTabStrip(
                  tabs: const [
                    AppTabItem('Diff'),
                    AppTabItem('Commit'),
                    AppTabItem('History'),
                    AppTabItem('Blame'),
                  ],
                  selectedIndex: controller.inspectorTab.index,
                  onSelected: (i) =>
                      controller.setInspectorTab(InspectorTab.values[i]),
                ),
                Expanded(
                  child: Center(
                    child: Text(
                      '${controller.inspectorTab.name.toUpperCase()} view (Phase 9)',
                      style: TextStyle(
                        fontSize: 12,
                        color: theme.colorScheme.onSurface.withValues(
                          alpha: 0.6,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

class _PaneSplitter extends StatelessWidget {
  const _PaneSplitter({required this.onDrag});

  final ValueChanged<double> onDrag;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return MouseRegion(
      cursor: SystemMouseCursors.resizeLeftRight,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onHorizontalDragUpdate: (details) => onDrag(details.delta.dx),
        child: Container(
          width: 4,
          color: theme.dividerColor.withValues(alpha: 0.6),
        ),
      ),
    );
  }
}

class _SimpleRefsList extends StatelessWidget {
  const _SimpleRefsList({required this.refs});

  final List<GitRef> refs;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ListView.builder(
      itemCount: refs.length,
      itemBuilder: (context, i) {
        final r = refs[i];
        return ListTile(
          dense: true,
          leading: Icon(
            r.kind == GitRefKind.tag
                ? Icons.local_offer_outlined
                : Icons.alt_route_outlined,
            size: 14,
            color: r.isHead ? theme.colorScheme.primary : null,
          ),
          title: Text(
            r.shortName,
            style: TextStyle(
              fontWeight: r.isHead ? FontWeight.w600 : FontWeight.normal,
            ),
          ),
        );
      },
    );
  }
}
