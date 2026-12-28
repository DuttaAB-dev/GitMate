import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:smart_vcs_kit/smart_vcs_kit.dart';

import '../../models/git_models.dart';
import '../../services/git_service_advanced.dart';
import '../../state/git_controller.dart';
import '../screens/settings_window_screen.dart';
import '../widgets/console_pane.dart';
import '../widgets/terminal_pane.dart';
import 'export_review_dialog.dart';
import 'file_action_dialogs.dart';
import 'folder_actions.dart';
import 'stash_dialog.dart';

/// Actions that Search Actions offers on top of the menu bar's: those found
/// only in context menus, toolbar dropdowns, pane headers and Settings.
///
/// [context] must outlive the search dialog, since some actions open one of
/// their own.
List<AppMenuSearchItem> buildExtraSearchItems({
  required BuildContext context,
  required GitController controller,
  required WindowControlService windowService,
  required ValueChanged<int> onOpenSettingsPage,
  required ValueChanged<String> onBisectAction,
}) {
  final tab = controller.activeTab;
  final ready = tab != null && !tab.isBusy;
  return [
    ..._selectedFileItems(context, controller, tab),
    if (tab != null && tab.selectedDirPath.isNotEmpty)
      ..._group(
        ['Selected Folder'],
        folderCommands(
          context,
          controller: controller,
          tab: tab,
          dirPath: tab.selectedDirPath,
        ),
      ),
    ..._fileListItems(controller, tab),
    ..._group(['Tabs'], [
      AppMenuCommand(
        label: 'Close Other Tabs',
        icon: Icons.tab_unselected,
        description: 'Close every tab except the active one.',
        onPressed: controller.entries.length > 1
            ? () => controller.closeOtherTabs(controller.activeIndex)
            : null,
      ),
      AppMenuCommand(
        label: 'Close Tabs to the Right',
        icon: Icons.keyboard_tab,
        description: 'Close every tab after the active one.',
        onPressed: controller.activeIndex < controller.entries.length - 1
            ? () => controller.closeTabsToRight(controller.activeIndex)
            : null,
      ),
      AppMenuCommand(
        label: 'Restore Previous Session',
        icon: Icons.restore,
        description: 'Reopen the tabs that were open last time.',
        onPressed: controller.restorableSession != null
            ? controller.restoreSession
            : null,
      ),
    ]),
    ..._group(['Stash'], [
      AppMenuCommand(
        label: 'Stash Including Untracked',
        icon: Icons.add_box_outlined,
        description: 'Stash all changes, including untracked files.',
        onPressed: ready
            ? () => controller.runCommand(
                tab,
                () => controller.gitService.stashPush(
                  tab.repoRoot,
                  includeUntracked: true,
                ),
              )
            : null,
      ),
      AppMenuCommand(
        label: 'Apply Latest Stash',
        icon: Icons.playlist_add_check_outlined,
        description: 'Apply the most recent stash and keep it in the list.',
        onPressed: ready
            ? () => controller.runCommand(
                tab,
                () => controller.gitService.stashApply(tab.repoRoot, 0),
              )
            : null,
      ),
      AppMenuCommand(
        label: 'Show Stashes',
        icon: Icons.list_alt_outlined,
        description: 'List, apply, pop or drop stashes.',
        onPressed: ready
            ? () =>
                  StashDialog.show(context, controller: controller, tab: tab)
            : null,
      ),
    ]),
    if (tab?.operationState.kind == RepoOperationKind.bisecting)
      ..._group(['Bisect'], [
        for (final (label, action, icon, description) in const [
          (
            'Mark Commit as Good',
            'good',
            Icons.thumb_up_outlined,
            'The bug is not in the commit being tested.',
          ),
          (
            'Mark Commit as Bad',
            'bad',
            Icons.thumb_down_outlined,
            'The bug is in the commit being tested.',
          ),
          (
            'Skip Commit',
            'skip',
            Icons.skip_next_outlined,
            'The commit being tested cannot be judged; try another one.',
          ),
          (
            'Reset Bisect',
            'reset',
            Icons.restart_alt,
            'End the bisect and return to the original branch.',
          ),
        ])
          AppMenuCommand(
            label: label,
            icon: icon,
            description: description,
            onPressed: ready ? () => onBisectAction(action) : null,
          ),
      ]),
    ..._consoleAndTerminalItems(context, controller, tab),
    ..._paneItems(controller),
    ..._group(['Window'], [
      AppMenuCommand(
        label: 'Maximize / Restore Window',
        icon: Icons.crop_square,
        description: 'Fill the screen, or go back to the previous size.',
        onPressed: windowService.toggleMaximize,
      ),
    ]),
    ..._settingsItems(controller, onOpenSettingsPage),
  ];
}

List<AppMenuSearchItem> _group(
  List<String> path,
  List<AppMenuCommand> commands,
) => [for (final c in commands) AppMenuSearchItem(path: path, command: c)];

/// The file table's context menu, applied to the current selection.
List<AppMenuSearchItem> _selectedFileItems(
  BuildContext context,
  GitController controller,
  RepoTabState? tab,
) {
  final files = tab == null
      ? const <GitFileStatus>[]
      : tab.files.where((f) => tab.selectedPaths.contains(f.path)).toList();
  final paths = [for (final f in files) f.path];
  final file = files.length == 1 ? files.single : null;
  final any = files.isNotEmpty;
  final notIgnored = any && files.every((f) => !f.isIgnored);
  final tracked = notIgnored && files.every((f) => !f.isUntracked);
  final ext = file == null ? '' : p.extension(file.path);
  final dir = file == null
      ? '.'
      : p.posix.dirname(file.path.replaceAll('\\', '/'));
  final provider = tab?.hostingProvider;
  final remote = tab?.remoteUrl;

  void reveal(InspectorTab view) {
    // The docks are hidden while the diff is expanded.
    if (controller.diffExpanded) controller.setDiffExpanded(false);
    controller.setInspectorPaneVisible(true);
    controller.setInspectorTab(view);
  }

  void Function()? when(bool enabled, void Function() run) =>
      enabled ? run : null;

  return [
    ..._group(['Selected File'], [
      AppMenuCommand(
        label: files.length > 1 ? 'Show Combined Diff' : 'Show Diff in Tab',
        icon: Icons.difference_outlined,
        description: 'Open the changes of the selected file(s) in a new tab.',
        onPressed: when(
          any,
          () => files.length > 1
              ? controller.openCombinedDiffTab(tab!, paths)
              : controller.openWorkingCopyDiffTab(tab!, paths.single),
        ),
      ),
      AppMenuCommand(
        label: 'Edit in New Tab',
        icon: Icons.edit_note,
        description: 'Open the selected file in the text editor.',
        onPressed: when(
          file != null && GitController.canEditInEditor(file),
          () => controller.openFileEditor(tab!, file!.path),
        ),
      ),
      AppMenuCommand(
        label: 'Stage Hunks / Lines…',
        icon: Icons.playlist_add_check,
        description: 'Choose which parts of the selected file to stage.',
        onPressed: when(
          file != null && tracked,
          () => showStageLines(
            context,
            controller: controller,
            tab: tab!,
            file: file!,
          ),
        ),
      ),
      AppMenuCommand(
        label: 'Commit Selected…',
        icon: Icons.publish,
        description: 'Stage the selected file(s) and open the Commit pane.',
        onPressed: when(notIgnored, () async {
          final toStage = [
            for (final f in files)
              if (f.stageState != true) f.path,
          ];
          if (toStage.isNotEmpty) await controller.stageFiles(tab!, toStage);
          reveal(InspectorTab.commit);
        }),
      ),
      AppMenuCommand(
        label: 'Export Selected for Review…',
        icon: Icons.rate_review_outlined,
        description: 'Export only the changes of the selected file(s).',
        onPressed: when(
          notIgnored,
          () => showExportReviewDialog(
            context,
            controller: controller,
            tab: tab!,
            paths: paths,
          ),
        ),
      ),
      AppMenuCommand(
        label: 'File History',
        icon: Icons.history,
        description: 'Show the commits that changed the selected file.',
        onPressed: when(file != null, () {
          controller.selectFile(tab!, file!.path);
          reveal(InspectorTab.history);
        }),
      ),
      AppMenuCommand(
        label: 'Blame File',
        icon: Icons.manage_search,
        description: 'Show who last changed each line of the selected file.',
        onPressed: when(file != null, () {
          controller.selectFile(tab!, file!.path);
          reveal(InspectorTab.blame);
        }),
      ),
      AppMenuCommand(
        label: 'Rename / Move…',
        icon: Icons.drive_file_rename_outline,
        description: 'Give the selected file a new name or folder.',
        onPressed: when(
          file != null && tracked,
          () => promptRenameFile(
            context,
            controller: controller,
            tab: tab!,
            file: file!,
          ),
        ),
      ),
      AppMenuCommand(
        label: 'Untrack (Keep on Disk)',
        icon: Icons.link_off,
        description: 'Stop tracking the selected file(s) without deleting them.',
        onPressed: when(tracked, () => controller.untrackFiles(tab!, paths)),
      ),
      AppMenuCommand(
        label: 'Delete File…',
        icon: Icons.delete_outline,
        description: 'Delete the selected file(s) from disk.',
        onPressed: when(
          any,
          () => confirmDeleteFiles(
            context,
            controller: controller,
            tab: tab!,
            files: files,
          ),
        ),
      ),
      AppMenuCommand(
        label: 'Reveal File in File Manager',
        icon: Icons.folder_open_outlined,
        description: 'Show the selected file in its folder.',
        onPressed: when(
          file != null,
          () => DesktopUtils.revealInFileManager(
            p.join(tab!.repoRoot, file!.path),
          ),
        ),
      ),
      if (provider != null && remote != null)
        AppMenuCommand(
          label: 'Open File on ${provider.displayName}',
          icon: Icons.open_in_browser,
          description: 'Open the selected file in your web browser.',
          onPressed: when(
            file != null,
            () => controller.openUrlInBrowser(
              provider.webUrl(
                remote.toRepoRef(),
                branch: tab!.branchStatus.head.isEmpty
                    ? null
                    : tab.branchStatus.head,
                path: file!.path,
              ),
            ),
          ),
        ),
    ]),
    ..._group(['Selected File', 'Ignore'], [
      AppMenuCommand(
        label: file == null
            ? 'Ignore File (.gitignore)'
            : 'Ignore ${p.basename(file.path)} (.gitignore)',
        icon: Icons.insert_drive_file_outlined,
        description: 'Add the selected file to .gitignore.',
        onPressed: when(
          file != null,
          () => controller.addToGitignore(tab!, file!.path),
        ),
      ),
      AppMenuCommand(
        label: ext.isEmpty
            ? 'Ignore by Extension (.gitignore)'
            : 'Ignore *$ext (.gitignore)',
        icon: Icons.filter_alt_outlined,
        description: 'Ignore every file with the same extension.',
        onPressed: when(
          ext.isNotEmpty,
          () => controller.addToGitignore(tab!, '*$ext'),
        ),
      ),
      AppMenuCommand(
        label: dir == '.'
            ? 'Ignore Folder (.gitignore)'
            : 'Ignore $dir/ (.gitignore)',
        icon: Icons.folder_outlined,
        description: 'Ignore the folder that contains the selected file.',
        onPressed: when(
          dir != '.' && dir.isNotEmpty,
          () => controller.addToGitignore(tab!, '$dir/'),
        ),
      ),
      AppMenuCommand(
        label: 'Ignore Locally (info/exclude)',
        icon: Icons.lock_outline,
        description: 'Ignore the selected file only in this clone.',
        onPressed: when(
          file != null,
          () => controller.addToGitignore(
            tab!,
            file!.path,
            localExclude: true,
          ),
        ),
      ),
    ]),
  ];
}

List<AppMenuSearchItem> _fileListItems(
  GitController controller,
  RepoTabState? tab,
) {
  /// Leaves the graph, pull requests or expanded diff, which would hide the
  /// effect of [change].
  VoidCallback? onList(void Function(RepoTabState tab) change) => tab == null
      ? null
      : () {
          tab.showLogView = false;
          tab.showPullRequestsView = false;
          if (controller.diffExpanded) controller.setDiffExpanded(false);
          change(tab);
        };

  return [
    ..._group(['File List', 'Filter'], [
      for (final f in GitStatusFilter.values)
        AppMenuCommand(
          label: 'Show ${f.label}',
          checked: tab?.filter == f,
          description: 'Choose which files the list shows.',
          onPressed: onList((t) => controller.setFilter(t, f)),
        ),
      AppMenuCommand(
        label: 'Include Subdirectories',
        checked: tab?.includeSubdirectories ?? false,
        description: 'Also list files in folders below the selected one.',
        onPressed: onList(controller.toggleIncludeSubdirectories),
      ),
    ]),
    ..._group(['File List', 'Sort'], [
      for (final (label, column) in const [
        ('Sort by Status', FileSortColumn.status),
        ('Sort by Name', FileSortColumn.name),
        ('Sort by Path', FileSortColumn.path),
        ('Sort by Commit', FileSortColumn.commit),
      ])
        AppMenuCommand(
          label: label,
          checked: tab?.sortColumn == column,
          description: 'Choose it again to reverse the order.',
          onPressed: onList((t) => controller.toggleSort(t, column)),
        ),
    ]),
  ];
}

List<AppMenuSearchItem> _consoleAndTerminalItems(
  BuildContext context,
  GitController controller,
  RepoTabState? tab,
) {
  final hasLog = tab != null && tab.commandLog.isNotEmpty;
  final terminal = tab?.terminal;
  return [
    ..._group(['Console'], [
      AppMenuCommand(
        label: 'Copy Console Log',
        icon: Icons.copy,
        description: "Copy this repository's Git command log.",
        onPressed: hasLog ? () => copyConsoleLog(tab) : null,
      ),
      AppMenuCommand(
        label: 'Clear Console',
        icon: Icons.clear_all,
        description: "Empty this repository's Git command log.",
        onPressed: hasLog ? () => controller.clearCommandLog(tab) : null,
      ),
    ]),
    if (PaneLayout.isAvailable(DockPane.terminal))
      ..._group(['Terminal'], [
        AppMenuCommand(
          label: 'Clear Terminal',
          icon: Icons.clear_all,
          description: "Empty this repository's terminal.",
          onPressed: terminal?.clear,
        ),
        AppMenuCommand(
          label: 'Restart Terminal',
          icon: Icons.restart_alt,
          description: 'Stop the shell and start a new one.',
          onPressed: terminal == null
              ? null
              : () => confirmRestartTerminal(context, terminal),
        ),
      ]),
  ];
}

List<AppMenuSearchItem> _paneItems(GitController controller) => _group(
  ['Panes'],
  [
    for (final slot in DockSlot.values)
      AppMenuCommand(
        label: 'Toggle ${slot.label} Dock',
        icon: Icons.view_sidebar_outlined,
        checked:
            controller.docksVisible &&
            controller.paneLayout.shownPanesIn(slot).isNotEmpty,
        description: 'Show or hide the ${slot.label.toLowerCase()} dock.',
        onPressed:
            controller.docksVisible &&
                controller.paneLayout.panesIn(slot).isNotEmpty
            ? () => controller.toggleDock(slot)
            : null,
      ),
    for (final pane in DockPane.values)
      if (PaneLayout.isAvailable(pane))
        for (final slot in DockSlot.values)
          AppMenuCommand(
            label: 'Move ${pane.label} Pane to ${slot.label}',
            icon: pane.icon,
            description:
                'Dock the ${pane.label} pane at the ${slot.label.toLowerCase()}.',
            onPressed:
                controller.docksVisible &&
                    controller.paneLayout.slotOf(pane) != slot
                ? () => controller.movePane(pane, slot)
                : null,
          ),
  ],
);

/// Every page and setting of the Settings window, except those the View menu
/// already offers. Labels match the setting's title in that window; a test
/// fails when a setting is missing here.
List<AppMenuSearchItem> _settingsItems(
  GitController controller,
  ValueChanged<int> openPage,
) {
  final c = controller;
  final editor = c.editorSettings;
  final crNoun =
      (c.activeTab?.hostingProvider?.capabilities.changeRequestNoun ??
              'Pull Request')
          .toLowerCase();

  /// An on/off setting, switched directly.
  AppMenuCommand toggle(String title, bool value, void Function(bool) set) =>
      AppMenuCommand(
        label: title,
        checked: value,
        description: value ? 'On. Choose to turn off.' : 'Off. Choose to turn on.',
        onPressed: () => set(!value),
      );

  List<AppMenuSearchItem> page(
    int index, {
    List<String> opens = const [],
    List<AppMenuCommand> commands = const [],
  }) {
    final info = SettingsWindowScreen.pages[index];
    AppMenuCommand open(String label) => AppMenuCommand(
      label: label,
      icon: info.icon,
      description: 'Open the ${info.label} page of Settings.',
      onPressed: () => openPage(index),
    );
    return [
      AppMenuSearchItem(
        path: const ['Settings'],
        command: open('${info.label} Settings…'),
      ),
      ..._group(['Settings', info.label], [
        for (final title in opens) open('$title…'),
        ...commands,
      ]),
    ];
  }

  return [
    ...page(
      SettingsWindowScreen.generalPage,
      opens: const ['Custom git path', 'Default clone folder'],
      commands: [
        AppMenuCommand(
          label: 'Clear Recent Repositories',
          icon: Icons.delete_sweep_outlined,
          description: 'Forget the list of recently opened repositories.',
          onPressed: c.recentRepositories.isEmpty
              ? null
              : c.clearRecentRepositories,
        ),
      ],
    ),
    ...page(
      SettingsWindowScreen.appearancePage,
      opens: const [
        'UI Font Family',
        'Monospace Font Family',
        'Monospace Font Size',
      ],
    ),
    ...page(SettingsWindowScreen.chromePage),
    ...page(
      SettingsWindowScreen.gitPage,
      opens: const [
        'user.name',
        'user.email',
        'Default branch (init.defaultBranch)',
        // Saved together with the rest of the global config on that page.
        'Sign commits by default (commit.gpgsign)',
        'Signing format (gpg.format)',
        'Signing key (user.signingkey)',
        'External diff tool (diff.tool)',
        'Default pull mode',
        'Auto-fetch interval',
        'Subject length guide',
        'Merge conflict style',
        'External merge tool',
        'Credential helper',
        'Saved credentials',
      ],
      commands: [
        toggle('Autostash on pull/rebase', c.autostash, c.setAutostash),
        toggle(
          'Prune deleted remote branches on fetch',
          c.pruneOnFetch,
          c.setPruneOnFetch,
        ),
        toggle('Fetch tags by default', c.fetchTags, c.setFetchTags),
        toggle(
          'Auto-fetch in background',
          c.autoFetchEnabled,
          c.setAutoFetchEnabled,
        ),
        toggle(
          'Auto-set upstream on first push',
          c.pushAutoSetupRemote,
          c.setPushAutoSetupRemote,
        ),
        toggle(
          'Confirm before push and pull',
          c.confirmBeforePush,
          c.setConfirmBeforePush,
        ),
        toggle(
          'Sign-off commits by default (--signoff)',
          c.signOffDefault,
          c.setSignOffDefault,
        ),
        toggle(
          'Show "Commit & Push" button',
          c.showCommitAndPush,
          c.setShowCommitAndPush,
        ),
        toggle(
          'Enable rerere (reuse recorded resolution)',
          c.rerereEnabled,
          c.setRerereEnabled,
        ),
        toggle(
          'Auto-open conflict resolver after conflicts',
          c.autoOpenConflictResolver,
          c.setAutoOpenConflictResolver,
        ),
      ],
    ),
    ...page(
      SettingsWindowScreen.repoAndDiffPage,
      opens: const [
        'Context lines (-U)',
        'Log page size',
        'Graph order',
        'Date format',
      ],
      commands: [
        toggle(
          'Ignore whitespace (-w)',
          c.diffIgnoreWhitespace,
          c.setDiffIgnoreWhitespace,
        ),
        toggle(
          'Word diff (--word-diff=plain)',
          c.diffWordDiff,
          c.setDiffWordDiff,
        ),
        toggle('Detect renames (-M)', c.renameDetection, c.setRenameDetection),
        toggle(
          'Show submodule changes',
          c.showSubmoduleChanges,
          c.setShowSubmoduleChanges,
        ),
        toggle(
          'Show remote branches in graph by default',
          c.showRemoteBranchesInGraph,
          c.setShowRemoteBranchesInGraph,
        ),
      ],
    ),
    ...page(
      SettingsWindowScreen.editorPage,
      opens: const [
        'Font Size',
        'Indent With',
        'Indent Size',
        'Autosave Interval',
      ],
      commands: [
        toggle(
          'Word Wrap',
          editor.wordWrap,
          (v) => c.setEditorSettings(editor.copyWith(wordWrap: v)),
        ),
        toggle(
          'Show Line Numbers',
          editor.showLineNumbers,
          (v) => c.setEditorSettings(editor.copyWith(showLineNumbers: v)),
        ),
        toggle(
          'Highlight Current Line',
          editor.highlightCurrentLine,
          (v) => c.setEditorSettings(editor.copyWith(highlightCurrentLine: v)),
        ),
        toggle(
          'Show Change Markers',
          editor.showChangeMarkers,
          (v) => c.setEditorSettings(editor.copyWith(showChangeMarkers: v)),
        ),
        toggle(
          'Show Minimap',
          editor.showMinimap,
          (v) => c.setEditorSettings(editor.copyWith(showMinimap: v)),
        ),
        toggle(
          'Enable Autosave',
          editor.autoSave,
          (v) => c.setEditorSettings(editor.copyWith(autoSave: v)),
        ),
        toggle(
          'Trim Trailing Whitespace',
          editor.trimTrailingWhitespace,
          (v) =>
              c.setEditorSettings(editor.copyWith(trimTrailingWhitespace: v)),
        ),
        toggle(
          'Insert Final Newline',
          editor.insertFinalNewline,
          (v) => c.setEditorSettings(editor.copyWith(insertFinalNewline: v)),
        ),
      ],
    ),
    ...page(
      SettingsWindowScreen.hostingPage,
      opens: const [
        'Custom gh executable path',
        'github.com account',
        'GitHub Enterprise hosts',
        'Custom glab executable path',
        'gitlab.com account',
        'Self-managed GitLab hosts',
        'Default merge method',
      ],
      commands: [
        toggle(
          'Delete branch after merge',
          c.hostingDeleteBranchAfterMerge,
          c.setHostingDeleteBranchAfterMerge,
        ),
        toggle(
          'Create ${crNoun}s as draft by default',
          c.hostingDraftByDefault,
          c.setHostingDraftByDefault,
        ),
        toggle(
          'Show CI status dot on branch chip',
          c.hostingShowCiOnBranchChip,
          c.setHostingShowCiOnBranchChip,
        ),
      ],
    ),
    // The Keyboard Shortcuts page is in the Help menu.
  ];
}
