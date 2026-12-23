import 'package:material_ui/material_ui.dart';
import 'package:smart_vcs_kit/smart_vcs_kit.dart';

import '../../models/shortcut_models.dart';
import '../../models/toolbar_models.dart';
import '../../state/git_controller.dart';

/// Bundle of UI callbacks invoked by the desktop menu bar and global menu bar.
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
    this.onAmendCommit,
    this.onRenameBranch,
    this.onDeleteBranch,
    this.onDiagnostics,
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

  /// Amend the previous commit (Repository → Amend Last Commit…).
  final VoidCallback? onAmendCommit;

  /// Rename a branch (Branch → Rename Branch…).
  final VoidCallback? onRenameBranch;

  /// Delete a branch (Branch → Delete Branch…).
  final VoidCallback? onDeleteBranch;

  /// Open Git binary detection & diagnostics dialog (Help → Git Binary & Diagnostics…).
  final VoidCallback? onDiagnostics;
}

class _MenuStateSnapshot {
  _MenuStateSnapshot.from(
    GitController controller,
    WindowControlService windowService,
  ) : tab = controller.activeTab,
      isMacOs =
          windowService.capabilities.platform == DesktopHostPlatform.macos,
      isMaximized = windowService.capabilities.isMaximized {
    final t = tab;
    hasTab = t != null;
    hasOpenTab = controller.activeEntry != null;
    isBusy = t?.isBusy ?? false;
    hasSelection = t != null && t.selectedPaths.isNotEmpty;
    hasConflicts =
        t != null && t.files.any((f) => f.isConflicted);
    hasMultipleTabs = controller.entries.length > 1;
    shortcuts = controller.shortcuts;
  }

  /// Label of [action]'s first shortcut, for menu items.
  String? keys(AppShortcutAction action) =>
      shortcuts.labelOf(action, isMacOs: isMacOs);

  /// [action]'s first shortcut for the native macOS menu.
  SingleActivator? activator(AppShortcutAction action) {
    final b = shortcuts.of(action);
    return b.isEmpty ? null : b.first.activator(isMacOs: true);
  }

  final RepoTabState? tab;
  final bool isMacOs;
  final bool isMaximized;
  late final bool hasTab;
  late final bool hasOpenTab;
  late final bool isBusy;
  late final bool hasSelection;
  late final bool hasConflicts;
  late final bool hasMultipleTabs;
  late final ShortcutMap shortcuts;
}

/// One entry of the application menu model. The same model drives the
/// in-window [AppMenuBar] and the Help > Search Actions palette.
sealed class AppMenuEntry {
  const AppMenuEntry();
}

/// A menu command. [checked] is non-null for check items; [onPressed] is
/// null when the command is currently unavailable.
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

  /// Short plain-language explanation, shown as a tooltip in the menu and
  /// in action search, for commands whose name alone may be unclear.
  final String? description;

  /// Whether the command is offered by the action search palette.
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

  /// Tooltip explaining what the submenu contains.
  final String? description;
  final List<AppMenuEntry> children;
}

class AppMenuSeparator extends AppMenuEntry {
  const AppMenuSeparator();
}

/// A searchable command together with its location in the menus.
class AppMenuSearchItem {
  const AppMenuSearchItem({required this.path, required this.command});

  /// Menu path, e.g. `['View', 'Toolbar']`.
  final List<String> path;
  final AppMenuCommand command;
}

/// Flattens [menus] into the commands the action search palette offers.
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

/// Builds the application's menus (File, Edit, [Editor], View, Repository,
/// Branch, [Hosting], Window, Help) for the current state.
List<AppSubmenu> buildAppMenuModel({
  required GitController controller,
  required WindowControlService windowService,
  required AppMenuActions actions,
}) {
  final s = _MenuStateSnapshot.from(controller, windowService);
  final recents = controller.recentRepositories;
  final ready = s.hasTab && !s.isBusy;

  AppMenuCommand check(
    String label,
    bool checked,
    VoidCallback? onPressed, {
    String? shortcut,
    String? description,
  }) => AppMenuCommand(
    label: label,
    checked: checked,
    onPressed: onPressed,
    shortcut: shortcut,
    description: description,
  );

  return [
    AppSubmenu(
      label: 'File',
      children: [
        AppMenuCommand(
          label: 'New Tab',
          shortcut: s.keys(AppShortcutAction.newTab),
          description: 'Open a start page in a new tab.',
          icon: Icons.add,
          onPressed: controller.openNewTab,
        ),
        AppMenuCommand(
          label: 'Open Repository…',
          shortcut: s.keys(AppShortcutAction.openRepository),
          description: 'Open an existing Git repository on disk.',
          icon: Icons.folder_open_outlined,
          onPressed: actions.onOpenRepository,
        ),
        AppSubmenu(
          label: 'Open Recent',
          description: 'Re-open a recently used repository.',
          icon: Icons.history,
          children: recents.isEmpty
              ? [
                  const AppMenuCommand(
                    label: '(No recent repositories)',
                    searchable: false,
                  ),
                ]
              : [
                  for (final r in recents)
                    AppMenuCommand(
                      label: r.name,
                      description: r.path,
                      onPressed: () => actions.onOpenRecentRepository(r.path),
                    ),
                ],
        ),
        const AppMenuSeparator(),
        AppMenuCommand(
          label: 'Clone Repository…',
          shortcut: s.keys(AppShortcutAction.clone),
          description: 'Clone a remote Git repository to a local folder.',
          icon: Icons.cloud_download_outlined,
          onPressed: actions.onClone,
        ),
        AppMenuCommand(
          label: 'Init Repository…',
          shortcut: s.keys(AppShortcutAction.initRepository),
          description: 'Initialize a new empty Git repository in a folder.',
          icon: Icons.create_new_folder_outlined,
          onPressed: actions.onInitRepository,
        ),
        AppMenuCommand(
          label: 'Open Review Patch…',
          shortcut: s.keys(AppShortcutAction.openReviewPatch),
          description: 'Open a received .patch file read-only to review it.',
          icon: Icons.description_outlined,
          onPressed: actions.onOpenReviewPatch,
        ),
        const AppMenuSeparator(),
        AppMenuCommand(
          label: 'Close Active Tab',
          shortcut: s.keys(AppShortcutAction.closeTab),
          description: 'Close the currently active repository or file tab.',
          icon: Icons.close,
          onPressed: s.hasOpenTab ? actions.onCloseActiveTab : null,
        ),
        const AppMenuSeparator(),
        AppMenuCommand(
          label: 'Settings…',
          shortcut: s.keys(AppShortcutAction.settings),
          description: 'Configure theme, Git binary, diff, editor, and hosting.',
          icon: Icons.settings_outlined,
          onPressed: actions.onSettings,
        ),
        const AppMenuSeparator(),
        AppMenuCommand(
          label: s.isMacOs ? 'Quit' : 'Exit',
          shortcut: s.keys(AppShortcutAction.quit),
          description: 'Close Smart Git Client.',
          icon: Icons.power_settings_new,
          onPressed: actions.onQuit,
        ),
      ],
    ),
    AppSubmenu(
      label: 'Edit',
      children: [
        AppMenuCommand(
          label: 'Select All Files',
          shortcut: s.keys(AppShortcutAction.selectAll),
          description: 'Select every file currently shown in the changes list.',
          icon: Icons.select_all,
          onPressed:
              ready ? () => controller.selectAllFiles(s.tab!) : null,
        ),
        AppMenuCommand(
          label: 'Clear Selection',
          shortcut: s.keys(AppShortcutAction.clearSelection),
          description: 'Deselect all files in the changes list.',
          onPressed:
              s.hasSelection ? () => controller.clearSelection(s.tab!) : null,
        ),
        const AppMenuSeparator(),
        AppMenuCommand(
          label: 'Stage All',
          description: 'Stage all modified, deleted, and untracked changes.',
          icon: Icons.add_box_outlined,
          onPressed: ready ? actions.onStageAll : null,
        ),
        AppMenuCommand(
          label: 'Unstage All',
          description: 'Remove all staged changes from the index.',
          icon: Icons.indeterminate_check_box_outlined,
          onPressed: ready ? actions.onUnstageAll : null,
        ),
        const AppMenuSeparator(),
        AppMenuCommand(
          label: 'Copy Selected Path(s)',
          shortcut: s.keys(AppShortcutAction.copySelectedPaths),
          description: 'Copy the absolute path(s) of selected files.',
          icon: Icons.content_copy,
          onPressed: s.hasSelection ? actions.onCopySelectedPaths : null,
        ),
        AppMenuCommand(
          label: 'Copy Repository Path',
          description: 'Copy the root folder path of the active repository.',
          onPressed: s.hasTab ? actions.onCopyRepoPath : null,
        ),
        AppMenuCommand(
          label: 'Reveal in File Manager',
          description: 'Open the selected file or repository in your file manager.',
          icon: Icons.folder_outlined,
          onPressed: s.hasTab ? actions.onRevealInFileManager : null,
        ),
      ],
    ),
    if (controller.activeEditor case final editor?)
      buildEditorMenu(editor, isMacOs: s.isMacOs),
    AppSubmenu(
      label: 'View',
      children: [
        AppSubmenu(
          label: 'Appearance',
          description: 'Menu bar, theme, and window button placement.',
          icon: Icons.web_asset_outlined,
          children: [
            for (final mode in ThemeMode.values)
              check(
                'Theme: ${mode.name[0].toUpperCase()}${mode.name.substring(1)}',
                controller.themeMode == mode,
                () => controller.setThemeMode(mode),
                description: switch (mode) {
                  ThemeMode.system => 'Follow the operating system theme.',
                  ThemeMode.light => 'Use the light color palette.',
                  ThemeMode.dark => 'Use the dark color palette.',
                },
              ),
            const AppMenuSeparator(),
            check(
              'Main Menu Inside Title Bar',
              description:
                  'Put the menus inside the title bar to save vertical space.',
              controller.menuBarPlacement == MenuBarPlacement.insideTitleBar,
              () => controller.setMenuBarPlacement(
                MenuBarPlacement.insideTitleBar,
              ),
            ),
            check(
              'Main Menu Below Title Bar',
              description:
                  'Show the menus on their own row below the title bar.',
              controller.menuBarPlacement == MenuBarPlacement.belowTitleBar,
              () => controller.setMenuBarPlacement(
                MenuBarPlacement.belowTitleBar,
              ),
            ),
            const AppMenuSeparator(),
            AppSubmenu(
              label: 'Window Controls Position',
              description:
                  'Which side of the title bar the minimize, maximize and close buttons are on.',
              icon: Icons.tune,
              children: [
                for (final (label, pos) in const [
                  ('Auto (OS / DE Default)', WindowControlsPosition.auto),
                  ('Left', WindowControlsPosition.left),
                  ('Right', WindowControlsPosition.right),
                ])
                  check(
                    label,
                    controller.windowControlsPosition == pos,
                    () => controller.setWindowControlsPosition(pos),
                    description: pos == WindowControlsPosition.auto
                        ? "Follow your desktop's button layout setting."
                        : null,
                  ),
              ],
            ),
            if (s.isMacOs) ...[
              const AppMenuSeparator(),
              check(
                'Use macOS Global Menu Bar',
                description:
                    'Show the menus in the macOS menu bar at the top of the screen instead of in the window.',
                controller.useMacOsGlobalMenuBar,
                () => controller.setUseMacOsGlobalMenuBar(
                  !controller.useMacOsGlobalMenuBar,
                ),
              ),
            ],
          ],
        ),
        AppSubmenu(
          label: 'Toolbar',
          description: 'Show, hide or customize the toolbar.',
          icon: Icons.view_agenda_outlined,
          children: [
            check(
              'Toolbar as Own Row',
              description:
                  'Show the action buttons on a row of their own below the '
                  'menus, optionally with captions.',
              controller.toolbarOnOwnRow,
              () => controller.setToolbarPlacement(ToolbarPlacement.ownRow),
            ),
            check(
              'Toolbar in Menu Bar',
              description:
                  'Show the action buttons as compact icons next to the menus '
                  "to save vertical space. Buttons that don't fit go into a "
                  '» overflow menu.',
              controller.toolbarInMenuBar,
              () => controller.setToolbarPlacement(ToolbarPlacement.menuBar),
            ),
            check(
              'Hide Toolbar',
              description:
                  'Hide the action buttons. Every action stays available in '
                  'the menus; the branch moves to the title bar.',
              !controller.toolbarVisible,
              () => controller.setToolbarVisible(false),
            ),
            const AppMenuSeparator(),
            for (final style in ToolbarStyle.values)
              AppMenuCommand(
                label: style.label,
                checked: controller.toolbarStyle == style,
                onPressed: controller.toolbarOnOwnRow
                    ? () => controller.setToolbarStyle(style)
                    : null,
                description: !controller.toolbarOnOwnRow
                    ? 'Only applies when the toolbar is shown as its own row.'
                    : style == ToolbarStyle.iconsOnly
                    ? 'Compact toolbar without captions; hover a button for '
                          'its name.'
                    : 'Show a caption under each toolbar icon.',
              ),
            const AppMenuSeparator(),
            AppSubmenu(
              label: 'Toolbar Buttons',
              description: 'Choose which buttons appear on the toolbar.',
              icon: Icons.tune,
              children: [
                for (final item in ToolbarItem.values)
                  check(
                    item.menuLabel,
                    controller.isToolbarItemVisible(item),
                    () => controller.setToolbarItemVisible(
                      item,
                      !controller.isToolbarItemVisible(item),
                    ),
                  ),
              ],
            ),
            AppMenuCommand(
              label: 'Reset Toolbar',
              description:
                  'Show the toolbar again with all buttons and labels.',
              icon: Icons.restore,
              onPressed: controller.resetToolbar,
            ),
          ],
        ),
        check(
          'Project Pane',
          shortcut: s.keys(AppShortcutAction.toggleDirectoriesPane),
          description: 'Show or hide the left-hand Files / Refs pane.',
          controller.leftPaneVisible,
          controller.showsDiffOnly ? null : controller.toggleLeftPane,
        ),
        check(
          'Inspector Pane',
          shortcut: s.keys(AppShortcutAction.toggleInspectorPane),
          description:
              'Show or hide the right-hand pane with Diff, Commit, History and Blame.',
          controller.inspectorPaneVisible,
          controller.showsDiffOnly ? null : controller.toggleInspectorPane,
        ),
        check(
          'Left Pane: Files',
          description: 'Show the working tree file list in the left pane.',
          controller.leftPaneMode == LeftPaneMode.files,
          () => controller.setLeftPaneMode(LeftPaneMode.files),
        ),
        check(
          'Left Pane: Refs',
          description: 'Show branches, tags, remotes and stashes in the left pane.',
          controller.leftPaneMode == LeftPaneMode.refs,
          () => controller.setLeftPaneMode(LeftPaneMode.refs),
        ),
        AppMenuCommand(
          label: 'Reset Pane Layout',
          description: 'Restore Project, Refs, and Inspector panes to their default docks.',
          icon: Icons.view_quilt_outlined,
          onPressed: controller.resetPaneLayout,
        ),
        const AppMenuSeparator(),
        AppSubmenu(
          label: 'Diff Layout',
          description: 'How file changes are displayed.',
          icon: Icons.difference_outlined,
          children: [
            check(
              'Side-by-Side',
              description: 'Old and new versions in two columns.',
              controller.diffViewMode == DiffViewMode.sideBySide,
              () => controller.setDiffViewMode(DiffViewMode.sideBySide),
            ),
            check(
              'Unified',
              description: 'Removed and added lines interleaved in one column.',
              controller.diffViewMode == DiffViewMode.unified,
              () => controller.setDiffViewMode(DiffViewMode.unified),
            ),
          ],
        ),
        AppSubmenu(
          label: 'Inspector Tab',
          description: 'Which view the right-hand pane shows.',
          icon: Icons.view_sidebar_outlined,
          children: [
            for (final (label, t, description) in const [
              (
                'Diff',
                InspectorTab.diff,
                'Compare the selected file against HEAD or the index.',
              ),
              (
                'Commit',
                InspectorTab.commit,
                'Write a commit message and commit staged changes.',
              ),
              (
                'History',
                InspectorTab.history,
                'Browse the commit history of the repository or file.',
              ),
              (
                'Blame',
                InspectorTab.blame,
                'Show who last changed each line of the selected file.',
              ),
            ])
              check(
                label,
                controller.inspectorTab == t,
                () => controller.setInspectorTab(t),
                description: description,
              ),
          ],
        ),
        AppSubmenu(
          label: 'Show Untracked',
          description: 'Control how untracked files are reported by git status.',
          icon: Icons.help_outline,
          children: [
            check(
              'All',
              controller.untrackedFilesMode == 'all',
              () => controller.setUntrackedFilesMode('all'),
              description: 'Show individual files inside untracked directories.',
            ),
            check(
              'Normal',
              controller.untrackedFilesMode == 'normal',
              () => controller.setUntrackedFilesMode('normal'),
              description: 'Show untracked directories collapsed to their folder.',
            ),
            check(
              'None',
              controller.untrackedFilesMode == 'no',
              () => controller.setUntrackedFilesMode('no'),
              description: 'Hide untracked files from status.',
            ),
          ],
        ),
        check(
          'Show Ignored Files',
          description: 'Include files matched by .gitignore in the file list.',
          controller.showIgnoredFiles,
          () => controller.setShowIgnoredFiles(!controller.showIgnoredFiles),
        ),
        const AppMenuSeparator(),
        AppMenuCommand(
          label: 'Git Command Console',
          checked: controller.docksVisible && controller.consoleExpanded,
          shortcut: s.keys(AppShortcutAction.toggleConsole),
          description: "Show or hide this repository's Git command console.",
          onPressed: controller.docksVisible ? controller.toggleConsole : null,
        ),
        if (PaneLayout.isAvailable(DockPane.terminal))
          AppMenuCommand(
            label: 'Terminal',
            checked: controller.docksVisible && controller.terminalExpanded,
            shortcut: s.keys(AppShortcutAction.toggleTerminal),
            description: "Show or hide a terminal in this repository's root.",
            onPressed: controller.docksVisible
                ? controller.toggleTerminal
                : null,
          ),
        AppMenuCommand(
          label: 'Expand / Restore Diff',
          shortcut: s.keys(AppShortcutAction.toggleExpandedDiff),
          description: 'Maximize or restore the diff pane.',
          icon: Icons.open_in_full,
          onPressed: s.hasTab ? controller.toggleDiffExpanded : null,
        ),
        const AppMenuSeparator(),
        AppMenuCommand(
          label: 'View Diff for Selected',
          description: 'Show the changes in the selected file.',
          icon: Icons.difference_outlined,
          onPressed: s.hasSelection
              ? () => controller.setInspectorTab(InspectorTab.diff)
              : null,
        ),
        AppMenuCommand(
          label: 'View History (Log)',
          description: 'Show the commit history of the repository.',
          icon: Icons.history,
          onPressed: s.hasTab
              ? () => controller.setInspectorTab(InspectorTab.history)
              : null,
        ),
        const AppMenuSeparator(),
        AppMenuCommand(
          label: 'Refresh',
          shortcut: s.keys(AppShortcutAction.refresh),
          description: 'Reload status, branches, and history from Git.',
          icon: Icons.refresh,
          onPressed: ready ? controller.refreshActive : null,
        ),
      ],
    ),
    AppSubmenu(
      label: 'Repository',
      children: [
        AppSubmenu(
          label: 'Fetch',
          description: 'Download objects and refs from remote repositories.',
          icon: Icons.cloud_download_outlined,
          children: [
            AppMenuCommand(
              label: 'Fetch Default',
              shortcut: s.keys(AppShortcutAction.fetch),
              description: 'Fetch updates from the configured default remote.',
              onPressed: ready ? actions.onFetch : null,
            ),
            AppMenuCommand(
              label: 'Fetch All Remotes',
              description: 'Fetch updates from every configured remote.',
              onPressed: ready ? actions.onFetchAll : null,
            ),
            AppMenuCommand(
              label: 'Fetch & Prune',
              description: 'Remove remote-tracking refs that no longer exist upstream.',
              onPressed: ready ? actions.onFetchPrune : null,
            ),
            AppMenuCommand(
              label: 'Fetch Options…',
              description: 'Open Fetch with custom remote, tag, and prune options.',
              onPressed: ready ? actions.onFetchOptions : null,
            ),
          ],
        ),
        AppSubmenu(
          label: 'Pull',
          description: 'Fetch and integrate changes from a remote branch.',
          icon: Icons.download_outlined,
          children: [
            AppMenuCommand(
              label: 'Pull (Default)',
              shortcut: s.keys(AppShortcutAction.pull),
              description: 'Fetch and integrate using the repository default strategy.',
              onPressed: ready ? actions.onPull : null,
            ),
            AppMenuCommand(
              label: 'Pull with Rebase',
              description: 'Rebase local commits on top of the fetched upstream.',
              onPressed: ready ? actions.onPullRebase : null,
            ),
            AppMenuCommand(
              label: 'Pull Fast-Forward Only',
              description: 'Abort if the branch cannot be fast-forwarded.',
              onPressed: ready ? actions.onPullFfOnly : null,
            ),
            AppMenuCommand(
              label: 'Pull Options…',
              description: 'Open Pull with custom remote and branch options.',
              onPressed: ready ? actions.onPullOptions : null,
            ),
          ],
        ),
        AppSubmenu(
          label: 'Push',
          description: 'Upload local commits and tags to a remote repository.',
          icon: Icons.upload_outlined,
          children: [
            AppMenuCommand(
              label: 'Push (Default)',
              shortcut: s.keys(AppShortcutAction.push),
              description: 'Push the current branch to its upstream remote.',
              onPressed: ready ? actions.onPush : null,
            ),
            AppMenuCommand(
              label: 'Push Tags',
              description: 'Push all local tags to the remote.',
              onPressed: ready ? actions.onPushTags : null,
            ),
            AppMenuCommand(
              label: 'Force Push with Lease…',
              description: 'Safely force-push only if remote has no unexpected commits.',
              onPressed: ready ? actions.onPushForceWithLease : null,
            ),
            AppMenuCommand(
              label: 'Push Options…',
              description: 'Open Push with custom remote, branch, and force options.',
              onPressed: ready ? actions.onPushOptions : null,
            ),
          ],
        ),
        const AppMenuSeparator(),
        AppMenuCommand(
          label: 'Commit…',
          shortcut: s.keys(AppShortcutAction.commit),
          description: 'Commit staged changes with a commit message.',
          icon: Icons.check_circle_outline,
          onPressed: ready ? actions.onCommit : null,
        ),
        AppMenuCommand(
          label: 'Amend Last Commit…',
          description: 'Modify the most recent commit message or add staged changes.',
          icon: Icons.edit_note,
          onPressed: ready ? actions.onAmendCommit : null,
        ),
        AppMenuCommand(
          label: 'Stage Selected',
          shortcut: s.keys(AppShortcutAction.stageSelected),
          description: 'Add selected files to the Git index (staging area).',
          icon: Icons.add_box_outlined,
          onPressed: ready && s.hasSelection ? actions.onStageSelected : null,
        ),
        AppMenuCommand(
          label: 'Unstage Selected',
          shortcut: s.keys(AppShortcutAction.unstageSelected),
          description: 'Remove selected files from the Git index without losing edits.',
          icon: Icons.indeterminate_check_box_outlined,
          onPressed:
              ready && s.hasSelection ? actions.onUnstageSelected : null,
        ),
        AppMenuCommand(
          label: 'Discard Selected…',
          shortcut: s.keys(AppShortcutAction.discardSelected),
          description: 'Discard unstaged changes in selected files (cannot be undone).',
          icon: Icons.undo,
          onPressed:
              ready && s.hasSelection ? actions.onDiscardSelected : null,
        ),
        const AppMenuSeparator(),
        AppSubmenu(
          label: 'Stash',
          description: 'Temporarily shelve uncommitted working tree changes.',
          icon: Icons.inventory_2_outlined,
          children: [
            AppMenuCommand(
              label: 'Stash Changes…',
              shortcut: s.keys(AppShortcutAction.stash),
              description: 'Save current modifications onto the stash stack.',
              onPressed: ready ? actions.onStash : null,
            ),
            AppMenuCommand(
              label: 'Pop Latest Stash',
              description: 'Apply and remove the most recent stash entry.',
              onPressed: ready ? actions.onStashPop : null,
            ),
          ],
        ),
        AppMenuCommand(
          label: 'Clean Untracked Files…',
          description: 'Remove untracked files and directories from the working tree.',
          icon: Icons.cleaning_services_outlined,
          onPressed: ready ? actions.onClean : null,
        ),
        AppMenuCommand(
          label: 'Resolve Conflicts…',
          description: 'Open the merge conflict resolution dialog.',
          icon: Icons.merge_type,
          onPressed: ready && s.hasConflicts ? actions.onResolveConflicts : null,
        ),
        const AppMenuSeparator(),
        AppMenuCommand(
          label: 'Search in Repository (grep)…',
          description: 'Search tracked files with git grep.',
          icon: Icons.search,
          onPressed: ready ? actions.onGrep : null,
        ),
        AppMenuCommand(
          label: 'Export Changes for Review…',
          shortcut: s.keys(AppShortcutAction.exportForReview),
          description: 'Export local changes as a .patch, .html, or .md review file.',
          icon: Icons.file_download_outlined,
          onPressed: ready ? actions.onExportForReview : null,
        ),
        AppMenuCommand(
          label: 'Apply Patch…',
          description: 'Apply or generate mailbox patches (git am / format-patch).',
          icon: Icons.difference_outlined,
          onPressed: ready ? actions.onPatchTools : null,
        ),
        AppMenuCommand(
          label: 'Archive…',
          description: 'Export a snapshot of a branch or commit as a zip/tar archive.',
          icon: Icons.archive_outlined,
          onPressed: ready ? actions.onArchive : null,
        ),
        const AppMenuSeparator(),
        AppMenuCommand(
          label: 'Remotes…',
          description: 'Add, edit, or remove remote repositories.',
          icon: Icons.cloud_outlined,
          onPressed: ready ? actions.onManageRemotes : null,
        ),
        AppSubmenu(
          label: 'Submodules',
          description: 'Manage Git submodules in this repository.',
          icon: Icons.account_tree_outlined,
          children: [
            AppMenuCommand(
              label: 'Init Submodules',
              description: 'Initialize local configuration for submodules.',
              onPressed: ready ? actions.onSubmodulesInit : null,
            ),
            AppMenuCommand(
              label: 'Update Submodules (Recursive)',
              description: 'Fetch and checkout the recorded submodule commits.',
              onPressed: ready ? actions.onSubmodulesUpdate : null,
            ),
            AppMenuCommand(
              label: 'Sync Submodules',
              description: 'Synchronize submodule remote URLs from .gitmodules.',
              onPressed: ready ? actions.onSubmodulesSync : null,
            ),
          ],
        ),
        AppSubmenu(
          label: 'Worktrees',
          description: 'Attach multiple working trees to this repository.',
          icon: Icons.workspaces_outlined,
          children: [
            AppMenuCommand(
              label: 'Manage Worktrees…',
              description: 'Add, list, or remove linked worktrees.',
              onPressed: ready ? actions.onWorktrees : null,
            ),
          ],
        ),
        AppSubmenu(
          label: 'LFS',
          description: 'Manage Git Large File Storage tracked files.',
          icon: Icons.storage_outlined,
          children: [
            AppMenuCommand(
              label: 'Git LFS…',
              description: 'Inspect LFS status, track patterns, and pull objects.',
              onPressed: ready ? actions.onLfs : null,
            ),
          ],
        ),
        AppMenuCommand(
          label: 'Sparse Checkout…',
          description: 'Limit which directories are checked out in the working tree.',
          icon: Icons.filter_list,
          onPressed: ready ? actions.onSparseCheckout : null,
        ),
        const AppMenuSeparator(),
        AppMenuCommand(
          label: 'Repository Settings…',
          description: 'Edit local .git/config settings for this repository.',
          icon: Icons.tune,
          onPressed: ready ? actions.onRepoSettings : null,
        ),
        AppMenuCommand(
          label: 'Edit .gitignore',
          description: 'Open or create the repository .gitignore file.',
          icon: Icons.edit_note,
          onPressed: ready ? actions.onEditGitignore : null,
        ),
        AppMenuCommand(
          label: 'Configure External Merge Tool…',
          description: 'Select an external diff/merge tool for resolving conflicts.',
          icon: Icons.build_outlined,
          onPressed: ready ? actions.onMergeToolConfig : null,
        ),
        AppMenuCommand(
          label: 'Open in External Terminal',
          description: 'Open a system terminal window at the repository root.',
          icon: Icons.open_in_new,
          onPressed: s.hasTab ? actions.onOpenInTerminal : null,
        ),
      ],
    ),
    AppSubmenu(
      label: 'Branch',
      children: [
        AppMenuCommand(
          label: 'Switch Branch…',
          shortcut: s.keys(AppShortcutAction.switchBranch),
          description: 'Switch HEAD to another local or remote branch.',
          icon: Icons.alt_route,
          onPressed: ready ? actions.onSwitchBranch : null,
        ),
        AppMenuCommand(
          label: 'New Branch…',
          description: 'Create a new branch from HEAD or a chosen commit.',
          icon: Icons.add,
          onPressed: ready ? actions.onNewBranch : null,
        ),
        AppMenuCommand(
          label: 'Rename Branch…',
          description: 'Rename an existing local branch.',
          icon: Icons.drive_file_rename_outline,
          onPressed: ready ? actions.onRenameBranch : null,
        ),
        AppMenuCommand(
          label: 'Delete Branch…',
          description: 'Delete a local or remote branch.',
          icon: Icons.delete_outline,
          onPressed: ready ? actions.onDeleteBranch : null,
        ),
        const AppMenuSeparator(),
        AppMenuCommand(
          label: 'Merge…',
          shortcut: s.keys(AppShortcutAction.merge),
          description: 'Merge another branch into the current branch.',
          icon: Icons.call_merge,
          onPressed: ready ? actions.onMerge : null,
        ),
        AppMenuCommand(
          label: 'Rebase…',
          description: 'Reapply current branch commits on top of another branch.',
          icon: Icons.low_priority,
          onPressed: ready ? actions.onRebase : null,
        ),
        AppMenuCommand(
          label: 'Interactive Rebase…',
          description: 'Reorder, squash, edit, or drop commits interactively.',
          onPressed: ready ? actions.onInteractiveRebase : null,
        ),
        AppMenuCommand(
          label: 'Cherry-pick…',
          description: 'Apply the changes from an existing commit onto HEAD.',
          onPressed: ready ? actions.onCherryPick : null,
        ),
        AppMenuCommand(
          label: 'Revert Commit…',
          description: 'Create a new commit that undoes an earlier commit.',
          onPressed: ready ? actions.onRevert : null,
        ),
        const AppMenuSeparator(),
        AppMenuCommand(
          label: 'New Tag…',
          description: 'Create, list, push, or delete Git tags.',
          icon: Icons.local_offer_outlined,
          onPressed: ready ? actions.onTags : null,
        ),
        AppMenuCommand(
          label: 'Log / Graph',
          shortcut: s.keys(AppShortcutAction.graph),
          description: 'Open or toggle the commit history graph.',
          icon: Icons.account_tree_outlined,
          onPressed: s.hasTab ? actions.onToggleGraph : null,
        ),
        AppSubmenu(
          label: 'Bisect',
          description: 'Use binary search to find the commit that introduced a bug.',
          icon: Icons.linear_scale,
          children: [
            AppMenuCommand(
              label: 'Bisect…',
              description: 'Start, mark good/bad, or reset a bisect session.',
              onPressed: ready ? actions.onBisect : null,
            ),
          ],
        ),
        if (s.tab != null && s.tab!.operationState.isInProgress) ...[
          const AppMenuSeparator(),
          AppMenuCommand(
            label: 'Continue ${s.tab!.operationState.label}',
            description: 'Continue the in-progress Git operation.',
            icon: Icons.play_arrow,
            onPressed: ready ? actions.onOperationContinue : null,
          ),
          AppMenuCommand(
            label: 'Skip Current Step',
            description: 'Skip the current commit and proceed.',
            onPressed: ready ? actions.onOperationSkip : null,
          ),
          AppMenuCommand(
            label: 'Abort ${s.tab!.operationState.label}',
            description: 'Abort the operation and restore the previous state.',
            icon: Icons.stop,
            onPressed: ready ? actions.onOperationAbort : null,
          ),
        ],
      ],
    ),
    if (actions.onPullRequests != null ||
        actions.onCreatePullRequest != null ||
        actions.onHostingIssues != null ||
        actions.onOpenRepoInBrowser != null ||
        actions.onHostingAccount != null)
      AppSubmenu(
        label: 'Hosting',
        children: [
          AppMenuCommand(
            label: 'Pull Requests',
            description: 'View and manage pull/merge requests for this repo.',
            icon: Icons.merge_type,
            onPressed: ready ? actions.onPullRequests : null,
          ),
          AppMenuCommand(
            label: 'Create Pull Request…',
            description: 'Open a new pull/merge request from the current branch.',
            icon: Icons.add_circle_outline,
            onPressed: ready ? actions.onCreatePullRequest : null,
          ),
          AppMenuCommand(
            label: 'Issues',
            description: 'Browse repository issues on the hosting provider.',
            icon: Icons.bug_report_outlined,
            onPressed: ready ? actions.onHostingIssues : null,
          ),
          AppMenuCommand(
            label: 'Open Repository in Browser',
            description: 'Open the remote repository URL in your web browser.',
            icon: Icons.open_in_browser,
            onPressed: ready ? actions.onOpenRepoInBrowser : null,
          ),
          const AppMenuSeparator(),
          AppMenuCommand(
            label: 'Account…',
            description: 'Manage GitHub / GitLab CLI authentication.',
            icon: Icons.person_outline,
            onPressed: actions.onHostingAccount,
          ),
        ],
      ),
    AppSubmenu(
      label: 'Window',
      children: [
        AppMenuCommand(
          label: 'Next Tab',
          shortcut: s.keys(AppShortcutAction.nextTab),
          description: 'Switch to the next open tab.',
          onPressed: s.hasMultipleTabs ? controller.selectNextTab : null,
        ),
        AppMenuCommand(
          label: 'Previous Tab',
          shortcut: s.keys(AppShortcutAction.previousTab),
          description: 'Switch to the previous open tab.',
          onPressed: s.hasMultipleTabs ? controller.selectPreviousTab : null,
        ),
        AppMenuCommand(
          label: 'Move Tab Left',
          shortcut: s.keys(AppShortcutAction.moveTabLeft),
          description: 'Move the active tab one position to the left.',
          onPressed: controller.activeIndex > 0
              ? () => controller.moveTab(
                  controller.activeIndex,
                  controller.activeIndex - 1,
                )
              : null,
        ),
        AppMenuCommand(
          label: 'Move Tab Right',
          shortcut: s.keys(AppShortcutAction.moveTabRight),
          description: 'Move the active tab one position to the right.',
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
          description: 'Move the active tab to the first position.',
          onPressed: controller.activeIndex > 0
              ? () => controller.bringTabToFront(controller.activeIndex)
              : null,
        ),
        AppMenuCommand(
          label: 'Send Tab to Back',
          description: 'Move the active tab to the last position.',
          onPressed:
              controller.activeIndex >= 0 &&
                  controller.activeIndex < controller.entries.length - 1
              ? () => controller.sendTabToBack(controller.activeIndex)
              : null,
        ),
        const AppMenuSeparator(),
        AppMenuCommand(
          label: 'Minimize',
          description: 'Minimize the application window.',
          icon: Icons.minimize,
          onPressed: windowService.minimize,
        ),
      ],
    ),
    AppSubmenu(
      label: 'Help',
      children: [
        AppMenuCommand(
          label: 'Search Actions…',
          shortcut: s.keys(AppShortcutAction.searchActions),
          description: 'Open the command palette to search every menu action.',
          icon: Icons.search,
          onPressed: actions.onSearchActions,
        ),
        AppMenuCommand(
          label: 'Git Binary & Diagnostics…',
          description: 'Inspect the detected Git executable, version, and environment.',
          icon: Icons.medical_services_outlined,
          onPressed: actions.onDiagnostics,
        ),
        AppMenuCommand(
          label: 'Keyboard Shortcuts',
          shortcut: s.keys(AppShortcutAction.showShortcuts),
          description: 'View and customize keyboard shortcuts.',
          icon: Icons.keyboard_outlined,
          onPressed: actions.onShowShortcuts,
        ),
        const AppMenuSeparator(),
        AppMenuCommand(
          label: 'About Smart Git Client',
          description: 'Show version and license information.',
          icon: Icons.info_outline,
          onPressed: actions.onShowAbout,
        ),
      ],
    ),
  ];
}

/// The Editor menu shown while a file tab is open. Commands mirror the
/// editor's keyboard shortcuts and are also listed in Action Search.
AppSubmenu buildEditorMenu(FileEditorState editor, {required bool isMacOs}) {
  AppMenuCommand cmd(EditorCommand c) => AppMenuCommand(
    label: c.label,
    shortcut: c.shortcutLabel(isMacOs: isMacOs),
    description: c.description,
    onPressed: () => editor.runCommand(c),
  );
  List<AppMenuEntry> group(EditorCommandGroup g) => [
    for (final c in EditorCommand.values)
      if (c.group == g) cmd(c),
  ];

  return AppSubmenu(
    label: 'Editor',
    children: [
      ...group(EditorCommandGroup.history),
      const AppMenuSeparator(),
      ...group(EditorCommandGroup.clipboard),
      const AppMenuSeparator(),
      ...group(EditorCommandGroup.find),
      const AppMenuSeparator(),
      AppSubmenu(
        label: 'Lines',
        icon: Icons.segment,
        description: 'Duplicate, move, join, indent or comment lines.',
        children: group(EditorCommandGroup.lines),
      ),
      AppSubmenu(
        label: 'Transform',
        icon: Icons.text_format,
        description: 'Change case, whitespace and indentation.',
        children: group(EditorCommandGroup.transform),
      ),
      AppSubmenu(
        label: 'Sort & Filter Lines',
        icon: Icons.sort,
        description: 'Sort, reverse or de-duplicate lines.',
        children: group(EditorCommandGroup.sort),
      ),
      const AppMenuSeparator(),
      ...group(EditorCommandGroup.file),
    ],
  );
}

/// The native macOS form of [menu] (shortcuts are shown in-window only;
/// the editor handles its own keys).
PlatformMenu _platformMenuFrom(AppSubmenu menu) {
  List<PlatformMenuItem> items(List<AppMenuEntry> entries) {
    final groups = <List<PlatformMenuItem>>[[]];
    for (final e in entries) {
      switch (e) {
        case AppMenuSeparator():
          groups.add([]);
        case AppSubmenu():
          groups.last.add(_platformMenuFrom(e));
        case AppMenuCommand():
          groups.last.add(
            PlatformMenuItem(label: e.label, onSelected: e.onPressed),
          );
      }
    }
    return [
      for (final g in groups)
        if (g.isNotEmpty) PlatformMenuItemGroup(members: g),
    ];
  }

  return PlatformMenu(label: menu.label, menus: items(menu.children));
}

/// Cross-platform Flutter MenuBar rendered inside or below the CSD title bar.
class AppMenuBar extends StatelessWidget {
  const AppMenuBar({
    super.key,
    required this.controller,
    required this.windowService,
    required this.actions,
    this.compact = false,
  });

  final GitController controller;
  final WindowControlService windowService;
  final AppMenuActions actions;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final topButtonStyle = ButtonStyle(
      padding: const WidgetStatePropertyAll(
        EdgeInsets.symmetric(horizontal: 9),
      ),
      minimumSize: WidgetStatePropertyAll(Size(0, compact ? 26 : 24)),
      maximumSize: WidgetStatePropertyAll(
        Size(double.infinity, compact ? 26 : 24),
      ),
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      shape: WidgetStatePropertyAll(
        RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
      ),
      backgroundColor: WidgetStateProperty.resolveWith(
        (states) =>
            states.contains(WidgetState.hovered) ||
                states.contains(WidgetState.focused) ||
                states.contains(WidgetState.pressed)
            ? theme.colorScheme.onSurface.withValues(alpha: 0.09)
            : Colors.transparent,
      ),
      foregroundColor: WidgetStatePropertyAll(theme.colorScheme.onSurface),
      textStyle: const WidgetStatePropertyAll(
        TextStyle(fontSize: 12.5, fontWeight: FontWeight.w400),
      ),
    );

    final menus = buildAppMenuModel(
      controller: controller,
      windowService: windowService,
      actions: actions,
    );

    return MenuBar(
      children: [
        for (final menu in menus)
          SubmenuButton(
            style: topButtonStyle,
            alignmentOffset: const Offset(0, 2),
            menuChildren: [for (final e in menu.children) _render(e)],
            child: Text(menu.label),
          ),
      ],
    );
  }

  static Widget _render(AppMenuEntry entry) {
    switch (entry) {
      case AppMenuSeparator():
        return const MenuSeparator();
      case AppSubmenu():
        return _withDescription(
          entry.description,
          SubmenuButton(
            leadingIcon: entry.icon == null ? null : Icon(entry.icon, size: 15),
            menuChildren: [for (final e in entry.children) _render(e)],
            child: Text(entry.label),
          ),
        );
      case AppMenuCommand():
        final Widget? leading = entry.checked != null
            ? (entry.checked!
                  ? const Icon(Icons.check)
                  : const SizedBox(width: 15))
            : (entry.icon == null ? null : Icon(entry.icon));
        return _withDescription(
          entry.description,
          MenuItemButton(
            onPressed: entry.onPressed,
            leadingIcon: leading,
            trailingIcon: entry.shortcut == null
                ? null
                : _ShortcutLabel(entry.shortcut!),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 360),
              child: Text(entry.label, overflow: TextOverflow.ellipsis),
            ),
          ),
        );
    }
  }

  /// Wraps a menu item in a tooltip showing [description] after a short
  /// hover, placed beside the item so it doesn't cover its neighbours.
  static Widget _withDescription(String? description, Widget item) {
    if (description == null) return item;
    return Tooltip(
      message: description,
      waitDuration: const Duration(milliseconds: 600),
      preferBelow: false,
      verticalOffset: 16,
      constraints: const BoxConstraints(maxWidth: 320),
      child: item,
    );
  }
}

/// Right-aligned, muted keyboard shortcut text shown in a menu item.
class _ShortcutLabel extends StatelessWidget {
  const _ShortcutLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.onSurface
        .withValues(alpha: 0.5);
    return Padding(
      padding: const EdgeInsets.only(left: 24),
      child: Text(text, style: TextStyle(fontSize: 11.5, color: color)),
    );
  }
}

/// Wraps [child] in a native macOS [PlatformMenuBar] when the macOS global
/// menu bar preference is enabled.
Widget buildMacOsPlatformMenuBar({
  required GitController controller,
  required WindowControlService windowService,
  required AppMenuActions actions,
  required Widget child,
}) {
  final s = _MenuStateSnapshot.from(controller, windowService);
  final menus = buildAppMenuModel(
    controller: controller,
    windowService: windowService,
    actions: actions,
  );
  return PlatformMenuBar(
    menus: [
      PlatformMenu(
        label: 'Smart Git Client',
        menus: [
          PlatformMenuItemGroup(
            members: [
              PlatformMenuItem(
                label: 'About Smart Git Client',
                onSelected: actions.onShowAbout,
              ),
            ],
          ),
          PlatformMenuItemGroup(
            members: [
              PlatformMenuItem(
                label: 'Settings…',
                shortcut: s.activator(AppShortcutAction.settings),
                onSelected: actions.onSettings,
              ),
            ],
          ),
          if (PlatformProvidedMenuItem.hasMenu(
            PlatformProvidedMenuItemType.servicesSubmenu,
          ))
            const PlatformMenuItemGroup(
              members: [
                PlatformProvidedMenuItem(
                  type: PlatformProvidedMenuItemType.servicesSubmenu,
                ),
              ],
            ),
          if (PlatformProvidedMenuItem.hasMenu(
                PlatformProvidedMenuItemType.hide,
              ) ||
              PlatformProvidedMenuItem.hasMenu(
                PlatformProvidedMenuItemType.hideOtherApplications,
              ) ||
              PlatformProvidedMenuItem.hasMenu(
                PlatformProvidedMenuItemType.showAllApplications,
              ))
            PlatformMenuItemGroup(
              members: [
                if (PlatformProvidedMenuItem.hasMenu(
                  PlatformProvidedMenuItemType.hide,
                ))
                  const PlatformProvidedMenuItem(
                    type: PlatformProvidedMenuItemType.hide,
                  ),
                if (PlatformProvidedMenuItem.hasMenu(
                  PlatformProvidedMenuItemType.hideOtherApplications,
                ))
                  const PlatformProvidedMenuItem(
                    type: PlatformProvidedMenuItemType.hideOtherApplications,
                  ),
                if (PlatformProvidedMenuItem.hasMenu(
                  PlatformProvidedMenuItemType.showAllApplications,
                ))
                  const PlatformProvidedMenuItem(
                    type: PlatformProvidedMenuItemType.showAllApplications,
                  ),
              ],
            ),
          PlatformMenuItemGroup(
            members: [
              PlatformMenuItem(
                label: 'Quit Smart Git Client',
                shortcut: s.activator(AppShortcutAction.quit),
                onSelected: actions.onQuit,
              ),
            ],
          ),
        ],
      ),
      for (final menu in menus) _platformMenuFrom(menu),
    ],
    child: child,
  );
}
