import 'package:file_selector/file_selector.dart';
import 'package:material_ui/material_ui.dart';
import 'package:smart_vcs_kit/smart_vcs_kit.dart';

import '../../models/git_models.dart';
import '../../models/toolbar_models.dart';
import '../../state/git_controller.dart';
import '../../state/repo_tree.dart';
import '../widgets/command_console_bar.dart';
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
    final files = tab.filteredFiles;
    final tree = buildRepoTree(tab.name, tab.files);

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
                      ? _SimpleDirList(
                          root: tree,
                          selectedPath: tab.selectedDirPath,
                          onSelect: (path) {
                            tab.selectedDirPath = path;
                            controller.refreshTab(tab);
                          },
                        )
                      : _SimpleRefsList(refs: tab.refs),
                ),
              ],
            ),
          ),
          VerticalDivider(width: 1, color: theme.dividerColor),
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
                child: files.isEmpty
                    ? Center(
                        child: tab.isRefreshing
                            ? const DelayedSpinner()
                            : Text(
                                'Working tree clean',
                                style: TextStyle(
                                  color: theme.colorScheme.onSurface.withValues(
                                    alpha: 0.6,
                                  ),
                                ),
                              ),
                      )
                    : ListView.builder(
                        itemCount: files.length,
                        itemBuilder: (context, i) {
                          final f = files[i];
                          return ListTile(
                            dense: true,
                            leading: StageCheckbox(
                              value: f.stageState,
                              onChanged: (_) =>
                                  controller.toggleStageFile(tab, f),
                              tooltip: f.statusTooltip,
                            ),
                            title: Text(
                              f.path,
                              style: AppTheme.monoStyle(fontSize: 12),
                            ),
                            trailing: Text(
                              f.xyBadge,
                              style: AppTheme.monoStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w600,
                                color: f.displayKind.badgeColor(
                                  theme.brightness,
                                ),
                              ),
                            ),
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
        if (controller.inspectorPaneVisible) ...[
          VerticalDivider(width: 1, color: theme.dividerColor),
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

class _SimpleDirList extends StatelessWidget {
  const _SimpleDirList({
    required this.root,
    required this.selectedPath,
    required this.onSelect,
  });

  final RepoTreeNode root;
  final String selectedPath;
  final ValueChanged<String> onSelect;

  @override
  Widget build(BuildContext context) {
    final rows = <(RepoTreeNode, int)>[];
    void walk(RepoTreeNode node, int depth) {
      rows.add((node, depth));
      for (final c in node.children) {
        walk(c, depth + 1);
      }
    }

    walk(root, 0);
    return ListView.builder(
      itemCount: rows.length,
      itemBuilder: (context, i) {
        final (node, depth) = rows[i];
        return ListTile(
          dense: true,
          selected: node.relPath == selectedPath,
          contentPadding: EdgeInsets.only(left: 10.0 + depth * 12, right: 8),
          leading: const Icon(Icons.folder_outlined, size: 15),
          title: Text(node.name, overflow: TextOverflow.ellipsis),
          trailing: node.dirtyCount > 0
              ? Text(
                  '${node.dirtyCount}',
                  style: const TextStyle(fontSize: 11),
                )
              : null,
          onTap: () => onSelect(node.relPath),
        );
      },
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
