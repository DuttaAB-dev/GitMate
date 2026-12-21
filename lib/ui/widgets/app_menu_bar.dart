import 'package:material_ui/material_ui.dart';
import 'package:smart_vcs_kit/smart_vcs_kit.dart';

import '../../models/git_models.dart';
import '../../models/shortcut_models.dart';
import '../../models/toolbar_models.dart';
import '../../state/git_controller.dart';

/// Bundle of UI callbacks invoked by the desktop menu bar and action search.
class AppMenuActions {
  const AppMenuActions({
    required this.onOpenRepository,
    required this.onOpenRecentRepository,
    required this.onClone,
    required this.onInitRepository,
    required this.onOpenReviewPatch,
    required this.onCloseActiveTab,
    required this.onSettings,
    required this.onQuit,
    required this.onCopySelectedPaths,
    required this.onCopyRepoPath,
    required this.onRevealInFileManager,
    required this.onFetch,
    required this.onPull,
    required this.onPush,
    required this.onCommit,
    required this.onStageAll,
    required this.onUnstageAll,
    required this.onStageSelected,
    required this.onUnstageSelected,
    required this.onDiscardSelected,
    required this.onStash,
    required this.onSwitchBranch,
    required this.onNewBranch,
    required this.onMerge,
    required this.onRebase,
    required this.onToggleGraph,
    required this.onExportForReview,
    required this.onOpenInTerminal,
    required this.onShowShortcuts,
    required this.onShowAbout,
    required this.onSearchActions,
    this.onFetchAll,
    this.onFetchPrune,
    this.onFetchOptions,
    this.onPullRebase,
    this.onPullFfOnly,
    this.onPullOptions,
    this.onPushForceWithLease,
    this.onPushTags,
    this.onPushOptions,
    this.onManageRemotes,
    this.onStashPop,
    this.onClean,
    this.onResolveConflicts,
    this.onInteractiveRebase,
    this.onCherryPick,
    this.onRevert,
    this.onTags,
    this.onBisect,
    this.onOperationContinue,
    this.onOperationSkip,
    this.onOperationAbort,
    this.onWorktrees,
    this.onSubmodulesUpdate,
    this.onSubmodulesInit,
    this.onSubmodulesSync,
    this.onPatchTools,
    this.onArchive,
    this.onGrep,
    this.onLfs,
    this.onSparseCheckout,
    this.onRepoSettings,
    this.onEditGitignore,
    this.onMergeToolConfig,
    this.onPullRequests,
    this.onCreatePullRequest,
    this.onHostingIssues,
    this.onOpenRepoInBrowser,
    this.onHostingAccount,
  });

  final VoidCallback onOpenRepository;
  final ValueChanged<String> onOpenRecentRepository;
  final VoidCallback onClone;
  final VoidCallback onInitRepository;
  final VoidCallback onOpenReviewPatch;
  final VoidCallback onCloseActiveTab;
  final VoidCallback onSettings;
  final VoidCallback onQuit;
  final VoidCallback onCopySelectedPaths;
  final VoidCallback onCopyRepoPath;
  final VoidCallback onRevealInFileManager;
  final VoidCallback onFetch;
  final VoidCallback onPull;
  final VoidCallback onPush;
  final VoidCallback onCommit;
  final VoidCallback onStageAll;
  final VoidCallback onUnstageAll;
  final VoidCallback onStageSelected;
  final VoidCallback onUnstageSelected;
  final VoidCallback onDiscardSelected;
  final VoidCallback onStash;
  final VoidCallback onSwitchBranch;
  final VoidCallback onNewBranch;
  final VoidCallback onMerge;
  final VoidCallback onRebase;
  final VoidCallback onToggleGraph;
  final VoidCallback onExportForReview;
  final VoidCallback onOpenInTerminal;
  final VoidCallback onShowShortcuts;
  final VoidCallback onShowAbout;
  final VoidCallback onSearchActions;
  final VoidCallback? onFetchAll;
  final VoidCallback? onFetchPrune;
  final VoidCallback? onFetchOptions;
  final VoidCallback? onPullRebase;
  final VoidCallback? onPullFfOnly;
  final VoidCallback? onPullOptions;
  final VoidCallback? onPushForceWithLease;
  final VoidCallback? onPushTags;
  final VoidCallback? onPushOptions;
  final VoidCallback? onManageRemotes;
  final VoidCallback? onStashPop;
  final VoidCallback? onClean;
  final VoidCallback? onResolveConflicts;
  final VoidCallback? onInteractiveRebase;
  final VoidCallback? onCherryPick;
  final VoidCallback? onRevert;
  final VoidCallback? onTags;
  final VoidCallback? onBisect;
  final VoidCallback? onOperationContinue;
  final VoidCallback? onOperationSkip;
  final VoidCallback? onOperationAbort;
  final VoidCallback? onWorktrees;
  final VoidCallback? onSubmodulesUpdate;
  final VoidCallback? onSubmodulesInit;
  final VoidCallback? onSubmodulesSync;
  final VoidCallback? onPatchTools;
  final VoidCallback? onArchive;
  final VoidCallback? onGrep;
  final VoidCallback? onLfs;
  final VoidCallback? onSparseCheckout;
  final VoidCallback? onRepoSettings;
  final VoidCallback? onEditGitignore;
  final VoidCallback? onMergeToolConfig;
  final VoidCallback? onPullRequests;
  final VoidCallback? onCreatePullRequest;
  final VoidCallback? onHostingIssues;
  final VoidCallback? onOpenRepoInBrowser;
  final VoidCallback? onHostingAccount;
}

sealed class AppMenuEntry {
  const AppMenuEntry();
}

class AppMenuCommand extends AppMenuEntry {
  const AppMenuCommand({
    required this.label,
    this.icon,
    this.shortcut,
    this.onPressed,
    this.checked,
    this.searchable = true,
    this.description,
  });

  final String label;
  final IconData? icon;
  final String? shortcut;
  final VoidCallback? onPressed;
  final bool? checked;
  final String? description;
  final bool searchable;
}

class AppSubmenu extends AppMenuEntry {
  const AppSubmenu({
    required this.label,
    this.icon,
    required this.children,
    this.description,
  });

  final String label;
  final IconData? icon;
  final String? description;
  final List<AppMenuEntry> children;
}

class AppMenuSeparator extends AppMenuEntry {
  const AppMenuSeparator();
}

class AppMenuSearchItem {
  const AppMenuSearchItem({required this.path, required this.command});
  final List<String> path;
  final AppMenuCommand command;
}

List<AppMenuSearchItem> flattenAppMenu(List<AppSubmenu> menus) {
  final out = <AppMenuSearchItem>[];
  void visit(List<AppMenuEntry> entries, List<String> path) {
    for (final e in entries) {
      switch (e) {
        case AppMenuCommand() when e.searchable:
          out.add(AppMenuSearchItem(path: path, command: e));
        case AppSubmenu():
          visit(e.children, [...path, e.label]);
        default:
          break;
      }
    }
  }

  for (final m in menus) {
    visit(m.children, [m.label]);
  }
  return out;
}

/// Builds the full D6 Git menu model for the current controller state.
List<AppSubmenu> buildAppMenuModel({
  required GitController controller,
  required WindowControlService windowService,
  required AppMenuActions actions,
}) {
  final tab = controller.activeTab;
  final editor = controller.activeEditor;
  final isMacOs =
      windowService.capabilities.platform == DesktopHostPlatform.macos;
  final ready = tab != null && !tab.isBusy;
  final hasSel = tab != null && tab.selectedPaths.isNotEmpty;
  final hasMultiTabs = controller.entries.length > 1;
  final shortcuts = controller.shortcuts;
  String? keys(AppShortcutAction a) => shortcuts.labelOf(a, isMacOs: isMacOs);

  return [
    AppSubmenu(
      label: 'File',
      children: [
        AppMenuCommand(
          label: 'New Tab',
          icon: Icons.add,
          shortcut: keys(AppShortcutAction.newTab),
          onPressed: controller.openNewTab,
          description: 'Open a new start page tab',
        ),
        AppMenuCommand(
          label: 'Open Repository…',
          icon: Icons.folder_open_outlined,
          shortcut: keys(AppShortcutAction.openRepository),
          onPressed: actions.onOpenRepository,
          description: 'Open a local Git repository folder',
        ),
        AppSubmenu(
          label: 'Open Recent',
          icon: Icons.history,
          children: controller.recentRepositories.isEmpty
              ? const [
                  AppMenuCommand(
                    label: '(No recent repositories)',
                    searchable: false,
                  ),
                ]
              : [
                  for (final r in controller.recentRepositories)
                    AppMenuCommand(
                      label: r.name,
                      description: r.path,
                      searchable: false,
                      onPressed: () => actions.onOpenRecentRepository(r.path),
                    ),
                ],
        ),
        AppMenuCommand(
          label: 'Clone Repository…',
          icon: Icons.cloud_download_outlined,
          shortcut: keys(AppShortcutAction.clone),
          onPressed: actions.onClone,
          description: 'Clone a remote Git repository',
        ),
        AppMenuCommand(
          label: 'Init Repository…',
          icon: Icons.create_new_folder_outlined,
          shortcut: keys(AppShortcutAction.initRepository),
          onPressed: actions.onInitRepository,
          description: 'Initialize a new local Git repository',
        ),
        AppMenuCommand(
          label: 'Open Review Patch…',
          icon: Icons.rate_review_outlined,
          shortcut: keys(AppShortcutAction.openReviewPatch),
          onPressed: actions.onOpenReviewPatch,
          description: 'Inspect a .patch or .diff file read-only',
        ),
        const AppMenuSeparator(),
        AppMenuCommand(
          label: 'Close Active Tab',
          icon: Icons.close,
          shortcut: keys(AppShortcutAction.closeTab),
          onPressed: controller.entries.isNotEmpty
              ? actions.onCloseActiveTab
              : null,
        ),
        const AppMenuSeparator(),
        AppMenuCommand(
          label: 'Settings…',
          icon: Icons.settings_outlined,
          shortcut: keys(AppShortcutAction.settings),
          onPressed: actions.onSettings,
        ),
        const AppMenuSeparator(),
        AppMenuCommand(
          label: isMacOs ? 'Quit' : 'Exit',
          icon: Icons.exit_to_app,
          shortcut: keys(AppShortcutAction.quit),
          onPressed: actions.onQuit,
        ),
      ],
    ),
    AppSubmenu(
      label: 'Edit',
      children: [
        AppMenuCommand(
          label: 'Select All Files',
          shortcut: keys(AppShortcutAction.selectAll),
          onPressed: tab != null ? () => controller.selectAllFiles(tab) : null,
        ),
        AppMenuCommand(
          label: 'Clear Selection',
          shortcut: keys(AppShortcutAction.clearSelection),
          onPressed: hasSel ? () => controller.clearSelection(tab) : null,
        ),
        const AppMenuSeparator(),
        AppMenuCommand(
          label: 'Stage All',
          onPressed: ready ? actions.onStageAll : null,
        ),
        AppMenuCommand(
          label: 'Unstage All',
          onPressed: ready ? actions.onUnstageAll : null,
        ),
        const AppMenuSeparator(),
        AppMenuCommand(
          label: 'Copy Selected Path(s)',
          icon: Icons.copy,
          shortcut: keys(AppShortcutAction.copySelectedPaths),
          onPressed: hasSel ? actions.onCopySelectedPaths : null,
        ),
        AppMenuCommand(
          label: 'Copy Repository Path',
          onPressed: tab != null ? actions.onCopyRepoPath : null,
        ),
        AppMenuCommand(
          label: 'Reveal in File Manager',
          icon: Icons.folder_open_outlined,
          onPressed: tab != null ? actions.onRevealInFileManager : null,
        ),
      ],
    ),
    AppSubmenu(
      label: 'View',
      children: [
        AppSubmenu(
          label: 'Appearance',
          icon: Icons.palette_outlined,
          children: [
            for (final mode in ThemeMode.values)
              AppMenuCommand(
                label: 'Theme: ${mode.name}',
                checked: controller.themeMode == mode,
                onPressed: () => controller.setThemeMode(mode),
              ),
            const AppMenuSeparator(),
            for (final placement in MenuBarPlacement.values)
              AppMenuCommand(
                label: placement == MenuBarPlacement.insideTitleBar
                    ? 'Menus Inside Title Bar'
                    : 'Menus Below Title Bar',
                checked: controller.menuBarPlacement == placement,
                onPressed: () => controller.setMenuBarPlacement(placement),
              ),
          ],
        ),
        AppSubmenu(
          label: 'Toolbar',
          children: [
            AppMenuCommand(
              label: 'Show Toolbar',
              checked: controller.toolbarVisible,
              onPressed: () =>
                  controller.setToolbarVisible(!controller.toolbarVisible),
            ),
            for (final placement in ToolbarPlacement.values)
              AppMenuCommand(
                label: placement.label,
                checked: controller.toolbarPlacement == placement,
                onPressed: () => controller.setToolbarPlacement(placement),
              ),
            const AppMenuSeparator(),
            for (final style in ToolbarStyle.values)
              AppMenuCommand(
                label: style.label,
                checked: controller.toolbarStyle == style,
                onPressed: () => controller.setToolbarStyle(style),
              ),
            const AppMenuSeparator(),
            for (final item in ToolbarItem.values)
              AppMenuCommand(
                label: item.menuLabel,
                checked: controller.isToolbarItemVisible(item),
                searchable: false,
                onPressed: () => controller.toggleToolbarItem(item),
              ),
            const AppMenuSeparator(),
            AppMenuCommand(
              label: 'Reset Toolbar',
              onPressed: controller.resetToolbar,
            ),
          ],
        ),
        const AppMenuSeparator(),
        AppMenuCommand(
          label: 'Project Pane',
          shortcut: keys(AppShortcutAction.toggleDirectoriesPane),
          checked: controller.leftPaneVisible,
          onPressed: controller.toggleLeftPane,
        ),
        AppMenuCommand(
          label: 'Inspector Pane',
          shortcut: keys(AppShortcutAction.toggleInspectorPane),
          checked: controller.inspectorPaneVisible,
          onPressed: controller.toggleInspectorPane,
        ),
        AppMenuCommand(
          label: 'Left Pane: Files',
          checked: controller.leftPaneMode == LeftPaneMode.files,
          onPressed: () => controller.setLeftPaneMode(LeftPaneMode.files),
        ),
        AppMenuCommand(
          label: 'Left Pane: Refs',
          checked: controller.leftPaneMode == LeftPaneMode.refs,
          onPressed: () => controller.setLeftPaneMode(LeftPaneMode.refs),
        ),
        const AppMenuSeparator(),
        AppSubmenu(
          label: 'Diff Layout',
          children: [
            AppMenuCommand(
              label: 'Side-by-Side',
              checked: controller.diffViewMode == DiffViewMode.sideBySide,
              onPressed: () =>
                  controller.setDiffViewMode(DiffViewMode.sideBySide),
            ),
            AppMenuCommand(
              label: 'Unified',
              checked: controller.diffViewMode == DiffViewMode.unified,
              onPressed: () => controller.setDiffViewMode(DiffViewMode.unified),
            ),
          ],
        ),
        AppSubmenu(
          label: 'Inspector Tab',
          children: [
            for (final t in InspectorTab.values)
              AppMenuCommand(
                label: t.name[0].toUpperCase() + t.name.substring(1),
                checked: controller.inspectorTab == t,
                onPressed: () => controller.setInspectorTab(t),
              ),
          ],
        ),
        AppMenuCommand(
          label: 'Show Ignored Files',
          checked: controller.showIgnoredFiles,
          onPressed: () =>
              controller.setShowIgnoredFiles(!controller.showIgnoredFiles),
        ),
        AppMenuCommand(
          label: 'Git Command Console',
          shortcut: keys(AppShortcutAction.toggleConsole),
          checked: controller.consoleExpanded,
          onPressed: controller.toggleConsole,
        ),
        AppMenuCommand(
          label: 'Expand / Restore Diff',
          shortcut: keys(AppShortcutAction.toggleExpandedDiff),
          checked: controller.diffExpanded,
          onPressed: tab != null ? controller.toggleDiffExpanded : null,
        ),
        const AppMenuSeparator(),
        AppMenuCommand(
          label: 'Refresh',
          icon: Icons.refresh,
          shortcut: keys(AppShortcutAction.refresh),
          onPressed: ready ? controller.refreshActive : null,
        ),
      ],
    ),
    AppSubmenu(
      label: 'Repository',
      children: [
        AppSubmenu(
          label: 'Fetch',
          icon: Icons.sync_outlined,
          children: [
            AppMenuCommand(
              label: 'Fetch Default',
              shortcut: keys(AppShortcutAction.fetch),
              onPressed: ready ? actions.onFetch : null,
            ),
            AppMenuCommand(
              label: 'Fetch All Remotes',
              onPressed: ready ? actions.onFetchAll : null,
            ),
            AppMenuCommand(
              label: 'Fetch & Prune',
              onPressed: ready ? actions.onFetchPrune : null,
            ),
            const AppMenuSeparator(),
            AppMenuCommand(
              label: 'Fetch Options…',
              onPressed: ready ? actions.onFetchOptions : null,
            ),
          ],
        ),
        AppSubmenu(
          label: 'Pull',
          icon: Icons.download_outlined,
          children: [
            AppMenuCommand(
              label: 'Pull (Default)',
              shortcut: keys(AppShortcutAction.pull),
              onPressed: ready ? actions.onPull : null,
            ),
            AppMenuCommand(
              label: 'Pull with Rebase',
              onPressed: ready ? actions.onPullRebase : null,
            ),
            AppMenuCommand(
              label: 'Pull Fast-Forward Only',
              onPressed: ready ? actions.onPullFfOnly : null,
            ),
            const AppMenuSeparator(),
            AppMenuCommand(
              label: 'Pull Options…',
              onPressed: ready ? actions.onPullOptions : null,
            ),
          ],
        ),
        AppSubmenu(
          label: 'Push',
          icon: Icons.upload_outlined,
          children: [
            AppMenuCommand(
              label: 'Push (Default)',
              shortcut: keys(AppShortcutAction.push),
              onPressed: ready ? actions.onPush : null,
            ),
            AppMenuCommand(
              label: 'Push Tags',
              onPressed: ready ? actions.onPushTags : null,
            ),
            AppMenuCommand(
              label: 'Force Push with Lease…',
              onPressed: ready ? actions.onPushForceWithLease : null,
            ),
            const AppMenuSeparator(),
            AppMenuCommand(
              label: 'Push Options…',
              onPressed: ready ? actions.onPushOptions : null,
            ),
          ],
        ),
        const AppMenuSeparator(),
        AppMenuCommand(
          label: 'Commit…',
          icon: Icons.publish_outlined,
          shortcut: keys(AppShortcutAction.commit),
          onPressed: ready ? actions.onCommit : null,
        ),
        AppMenuCommand(
          label: 'Stage Selected',
          shortcut: keys(AppShortcutAction.stageSelected),
          onPressed: ready && hasSel ? actions.onStageSelected : null,
        ),
        AppMenuCommand(
          label: 'Unstage Selected',
          shortcut: keys(AppShortcutAction.unstageSelected),
          onPressed: ready && hasSel ? actions.onUnstageSelected : null,
        ),
        AppMenuCommand(
          label: 'Discard Selected…',
          shortcut: keys(AppShortcutAction.discardSelected),
          onPressed: ready && hasSel ? actions.onDiscardSelected : null,
        ),
        const AppMenuSeparator(),
        AppSubmenu(
          label: 'Stash',
          icon: Icons.inventory_2_outlined,
          children: [
            AppMenuCommand(
              label: 'Stash Changes…',
              shortcut: keys(AppShortcutAction.stash),
              onPressed: ready ? actions.onStash : null,
            ),
            AppMenuCommand(
              label: 'Pop Latest Stash',
              onPressed: ready ? actions.onStashPop : null,
            ),
          ],
        ),
        AppMenuCommand(
          label: 'Clean Untracked Files…',
          icon: Icons.cleaning_services_outlined,
          onPressed: ready ? actions.onClean : null,
        ),
        AppMenuCommand(
          label: 'Resolve Conflicts…',
          icon: Icons.call_merge,
          onPressed: ready ? actions.onResolveConflicts : null,
        ),
        const AppMenuSeparator(),
        AppMenuCommand(
          label: 'Search in Repository (grep)…',
          icon: Icons.manage_search,
          onPressed: tab != null ? actions.onGrep : null,
        ),
        AppMenuCommand(
          label: 'Export Changes for Review…',
          icon: Icons.rate_review_outlined,
          shortcut: keys(AppShortcutAction.exportForReview),
          onPressed: ready ? actions.onExportForReview : null,
          description: 'Export a .patch, .html, or .md review package',
        ),
        AppMenuCommand(
          label: 'Patches & Mailbox (am / format-patch)…',
          icon: Icons.description_outlined,
          onPressed: ready ? actions.onPatchTools : null,
        ),
        AppMenuCommand(
          label: 'Archive…',
          icon: Icons.archive_outlined,
          onPressed: tab != null ? actions.onArchive : null,
        ),
        const AppMenuSeparator(),
        AppMenuCommand(
          label: 'Remotes…',
          icon: Icons.cloud_outlined,
          onPressed: tab != null ? actions.onManageRemotes : null,
          description: 'Add, edit, rename, remove, or prune remotes',
        ),
        AppSubmenu(
          label: 'Submodules',
          icon: Icons.extension_outlined,
          children: [
            AppMenuCommand(
              label: 'Init Submodules',
              onPressed: ready ? actions.onSubmodulesInit : null,
            ),
            AppMenuCommand(
              label: 'Update Submodules (Recursive)',
              onPressed: ready ? actions.onSubmodulesUpdate : null,
            ),
            AppMenuCommand(
              label: 'Sync Submodules',
              onPressed: ready ? actions.onSubmodulesSync : null,
            ),
          ],
        ),
        AppMenuCommand(
          label: 'Worktrees…',
          icon: Icons.work_outline,
          onPressed: tab != null ? actions.onWorktrees : null,
        ),
        AppMenuCommand(
          label: 'Git LFS…',
          icon: Icons.storage_outlined,
          onPressed: tab != null ? actions.onLfs : null,
        ),
        AppMenuCommand(
          label: 'Sparse Checkout…',
          icon: Icons.filter_alt_outlined,
          onPressed: ready ? actions.onSparseCheckout : null,
        ),
        const AppMenuSeparator(),
        AppMenuCommand(
          label: 'Repository Settings…',
          icon: Icons.tune,
          onPressed: tab != null ? actions.onRepoSettings : null,
        ),
        AppMenuCommand(
          label: 'Edit .gitignore',
          icon: Icons.edit_note,
          onPressed: tab != null ? actions.onEditGitignore : null,
        ),
        AppMenuCommand(
          label: 'Configure External Merge Tool…',
          icon: Icons.handyman_outlined,
          onPressed: actions.onMergeToolConfig,
        ),
        AppMenuCommand(
          label: 'Open in Terminal',
          icon: Icons.terminal_outlined,
          onPressed: tab != null ? actions.onOpenInTerminal : null,
        ),
      ],
    ),
    AppSubmenu(
      label: 'Branch',
      children: [
        AppMenuCommand(
          label: 'Switch Branch…',
          shortcut: keys(AppShortcutAction.switchBranch),
          onPressed: ready ? actions.onSwitchBranch : null,
        ),
        AppMenuCommand(
          label: 'New Branch…',
          onPressed: ready ? actions.onNewBranch : null,
        ),
        const AppMenuSeparator(),
        AppMenuCommand(
          label: 'Merge…',
          shortcut: keys(AppShortcutAction.merge),
          onPressed: ready ? actions.onMerge : null,
        ),
        AppMenuCommand(
          label: 'Rebase…',
          onPressed: ready ? actions.onRebase : null,
        ),
        AppMenuCommand(
          label: 'Interactive Rebase…',
          onPressed: ready ? actions.onInteractiveRebase : null,
        ),
        AppMenuCommand(
          label: 'Cherry-pick…',
          onPressed: ready ? actions.onCherryPick : null,
        ),
        AppMenuCommand(
          label: 'Revert Commit…',
          onPressed: ready ? actions.onRevert : null,
        ),
        const AppMenuSeparator(),
        AppMenuCommand(
          label: 'Tags…',
          icon: Icons.local_offer_outlined,
          onPressed: tab != null ? actions.onTags : null,
        ),
        AppMenuCommand(
          label: 'Bisect…',
          icon: Icons.biotech_outlined,
          onPressed: ready ? actions.onBisect : null,
        ),
        const AppMenuSeparator(),
        AppMenuCommand(
          label: 'Log / Graph',
          icon: Icons.account_tree_outlined,
          shortcut: keys(AppShortcutAction.graph),
          checked: tab?.showLogView ?? false,
          onPressed: tab != null ? actions.onToggleGraph : null,
        ),
        if (tab != null && tab.operationState.isInProgress) ...[
          const AppMenuSeparator(),
          AppMenuCommand(
            label: 'Continue ${tab.operationState.label}',
            onPressed: ready ? actions.onOperationContinue : null,
          ),
          AppMenuCommand(
            label: 'Skip Current Step',
            onPressed: ready ? actions.onOperationSkip : null,
          ),
          AppMenuCommand(
            label: 'Abort ${tab.operationState.label}',
            onPressed: ready ? actions.onOperationAbort : null,
          ),
        ],
      ],
    ),
    if (tab?.hostingProvider != null)
      AppSubmenu(
        label: 'Hosting',
        children: [
          AppMenuCommand(
            label:
                '${tab!.hostingProvider!.capabilities.changeRequestNoun}s',
            icon: Icons.merge_type,
            checked: tab.showPullRequestsView,
            onPressed: actions.onPullRequests,
          ),
          AppMenuCommand(
            label:
                'Create ${tab.hostingProvider!.capabilities.changeRequestNoun}…',
            icon: Icons.add,
            onPressed: actions.onCreatePullRequest,
          ),
          AppMenuCommand(
            label: 'Issues',
            icon: Icons.bug_report_outlined,
            onPressed: actions.onHostingIssues,
          ),
          const AppMenuSeparator(),
          AppMenuCommand(
            label:
                'Open Repository on ${tab.hostingProvider!.displayName}',
            icon: Icons.open_in_browser,
            onPressed: actions.onOpenRepoInBrowser,
          ),
          AppMenuCommand(
            label: 'Account…',
            icon: Icons.hub_outlined,
            onPressed: actions.onHostingAccount,
          ),
        ],
      ),
    if (editor != null)
      AppSubmenu(
        label: 'Editor',
        children: [
          for (final cmd in EditorCommand.values)
            AppMenuCommand(
              label: cmd.label,
              onPressed: () => editor.runCommand(cmd),
            ),
        ],
      ),
    AppSubmenu(
      label: 'Window',
      children: [
        AppMenuCommand(
          label: 'Next Tab',
          shortcut: keys(AppShortcutAction.nextTab),
          onPressed: hasMultiTabs ? controller.selectNextTab : null,
        ),
        AppMenuCommand(
          label: 'Previous Tab',
          shortcut: keys(AppShortcutAction.previousTab),
          onPressed: hasMultiTabs ? controller.selectPreviousTab : null,
        ),
        AppMenuCommand(
          label: 'Move Tab Left',
          shortcut: keys(AppShortcutAction.moveTabLeft),
          onPressed: controller.activeIndex > 0
              ? () => controller.moveTab(
                  controller.activeIndex,
                  controller.activeIndex - 1,
                )
              : null,
        ),
        AppMenuCommand(
          label: 'Move Tab Right',
          shortcut: keys(AppShortcutAction.moveTabRight),
          onPressed:
              controller.activeIndex >= 0 &&
                  controller.activeIndex < controller.entries.length - 1
              ? () => controller.moveTab(
                  controller.activeIndex,
                  controller.activeIndex + 1,
                )
              : null,
        ),
        AppMenuCommand(
          label: 'Bring Tab to Front',
          onPressed: controller.activeIndex > 0
              ? () => controller.bringTabToFront(controller.activeIndex)
              : null,
        ),
        AppMenuCommand(
          label: 'Send Tab to Back',
          onPressed:
              controller.activeIndex >= 0 &&
                  controller.activeIndex < controller.entries.length - 1
              ? () => controller.sendTabToBack(controller.activeIndex)
              : null,
        ),
      ],
    ),
    AppSubmenu(
      label: 'Help',
      children: [
        AppMenuCommand(
          label: 'Search Actions…',
          icon: Icons.search,
          shortcut: keys(AppShortcutAction.searchActions),
          onPressed: actions.onSearchActions,
          description: 'Search every menu command (Ctrl+Shift+P)',
        ),
        AppMenuCommand(
          label: 'Keyboard Shortcuts',
          icon: Icons.keyboard_outlined,
          shortcut: keys(AppShortcutAction.showShortcuts),
          onPressed: actions.onShowShortcuts,
        ),
        const AppMenuSeparator(),
        AppMenuCommand(
          label: 'About Smart Git Client',
          icon: Icons.info_outline,
          onPressed: actions.onShowAbout,
        ),
      ],
    ),
  ];
}

/// Compact desktop menu bar rendered inside or below [WindowTitleBar].
class AppMenuBar extends StatelessWidget {
  const AppMenuBar({
    super.key,
    required this.controller,
    required this.windowService,
    required this.actions,
    this.compact = true,
  });

  final GitController controller;
  final WindowControlService windowService;
  final AppMenuActions actions;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final menus = buildAppMenuModel(
      controller: controller,
      windowService: windowService,
      actions: actions,
    );

    Widget buildEntry(AppMenuEntry entry) => switch (entry) {
      AppMenuSeparator() => const MenuSeparator(),
      AppSubmenu(:final label, :final icon, :final children) => SubmenuButton(
        leadingIcon: icon == null ? null : Icon(icon),
        menuChildren: [for (final c in children) buildEntry(c)],
        child: Text(label),
      ),
      AppMenuCommand(
        :final label,
        :final icon,
        :final shortcut,
        :final onPressed,
        :final checked,
        :final description,
      ) =>
        MenuItemButton(
          onPressed: onPressed,
          leadingIcon: checked != null
              ? (checked ? const Icon(Icons.check) : const SizedBox(width: 15))
              : (icon == null ? null : Icon(icon)),
          trailingIcon: shortcut == null
              ? null
              : Text(
                  shortcut,
                  style: TextStyle(
                    fontSize: 11,
                    color: Theme.of(context).hintColor,
                  ),
                ),
          child: description == null
              ? Text(label)
              : Tooltip(message: description, child: Text(label)),
        ),
    };

    return MenuBar(
      style: MenuStyle(
        backgroundColor: const WidgetStatePropertyAll(Colors.transparent),
        elevation: const WidgetStatePropertyAll(0),
        padding: WidgetStatePropertyAll(
          EdgeInsets.symmetric(horizontal: compact ? 2 : 4),
        ),
      ),
      children: [
        for (final menu in menus)
          SubmenuButton(
            style: ButtonStyle(
              padding: WidgetStatePropertyAll(
                EdgeInsets.symmetric(horizontal: compact ? 8 : 10, vertical: 0),
              ),
              minimumSize: const WidgetStatePropertyAll(Size(0, 26)),
              maximumSize: const WidgetStatePropertyAll(
                Size(double.infinity, 26),
              ),
            ),
            menuChildren: [for (final c in menu.children) buildEntry(c)],
            child: Text(menu.label, style: const TextStyle(fontSize: 12.5)),
          ),
      ],
    );
  }
}

/// Exposes [GitStatusFilter] helper import usage if referenced later.
typedef GitMenuFilter = GitStatusFilter;
