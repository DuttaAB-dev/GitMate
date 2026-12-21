import 'dart:io';
import 'dart:ui' show AppExitResponse;

import 'package:file_selector/file_selector.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:smart_vcs_kit/smart_vcs_kit.dart';

import '../../models/shortcut_models.dart';
import '../../state/git_controller.dart';
import '../dialogs/action_search_dialog.dart';
import '../dialogs/export_review_dialog.dart';
import '../dialogs/review_patch_viewer_dialog.dart';
import '../dialogs/stage_lines_dialog.dart';
import '../widgets/app_menu_bar.dart';
import '../widgets/command_console_bar.dart';
import '../widgets/diff_tab_view.dart';
import '../widgets/directory_tree_pane.dart';
import '../widgets/file_editor_view.dart';
import '../widgets/file_status_table.dart';
import '../widgets/inspector_pane.dart';
import '../widgets/log_graph_view.dart';
import '../widgets/refs_sidebar_pane.dart';
import '../widgets/top_toolbar.dart';
import '../widgets/welcome_view.dart';
import '../widgets/window_title_bar.dart';
import '../widgets/workspace_tab_bar.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({
    super.key,
    required this.controller,
    this.windowService,
  });

  final GitController controller;
  final WindowControlService? windowService;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  late final WindowControlService _windowService;
  late final bool _ownsWindowService;
  late final AppLifecycleListener _lifecycle;
  bool _quitPromptOpen = false;

  GitController get controller => widget.controller;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onExitRequested: _onExitRequested);
    _ownsWindowService = widget.windowService == null;
    _windowService = widget.windowService ?? WindowControlService();
    if (_ownsWindowService) {
      _windowService.initialize().then((_) {
        if (!mounted) return;
        final caps = _windowService.capabilities;
        controller.updateSystemFonts(
          uiFont: caps.systemUiFont,
          monospaceFont: caps.systemMonospaceFont,
        );
      });
      _windowService.onSettingsChanged = () => controller.reloadPreferences();
    }
    controller.confirmDiscardEditors = _confirmDiscardEditors;
    controller.initialize();
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    if (_ownsWindowService) _windowService.dispose();
    super.dispose();
  }

  Future<bool> _confirmDiscardEditors(List<FileEditorState> editors) async {
    final names = editors.map((e) => '• ${e.displayName}').join('\n');
    return showAppConfirmDialog(
      context,
      title: 'Unsaved Changes',
      message:
          'The following file(s) have unsaved changes:\n\n$names\n\n'
          'Discard your changes?',
      confirmLabel: 'Discard',
      destructive: true,
    );
  }

  Future<AppExitResponse> _onExitRequested() async {
    if (controller.editorSettings.autoSave) {
      await controller.saveAllEditors(autoSave: true);
    }
    final unsaved = controller.unsavedEditors;
    if (unsaved.isNotEmpty) {
      if (_quitPromptOpen || !mounted) return AppExitResponse.cancel;
      _quitPromptOpen = true;
      bool discard;
      try {
        discard = await _confirmDiscardEditors(unsaved);
      } finally {
        _quitPromptOpen = false;
      }
      if (!discard) return AppExitResponse.cancel;
    }
    await controller.saveSessionNow();
    return AppExitResponse.exit;
  }

  Future<void> _openRepository() async {
    final dir = await getDirectoryPath(confirmButtonText: 'Open Repository');
    if (dir == null) return;
    final opened = await controller.openFolderOrChildren(dir);
    if (opened == 0 && mounted) {
      final shouldInit = await showAppConfirmDialog(
        context,
        title: 'Not a Git repository',
        message: 'No Git repository was found at:\n$dir\n\nInitialize one here?',
        confirmLabel: 'Initialize',
      );
      if (shouldInit) await controller.initRepository(dir);
    }
  }

  Future<void> _initRepository() async {
    final dir = await getDirectoryPath(confirmButtonText: 'Initialize Here');
    if (dir == null) return;
    await controller.initRepository(dir);
  }

  Future<void> _openInTerminal(String dir) async {
    try {
      if (Platform.isMacOS) {
        await Process.start('open', ['-a', 'Terminal', dir]);
      } else if (Platform.isWindows) {
        await Process.start('cmd', ['/c', 'start', 'cmd', '/K', 'cd /d "$dir"']);
      } else {
        for (final term in const [
          'ptyxis',
          'gnome-terminal',
          'konsole',
          'xfce4-terminal',
          'xterm',
        ]) {
          try {
            await Process.start(term, ['--working-directory=$dir']);
            return;
          } catch (_) {}
        }
        if (mounted) {
          DesktopUtils.showToast(
            context,
            'No supported terminal emulator found.',
            isError: true,
          );
        }
      }
    } catch (e) {
      if (mounted) {
        DesktopUtils.showToast(context, 'Terminal failed: $e', isError: true);
      }
    }
  }

  void _toastPhase(String feature) =>
      DesktopUtils.showToast(context, feature);

  void _showAbout() {
    showDialog<void>(
      context: context,
      builder: (ctx) => AppDialog(
        title: 'Smart Git Client',
        icon: Icons.account_tree_rounded,
        width: 420,
        actions: [
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Close'),
          ),
        ],
        child: Text(
          'Cross-platform desktop Git client built on Smart-VCS-Kit.\n\n'
          'Detected git: ${controller.gitVersion?.raw ?? 'not found'}',
          style: const TextStyle(fontSize: 12.5),
        ),
      ),
    );
  }

  void _showShortcuts() {
    final isMac =
        _windowService.capabilities.platform == DesktopHostPlatform.macos;
    showDialog<void>(
      context: context,
      builder: (ctx) => AppDialog(
        title: 'Keyboard Shortcuts',
        icon: Icons.keyboard_outlined,
        width: 560,
        height: 480,
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Close'),
          ),
        ],
        child: Column(
          children: [
            for (final action in AppShortcutAction.values)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        action.label,
                        style: const TextStyle(fontSize: 12.5),
                      ),
                    ),
                    Text(
                      controller.shortcuts.labelOf(action, isMacOs: isMac) ??
                          '—',
                      style: AppTheme.monoStyle(
                        fontSize: 11.5,
                        color: Theme.of(ctx).colorScheme.primary,
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  AppMenuActions _menuActions() {
    final tab = controller.activeTab;
    return AppMenuActions(
      onOpenRepository: _openRepository,
      onOpenRecentRepository: (path) => controller.openRepository(path),
      onClone: () => _toastPhase('Clone dialog arrives in Phase 11.'),
      onInitRepository: _initRepository,
      onOpenReviewPatch: () => pickAndShowReviewPatch(context, controller),
      onCloseActiveTab: () => controller.closeTab(controller.activeIndex),
      onSettings: () => _toastPhase('Full Settings window arrives in Phase 13.'),
      onQuit: () => _windowService.close(),
      onCopySelectedPaths: () {
        if (tab == null) return;
        Clipboard.setData(ClipboardData(text: tab.selectedPaths.join('\n')));
      },
      onCopyRepoPath: () {
        if (tab == null) return;
        Clipboard.setData(ClipboardData(text: tab.repoRoot));
      },
      onRevealInFileManager: () {
        if (tab != null) DesktopUtils.revealInFileManager(tab.repoRoot);
      },
      onFetch: () => _toastPhase('Fetch dialog arrives in Phase 11.'),
      onPull: () => _toastPhase('Pull dialog arrives in Phase 11.'),
      onPush: () => _toastPhase('Push dialog arrives in Phase 11.'),
      onCommit: () {
        if (tab == null) return;
        tab.showLogView = false;
        controller.setInspectorPaneVisible(true);
        controller.setInspectorTab(InspectorTab.commit);
      },
      onStageAll: () {
        if (tab != null) controller.stageAll(tab);
      },
      onUnstageAll: () {
        if (tab != null) controller.unstageAll(tab);
      },
      onStageSelected: () {
        if (tab != null) {
          controller.stageFiles(tab, tab.selectedPaths.toList());
        }
      },
      onUnstageSelected: () {
        if (tab != null) {
          controller.unstageFiles(tab, tab.selectedPaths.toList());
        }
      },
      onDiscardSelected: () async {
        if (tab == null || tab.selectedPaths.isEmpty) return;
        final files = tab.files
            .where((f) => tab.selectedPaths.contains(f.path))
            .toList();
        final ok = await showAppConfirmDialog(
          context,
          title: 'Discard changes?',
          message: 'Discard changes in ${files.length} selected file(s)?',
          confirmLabel: 'Discard',
          destructive: true,
        );
        if (ok) await controller.discardFiles(tab, files);
      },
      onStash: () => _toastPhase('Stash dialog arrives in Phase 12.'),
      onSwitchBranch: () =>
          controller.setLeftPaneMode(LeftPaneMode.refs),
      onNewBranch: () =>
          controller.setLeftPaneMode(LeftPaneMode.refs),
      onMerge: () => _toastPhase('Merge dialog arrives in Phase 12.'),
      onRebase: () => _toastPhase('Rebase dialog arrives in Phase 12.'),
      onToggleGraph: () {
        if (tab != null) controller.toggleLogView(tab);
      },
      onExportForReview: () {
        if (tab != null) {
          showExportReviewDialog(context, controller: controller, tab: tab);
        }
      },
      onOpenInTerminal: () {
        if (tab != null) _openInTerminal(tab.repoRoot);
      },
      onShowShortcuts: _showShortcuts,
      onShowAbout: _showAbout,
      onSearchActions: _openActionSearch,
    );
  }

  ToolbarActions _toolbarActions() {
    final tab = controller.activeTab;
    return ToolbarActions(
      onOpenRepository: _openRepository,
      onClone: () => _toastPhase('Clone dialog arrives in Phase 11.'),
      onFetch: () => _toastPhase('Fetch dialog arrives in Phase 11.'),
      onPull: () => _toastPhase('Pull dialog arrives in Phase 11.'),
      onPush: () => _toastPhase('Push dialog arrives in Phase 11.'),
      onCommit: () {
        if (tab == null) return;
        tab.showLogView = false;
        controller.setInspectorPaneVisible(true);
        controller.setInspectorTab(InspectorTab.commit);
      },
      onStageAll: () {
        if (tab != null) controller.stageAll(tab);
      },
      onDiscard: () async {
        if (tab == null || tab.selectedPaths.isEmpty) return;
        final files = tab.files
            .where((f) => tab.selectedPaths.contains(f.path))
            .toList();
        final ok = await showAppConfirmDialog(
          context,
          title: 'Discard changes?',
          message: 'Discard changes in ${files.length} selected file(s)?',
          confirmLabel: 'Discard',
          destructive: true,
        );
        if (ok) await controller.discardFiles(tab, files);
      },
      onBranch: () => controller.setLeftPaneMode(LeftPaneMode.refs),
      onMerge: () => _toastPhase('Merge dialog arrives in Phase 12.'),
      onRebase: () => _toastPhase('Rebase dialog arrives in Phase 12.'),
      onStash: () => _toastPhase('Stash dialog arrives in Phase 12.'),
      onGraph: () {
        if (tab != null) controller.toggleLogView(tab);
      },
      onOpenTerminal: () {
        if (tab != null) _openInTerminal(tab.repoRoot);
      },
    );
  }

  void _openActionSearch() {
    final items = flattenAppMenu(
      buildAppMenuModel(
        controller: controller,
        windowService: _windowService,
        actions: _menuActions(),
      ),
    );
    showActionSearch(context, items);
  }

  Map<ShortcutActivator, VoidCallback> _shortcutBindings(bool isMac) {
    final s = controller.shortcuts;
    final tab = controller.activeTab;
    final out = <ShortcutActivator, VoidCallback>{};
    void bind(AppShortcutAction action, VoidCallback fn) {
      for (final kb in s.of(action)) {
        out[kb.activator(isMacOs: isMac)] = fn;
      }
    }

    bind(AppShortcutAction.searchActions, _openActionSearch);
    bind(AppShortcutAction.showShortcuts, _showShortcuts);
    bind(
      AppShortcutAction.settings,
      () => _toastPhase('Full Settings window arrives in Phase 13.'),
    );
    bind(AppShortcutAction.quit, () => _windowService.close());
    bind(AppShortcutAction.newTab, controller.openNewTab);
    bind(AppShortcutAction.openRepository, _openRepository);
    bind(
      AppShortcutAction.closeTab,
      () => controller.closeTab(controller.activeIndex),
    );
    bind(AppShortcutAction.nextTab, controller.selectNextTab);
    bind(AppShortcutAction.previousTab, controller.selectPreviousTab);
    bind(AppShortcutAction.refresh, controller.refreshActive);
    bind(AppShortcutAction.toggleDirectoriesPane, controller.toggleLeftPane);
    bind(AppShortcutAction.toggleInspectorPane, controller.toggleInspectorPane);
    bind(AppShortcutAction.toggleExpandedDiff, controller.toggleDiffExpanded);
    bind(AppShortcutAction.toggleConsole, controller.toggleConsole);
    if (tab != null) {
      bind(AppShortcutAction.graph, () => controller.toggleLogView(tab));
      bind(AppShortcutAction.log, () => controller.toggleLogView(tab));
      bind(AppShortcutAction.commit, () {
        tab.showLogView = false;
        controller.setInspectorPaneVisible(true);
        controller.setInspectorTab(InspectorTab.commit);
      });
      bind(
        AppShortcutAction.exportForReview,
        () => showExportReviewDialog(context, controller: controller, tab: tab),
      );
      bind(
        AppShortcutAction.stageSelected,
        () => controller.stageFiles(tab, tab.selectedPaths.toList()),
      );
      bind(
        AppShortcutAction.unstageSelected,
        () => controller.unstageFiles(tab, tab.selectedPaths.toList()),
      );
    }
    return out;
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([controller, _windowService]),
      builder: (context, _) {
        final isMac =
            _windowService.capabilities.platform == DesktopHostPlatform.macos;
        final menuActions = _menuActions();
        final toolbarActions = _toolbarActions();
        final newTabLabel =
            controller.shortcuts.labelOf(
              AppShortcutAction.newTab,
              isMacOs: isMac,
            ) ??
            'Ctrl+T';

        return CallbackShortcuts(
          bindings: _shortcutBindings(isMac),
          child: WindowResizeFrame(
            windowService: _windowService,
            child: ContextMenuHost(
              child: Scaffold(
                body: Column(
                  children: [
                    WindowTitleBar(
                      controller: controller,
                      windowService: _windowService,
                      menuActions: menuActions,
                      toolbarActions: toolbarActions,
                      onSettings: menuActions.onSettings,
                    ),
                    if (controller.toolbarOnOwnRow)
                      TopToolbar(
                        controller: controller,
                        actions: toolbarActions,
                      ),
                    WorkspaceTabBar(
                      controller: controller,
                      newTabShortcutLabel: newTabLabel,
                    ),
                    Expanded(child: _buildBody()),
                    CommandConsoleBar(controller: controller),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildBody() {
    final entry = controller.activeEntry;
    return switch (entry) {
      null || WelcomeTabEntry() => WelcomeView(
        controller: controller,
        onOpenRepository: _openRepository,
        onCloneRepository: () =>
            _toastPhase('Clone dialog arrives in Phase 11.'),
        onInitRepository: _initRepository,
      ),
      EditorTabEntry(:final editor) => FileEditorView(
        key: ObjectKey(editor),
        controller: controller,
        editor: editor,
      ),
      DiffTabEntry(:final diff) => DiffTabView(
        key: ValueKey(diff.key),
        controller: controller,
        diff: diff,
      ),
      RepoTabEntry(:final repo) => _RepositoryWorkspace(
        controller: controller,
        tab: repo,
      ),
    };
  }
}

class _RepositoryWorkspace extends StatelessWidget {
  const _RepositoryWorkspace({required this.controller, required this.tab});

  final GitController controller;
  final RepoTabState tab;

  @override
  Widget build(BuildContext context) {
    if (tab.showLogView) {
      return LogGraphView(
        controller: controller,
        tab: tab,
        initialCommitSha: tab.logJumpSha,
        onClose: () => controller.toggleLogView(tab),
      );
    }

    if (controller.diffExpanded) {
      return InspectorPane(
        controller: controller,
        tab: tab,
        isDiffExpanded: true,
        onToggleDiffExpand: controller.toggleDiffExpanded,
        onJumpToCommit: (sha) => controller.openLogAtCommit(tab, sha),
      );
    }

    return ValueListenableBuilder<(double, double)>(
      valueListenable: controller.paneWidths,
      builder: (context, widths, _) {
        final (leftWidth, rightWidth) = widths;
        return Row(
          children: [
            if (controller.leftPaneVisible) ...[
              SizedBox(
                width: leftWidth,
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
                          ? DirectoryTreePane(
                              controller: controller,
                              tab: tab,
                              onCollapse: () =>
                                  controller.setLeftPaneVisible(false),
                            )
                          : RefsSidebarPane(
                              controller: controller,
                              tab: tab,
                              onCollapse: () =>
                                  controller.setLeftPaneVisible(false),
                            ),
                    ),
                  ],
                ),
              ),
              _PaneSplitter(
                onDrag: (dx) => controller.setLeftPaneWidth(leftWidth + dx),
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
                      onStageLines: (file) async {
                        final diff = await controller.gitService.diffWorktree(
                          tab.repoRoot,
                          path: file.path,
                        );
                        if (context.mounted && diff.files.isNotEmpty) {
                          await StageLinesDialog.show(
                            context,
                            controller: controller,
                            tab: tab,
                            diffFile: diff.files.first,
                            staged: false,
                          );
                        }
                      },
                      onShowDiffFullScreen: (file) =>
                          controller.openWorkingCopyDiffTab(tab, file.path),
                    ),
                  ),
                ],
              ),
            ),
            if (controller.inspectorPaneVisible) ...[
              _PaneSplitter(
                onDrag: (dx) => controller.setRightPaneWidth(rightWidth - dx),
              ),
              SizedBox(
                width: rightWidth,
                child: InspectorPane(
                  controller: controller,
                  tab: tab,
                  isDiffExpanded: false,
                  onToggleDiffExpand: controller.toggleDiffExpanded,
                  onCollapse: () => controller.setInspectorPaneVisible(false),
                  onJumpToCommit: (sha) => controller.openLogAtCommit(tab, sha),
                ),
              ),
            ],
          ],
        );
      },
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
