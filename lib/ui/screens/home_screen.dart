import 'dart:io';
import 'dart:ui' show AppExitResponse;

import 'package:file_selector/file_selector.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:smart_vcs_kit/smart_vcs_kit.dart';

import '../../models/git_models.dart';
import '../../models/shortcut_models.dart';
import '../../services/git_exception.dart';
import '../../services/git_service.dart';
import '../../services/git_service_advanced.dart';
import '../../services/window_channel.dart';
import '../../state/git_controller.dart';
import '../dialogs/auth_dialog.dart';
import '../dialogs/bisect_dialog.dart';
import '../dialogs/branch_dialogs.dart';
import '../dialogs/clean_dialog.dart';
import '../dialogs/clone_dialog.dart';
import '../dialogs/conflict_resolver_dialog.dart';
import '../dialogs/export_review_dialog.dart';
import '../dialogs/file_action_dialogs.dart';
import '../dialogs/git_progress_dialog.dart';
import '../dialogs/hosting_dialogs.dart';
import '../dialogs/init_repo_dialog.dart';
import '../dialogs/merge_dialog.dart';
import '../dialogs/merge_tool_dialog.dart';
import '../dialogs/rebase_dialog.dart';
import '../dialogs/remote_options_dialog.dart';
import '../dialogs/remotes_dialog.dart';
import '../dialogs/resolve_conflict_dialog.dart';
import '../dialogs/review_patch_viewer_dialog.dart';
import '../dialogs/search_extra_actions.dart';
import '../dialogs/stash_dialog.dart';
import '../dialogs/sync_preview_dialog.dart';
import '../dialogs/tags_dialog.dart';
import '../dialogs/tools_dialogs.dart';
import '../dialogs/worktrees_dialog.dart';
import '../layout/dock_layout.dart';
import '../widgets/app_menu_bar.dart';
import '../widgets/console_pane.dart';
import '../widgets/status_info.dart';
import '../widgets/terminal_pane.dart';
import '../widgets/diff_tab_view.dart';
import '../widgets/directory_tree_pane.dart';
import '../widgets/error_details.dart';
import '../widgets/file_editor_view.dart';
import '../widgets/file_status_table.dart';
import '../widgets/hosting_settings_page.dart';
import '../widgets/inspector_pane.dart';
import '../widgets/log_graph_view.dart';
import '../widgets/operation_banner.dart';
import '../widgets/pull_requests_view.dart';
import '../widgets/refs_sidebar_pane.dart';
import '../widgets/top_toolbar.dart';
import '../widgets/welcome_view.dart';
import '../widgets/window_title_bar.dart';
import '../widgets/workspace_tab_bar.dart';
import 'settings_window_screen.dart';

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
  DateTime? _lastFocusRefresh;
  final Map<String, String> _bisectHints = {};

  GitController get controller => widget.controller;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      onExitRequested: _onExitRequested,
      onResume: _onWindowResumed,
    );
    _ownsWindowService = widget.windowService == null;
    _windowService =
        widget.windowService ??
        WindowControlService(
          channel: gitWindowControlsChannel,
          windowTitle: gitWindowTitle,
        );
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
    controller.confirmStopTerminals = _confirmStopTerminals;
    controller.authPromptCallback = (remoteKey, error) async {
      if (!mounted) return null;
      return AuthDialog.show(
        context,
        errorMessage: error.message,
        remoteHost: remoteKey,
      );
    };
    controller.sshPassphrasePromptCallback = (remoteKey, error) async {
      if (!mounted) return null;
      return SshPassphraseDialog.show(
        context,
        errorMessage: error.message,
        remoteHost: remoteKey,
      );
    };
    controller.hostKeyPromptCallback = (host, knownHostsLines, error) async {
      if (!mounted) return false;
      return HostKeyDialog.show(
        context,
        host: host,
        knownHostsLines: knownHostsLines,
        errorMessage: error.message,
      );
    };
    controller.initialize();
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    if (_ownsWindowService) _windowService.dispose();
    super.dispose();
  }

  void _onWindowResumed() {
    final now = DateTime.now();
    if (_lastFocusRefresh != null &&
        now.difference(_lastFocusRefresh!) < const Duration(seconds: 2)) {
      return;
    }
    _lastFocusRefresh = now;
    if (controller.activeTab != null) {
      controller.refreshActive();
    }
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

  Future<bool> _confirmStopTerminals(List<RepoTabState> repos) async {
    if (!mounted) return true;
    final names = repos.map((t) => '• ${t.displayName}').join('\n');
    return showAppConfirmDialog(
      context,
      title: 'Stop Running Commands?',
      message:
          'A command is still running in the terminal of:\n\n$names\n\n'
          'Closing stops it.',
      confirmLabel: 'Stop and Close',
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
    final busy = controller.busyTerminals;
    if (busy.isNotEmpty) {
      if (_quitPromptOpen || !mounted) return AppExitResponse.cancel;
      _quitPromptOpen = true;
      bool stop;
      try {
        stop = await _confirmStopTerminals(busy);
      } finally {
        _quitPromptOpen = false;
      }
      if (!stop) return AppExitResponse.cancel;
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
    await InitRepoDialog.show(context, controller: controller);
  }

  Future<void> _openClone() async {
    final tabs = <CloneDialogTab>[
      for (final provider in controller.hostingRegistry.providers)
        CloneDialogTab(
          label: 'From ${provider.displayName}',
          icon: Icons.hub_outlined,
          builder: (_, onPickUrl) => HostedReposCloneTab(
            provider: provider,
            onPickUrl: onPickUrl,
          ),
        ),
    ];
    await CloneDialog.show(
      context,
      controller: controller,
      hostingTabs: tabs,
    );
  }

  Future<void> _openRemotes(RepoTabState tab) async {
    await RemotesDialog.show(context, controller: controller, tab: tab);
  }

  Future<void> _openResolveConflicts(
    RepoTabState tab, {
    List<String>? paths,
  }) async {
    final conflicted = tab.files.where((f) => f.isConflicted).toList();
    if (conflicted.isEmpty) {
      DesktopUtils.showToast(context, 'No unresolved conflicts.');
      return;
    }
    if (paths != null && paths.length == 1) {
      final targets = conflicted.where((f) => f.path == paths.first).toList();
      if (targets.isNotEmpty) {
        final quick = await ResolveConflictDialog.show(
          context,
          repoRoot: tab.repoRoot,
          entries: targets,
        );
        if (quick == null || !mounted) return;
        if (quick.accept != null) {
          await controller.resolveConflictPaths(tab, paths, quick.accept!);
          return;
        }
      }
    }
    await showConflictResolver(
      context,
      controller: controller,
      tab: tab,
      paths: paths,
    );
  }

  Future<String?> _promptCommitRef(String title, String label) async {
    final ctrl = TextEditingController();
    final res = await showDialog<String>(
      context: context,
      builder: (ctx) => AppDialog(
        title: title,
        icon: Icons.commit,
        width: 440,
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
            child: const Text('Continue'),
          ),
        ],
        child: TextField(
          controller: ctrl,
          autofocus: true,
          style: AppTheme.monoStyle(fontSize: 12.5),
          decoration: InputDecoration(labelText: label),
          onSubmitted: (v) => Navigator.pop(ctx, v.trim()),
        ),
      ),
    );
    ctrl.dispose();
    return (res == null || res.isEmpty) ? null : res;
  }

  Future<void> _operationAction(RepoTabState tab, String action) async {
    final svc = controller.gitService;
    final op = tab.operationState.kind;
    if (action == 'continue' && op == RepoOperationKind.merging) {
      final hasConflicts = tab.files.any((f) => f.isConflicted);
      if (hasConflicts) {
        if (mounted) {
          DesktopUtils.showToast(
            context,
            'Resolve all conflicts before continuing the merge.',
            isError: true,
          );
        }
        return;
      }
    }
    try {
      await controller.runCommand(tab, () async {
        switch (action) {
          case 'continue':
            switch (op) {
              case RepoOperationKind.merging:
                await svc.runner.run(
                  const ['commit', '--no-edit'],
                  workingDirectory: tab.repoRoot,
                );
              case RepoOperationKind.rebasing:
                await svc.rebaseContinue(tab.repoRoot);
              case RepoOperationKind.cherryPicking:
                await svc.cherryPickContinue(tab.repoRoot);
              case RepoOperationKind.reverting:
                await svc.revertContinue(tab.repoRoot);
              case RepoOperationKind.applyingMailbox:
                await svc.amContinue(tab.repoRoot);
              default:
                break;
            }
          case 'skip':
            switch (op) {
              case RepoOperationKind.rebasing:
                await svc.rebaseSkip(tab.repoRoot);
              case RepoOperationKind.cherryPicking:
                await svc.cherryPickSkip(tab.repoRoot);
              case RepoOperationKind.reverting:
                await svc.runner.run(
                  const ['revert', '--skip'],
                  workingDirectory: tab.repoRoot,
                );
              case RepoOperationKind.applyingMailbox:
                await svc.runner.run(
                  const ['am', '--skip'],
                  workingDirectory: tab.repoRoot,
                );
              default:
                break;
            }
          case 'abort':
            switch (op) {
              case RepoOperationKind.merging:
                await svc.abortMerge(tab.repoRoot);
              case RepoOperationKind.rebasing:
                await svc.rebaseAbort(tab.repoRoot);
              case RepoOperationKind.cherryPicking:
                await svc.cherryPickAbort(tab.repoRoot);
              case RepoOperationKind.reverting:
                await svc.revertAbort(tab.repoRoot);
              case RepoOperationKind.applyingMailbox:
                await svc.amAbort(tab.repoRoot);
              case RepoOperationKind.bisecting:
                await svc.bisectReset(tab.repoRoot);
                _bisectHints.remove(tab.repoRoot);
              case RepoOperationKind.none:
                break;
            }
        }
      });
    } catch (e) {
      if (mounted) DesktopUtils.showToast(context, '$e', isError: true);
    }
  }

  Future<void> _handleBisectAction(RepoTabState repo, String action) async {
    final svc = controller.gitService;
    if (action == 'reset') {
      await controller.runCommand(repo, () => svc.bisectReset(repo.repoRoot));
      if (mounted) setState(() => _bisectHints.remove(repo.repoRoot));
      return;
    }

    String output = '';
    await controller.runCommand(repo, () async {
      final res = switch (action) {
        'good' => await svc.bisectGood(repo.repoRoot),
        'bad' => await svc.bisectBad(repo.repoRoot),
        'skip' => await svc.bisectSkip(repo.repoRoot),
        _ => null,
      };
      if (res != null) {
        output = '${res.stdout}\n${res.stderr}'.trim();
      }
    });
    if (!mounted || output.isEmpty) return;

    final firstBadMatch = RegExp(
      r'^([0-9a-f]{7,40}) is the first bad commit',
      multiLine: true,
    ).firstMatch(output);

    if (firstBadMatch != null) {
      final shortSha = firstBadMatch.group(1)!;
      String fullSha = shortSha;
      String subject = '';
      String author = '';
      try {
        final show = await svc.runner.run(
          ['show', '--no-patch', '--format=%H%n%s%n%an <%ae>', shortSha],
          workingDirectory: repo.repoRoot,
          readOnly: true,
          allowedExitCodes: const {0, 1, 128},
        );
        if (show.exitCode == 0) {
          final lines = show.stdout.trim().split('\n');
          if (lines.isNotEmpty && lines[0].isNotEmpty) fullSha = lines[0];
          if (lines.length > 1) subject = lines[1];
          if (lines.length > 2) author = lines[2];
        }
      } catch (_) {}

      if (!mounted) return;
      setState(() => _bisectHints.remove(repo.repoRoot));
      await showDialog<void>(
        context: context,
        builder: (ctx) => AppDialog(
          title: 'First bad commit found',
          icon: Icons.biotech_outlined,
          width: 480,
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Close'),
            ),
            OutlinedButton(
              onPressed: () {
                Navigator.of(ctx).pop();
                controller.openLogAtCommit(repo, fullSha);
              },
              child: const Text('Show in Log'),
            ),
            FilledButton(
              onPressed: () async {
                Navigator.of(ctx).pop();
                await controller.runCommand(
                  repo,
                  () => svc.bisectReset(repo.repoRoot),
                );
              },
              child: const Text('Finish bisect'),
            ),
          ],
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SelectableText(
                fullSha,
                style: AppTheme.monoStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
              if (subject.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(subject, style: const TextStyle(fontSize: 13)),
              ],
              if (author.isNotEmpty) ...[
                const SizedBox(height: 6),
                Text(
                  'Author: $author',
                  style: TextStyle(
                    fontSize: 12,
                    color: Theme.of(ctx).colorScheme.onSurface.withValues(
                      alpha: 0.75,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      );
      return;
    }

    final hintLine = output
        .split('\n')
        .map((l) => l.trim())
        .firstWhere(
          (l) => l.startsWith('Bisecting:') || l.contains('revision'),
          orElse: () => '',
        );
    if (hintLine.isNotEmpty && mounted) {
      setState(() => _bisectHints[repo.repoRoot] = hintLine);
    }
  }

  Future<List<String>> _remoteNames(RepoTabState tab) async {
    try {
      final list = await controller.gitService.remotes(tab.repoRoot);
      return list.map((r) => r.name).toList();
    } catch (_) {
      return const [];
    }
  }

  Future<void> _handleRemoteError(
    RepoTabState tab,
    Object error, {
    required Future<void> Function() retry,
    bool isPush = false,
  }) async {
    if (!mounted) return;
    if (error is GitException) {
      if (error.isNetworkError) {
        DesktopUtils.showToast(context, error.message, isError: true);
        return;
      }
      if (isPush && error.kind == GitErrorKind.nonFastForward) {
        final choice = await showDialog<String>(
          context: context,
          builder: (ctx) => AppDialog(
            title: 'Push Rejected (Non-Fast-Forward)',
            subtitle: 'Remote contains commits you do not have locally.',
            icon: Icons.warning_amber_rounded,
            width: 500,
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Cancel'),
              ),
              OutlinedButton(
                onPressed: () => Navigator.pop(ctx, 'pull_push'),
                child: const Text('Pull then Push'),
              ),
              AppDestructiveButton(
                label: 'Force with Lease…',
                onPressed: () => Navigator.pop(ctx, 'force'),
              ),
            ],
            child: AppInlineMessage(error.message, kind: AppMessageKind.warning),
          ),
        );
        if (!mounted) return;
        if (choice == 'pull_push') {
          await _runPull(tab);
          await _runPush(tab);
        } else if (choice == 'force') {
          await _confirmAndForcePush(tab);
        }
        return;
      }
      if (error.kind == GitErrorKind.localChangesWouldBeOverwritten) {
        final stashAndRetry = await showAppConfirmDialog(
          context,
          title: 'Local Changes Would Be Overwritten',
          message:
              '${error.message}\n\nStash your local changes, retry the '
              'operation, and pop the stash afterward?',
          confirmLabel: 'Stash and Retry',
        );
        if (stashAndRetry && mounted) {
          await controller.gitService.stashPush(
            tab.repoRoot,
            message: 'Smart Git Client auto-stash',
          );
          try {
            await retry();
          } finally {
            try {
              await controller.gitService.stashPop(tab.repoRoot);
            } catch (_) {}
            await controller.refreshTab(tab);
          }
        }
        return;
      }
      DesktopUtils.showToast(context, error.message, isError: true);
      return;
    }
    DesktopUtils.showToast(context, error.toString(), isError: true);
  }

  Future<void> _runFetch(
    RepoTabState tab, {
    String? remote,
    bool all = false,
    bool? prune,
    bool? tags,
  }) async {
    final res = await runWithProgressDialog(
      context,
      title: 'Fetching…',
      subtitle: tab.name,
      icon: Icons.sync_outlined,
      task: (onProgress, cancel) => controller.fetchTab(
        tab,
        remote: remote,
        all: all,
        prune: prune,
        tags: tags,
        onProgress: onProgress,
        cancelToken: cancel,
      ),
    );
    if (!mounted) return;
    if (res.cancelled) {
      DesktopUtils.showToast(context, 'Fetch cancelled.');
    } else if (res.error != null) {
      await _handleRemoteError(
        tab,
        res.error!,
        retry: () => _runFetch(tab, remote: remote, all: all, prune: prune, tags: tags),
      );
    } else {
      DesktopUtils.showToast(context, 'Fetch complete.');
    }
  }

  Future<void> _runPull(
    RepoTabState tab, {
    PullMode? mode,
    bool? autostash,
    String? remote,
    String? branch,
  }) async {
    var effectiveAutostash = autostash;
    if (controller.confirmBeforePush) {
      final fetchRes = await runWithProgressDialog(
        context,
        title: 'Fetching…',
        subtitle: tab.name,
        icon: Icons.sync_outlined,
        task: (onProgress, cancel) => controller.fetchTab(
          tab,
          remote: remote,
          onProgress: onProgress,
          cancelToken: cancel,
        ),
      );
      if (!mounted) return;
      if (fetchRes.cancelled) {
        DesktopUtils.showToast(context, 'Pull cancelled.');
        return;
      }
      if (fetchRes.error != null) {
        await _handleRemoteError(
          tab,
          fetchRes.error!,
          retry: () => _runPull(
            tab,
            mode: mode,
            autostash: autostash,
            remote: remote,
            branch: branch,
          ),
        );
        return;
      }
      final preview = await controller.gitService.buildPullPreview(
        tab.repoRoot,
        remote: remote,
        branch: branch,
        pullMode: mode ?? controller.pullMode,
      );
      if (!mounted) return;
      final choice = await showPullPreviewDialog(context, preview: preview);
      if (choice.dontAskAgain) {
        controller.setConfirmBeforePush(false);
      }
      if (!mounted || choice.action == PullPreviewAction.cancel) return;
      if (choice.action == PullPreviewAction.stashAndPull) {
        effectiveAutostash = true;
      }
    }
    final res = await runWithProgressDialog(
      context,
      title: 'Pulling…',
      subtitle: tab.name,
      icon: Icons.download_outlined,
      task: (onProgress, cancel) => controller.pullTab(
        tab,
        mode: mode,
        autostash: effectiveAutostash,
        remote: remote,
        branch: branch,
        onProgress: onProgress,
        cancelToken: cancel,
      ),
    );
    if (!mounted) return;
    if (res.cancelled) {
      DesktopUtils.showToast(context, 'Pull cancelled.');
    } else if (res.error != null) {
      await _handleRemoteError(
        tab,
        res.error!,
        retry: () => _runPull(
          tab,
          mode: mode,
          autostash: autostash,
          remote: remote,
          branch: branch,
        ),
      );
    } else {
      DesktopUtils.showToast(context, 'Pull complete.');
    }
  }

  Future<void> _confirmAndForcePush(
    RepoTabState tab, {
    String? remote,
    bool tags = false,
  }) async {
    final preview = await controller.gitService.buildPushPreview(
      tab.repoRoot,
      remote: remote,
      forceWithLease: true,
    );
    if (!mounted) return;
    final choice = await showPushPreviewDialog(context, preview: preview);
    if (!mounted || choice.action != PushPreviewAction.push) return;
    await _runPush(
      tab,
      remote: remote,
      forceWithLease: true,
      tags: tags,
      skipPreview: true,
    );
  }

  Future<void> _runPush(
    RepoTabState tab, {
    String? remote,
    bool? setUpstream,
    bool forceWithLease = false,
    bool tags = false,
    bool skipPreview = false,
  }) async {
    if (controller.confirmBeforePush && !forceWithLease && !skipPreview) {
      final preview = await controller.gitService.buildPushPreview(
        tab.repoRoot,
        remote: remote,
        forceWithLease: forceWithLease,
      );
      if (!mounted) return;
      final choice = await showPushPreviewDialog(context, preview: preview);
      if (choice.dontAskAgain) {
        controller.setConfirmBeforePush(false);
      }
      if (!mounted || choice.action == PushPreviewAction.cancel) return;
      if (choice.action == PushPreviewAction.pullFirst) {
        await _runPull(tab, remote: remote);
        return;
      }
    }
    final res = await runWithProgressDialog(
      context,
      title: forceWithLease ? 'Force Pushing with Lease…' : 'Pushing…',
      subtitle: tab.name,
      icon: Icons.upload_outlined,
      task: (onProgress, cancel) => controller.pushTab(
        tab,
        remote: remote,
        setUpstream: setUpstream,
        forceWithLease: forceWithLease,
        tags: tags,
        onProgress: onProgress,
        cancelToken: cancel,
      ),
    );
    if (!mounted) return;
    if (res.cancelled) {
      DesktopUtils.showToast(context, 'Push cancelled.');
    } else if (res.error != null) {
      await _handleRemoteError(
        tab,
        res.error!,
        isPush: true,
        retry: () => _runPush(
          tab,
          remote: remote,
          setUpstream: setUpstream,
          forceWithLease: forceWithLease,
          tags: tags,
        ),
      );
    } else {
      DesktopUtils.showToast(context, 'Push complete.');
    }
  }

  Future<void> _openFetchOptions(RepoTabState tab) async {
    final remotes = await _remoteNames(tab);
    if (!mounted) return;
    final opts = await showFetchOptionsDialog(
      context,
      tab: tab,
      remotes: remotes,
      initialPrune: controller.pruneOnFetch,
      initialTags: controller.fetchTags,
    );
    if (opts != null && mounted) {
      await _runFetch(
        tab,
        remote: opts.remote,
        all: opts.all,
        prune: opts.prune,
        tags: opts.tags,
      );
    }
  }

  Future<void> _openPullOptions(RepoTabState tab) async {
    final remotes = await _remoteNames(tab);
    if (!mounted) return;
    final opts = await showPullOptionsDialog(
      context,
      tab: tab,
      remotes: remotes,
      initialMode: controller.pullMode,
      initialAutostash: controller.autostash,
    );
    if (opts != null && mounted) {
      await _runPull(
        tab,
        mode: opts.mode,
        autostash: opts.autostash,
        remote: opts.remote,
        branch: opts.branch,
      );
    }
  }

  Future<void> _openPushOptions(RepoTabState tab) async {
    final remotes = await _remoteNames(tab);
    if (!mounted) return;
    final opts = await showPushOptionsDialog(
      context,
      tab: tab,
      remotes: remotes,
    );
    if (opts != null && mounted) {
      await _runPush(
        tab,
        remote: opts.remote,
        setUpstream: opts.setUpstream,
        forceWithLease: opts.forceWithLease,
        tags: opts.tags,
      );
    }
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

  Future<void> _openSettings({int initialPage = 0}) async {
    await showDialog<void>(
      context: context,
      builder: (ctx) {
        final size = MediaQuery.sizeOf(ctx);
        return Dialog(
          insetPadding: const EdgeInsets.all(24),
          clipBehavior: Clip.antiAlias,
          child: SizedBox(
            // SVN uses 880; the Git app has 8 D5 tabs (SVN has 6), which
            // need ~1000px so every tab label stays visible.
            width: (size.width - 48).clamp(320.0, 1000.0),
            height: (size.height - 48).clamp(300.0, 640.0),
            child: SettingsWindowScreen(
              controller: controller,
              windowService: _windowService,
              isStandaloneWindow: false,
              initialPage: initialPage,
              hostingPageBuilder: (_) =>
                  HostingSettingsPage(controller: controller),
            ),
          ),
        );
      },
    );
  }

  void _showShortcuts() {
    _openSettings(initialPage: SettingsWindowScreen.shortcutsPage);
  }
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

  Future<void> _amendCommit(RepoTabState tab) async {
    String initialMessage = '';
    try {
      final res = await controller.gitService.runner.run(
        const ['log', '-1', '--format=%B'],
        workingDirectory: tab.repoRoot,
        readOnly: true,
        allowedExitCodes: const {0, 128},
      );
      if (res.exitCode == 0) {
        initialMessage = res.stdout.trim();
      }
    } catch (_) {}
    if (!mounted) return;
    final ctrl = TextEditingController(text: initialMessage);
    final msg = await showDialog<String>(
      context: context,
      builder: (ctx) => AppDialog(
        title: 'Amend Last Commit',
        icon: Icons.edit_note_outlined,
        width: 480,
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(ctrl.text.trim()),
            child: const Text('Amend'),
          ),
        ],
        child: TextField(
          controller: ctrl,
          autofocus: true,
          minLines: 3,
          maxLines: 8,
          decoration: const InputDecoration(
            labelText: 'Commit message',
            hintText: 'Update the previous commit message',
          ),
        ),
      ),
    );
    ctrl.dispose();
    if (msg == null || msg.isEmpty || !mounted) return;
    await controller.runCommand(
      tab,
      () => controller.gitService.commit(
        tab.repoRoot,
        message: msg,
        amend: true,
      ),
    );
  }

  Future<void> _renameBranch(RepoTabState tab) async {
    final oldName = tab.branchStatus.head;
    if (oldName.isEmpty || tab.branchStatus.isDetached) {
      DesktopUtils.showToast(
        context,
        'Cannot rename branch while HEAD is detached.',
        isError: true,
      );
      return;
    }
    final ctrl = TextEditingController(text: oldName);
    final newName = await showDialog<String>(
      context: context,
      builder: (ctx) => AppDialog(
        title: 'Rename Branch',
        icon: Icons.drive_file_rename_outline,
        width: 440,
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(ctrl.text.trim()),
            child: const Text('Rename'),
          ),
        ],
        child: TextField(
          controller: ctrl,
          autofocus: true,
          style: AppTheme.monoStyle(fontSize: 12.5),
          decoration: InputDecoration(
            labelText: 'New name for "$oldName"',
          ),
          onSubmitted: (v) => Navigator.of(ctx).pop(v.trim()),
        ),
      ),
    );
    ctrl.dispose();
    if (newName == null || newName.isEmpty || newName == oldName || !mounted) {
      return;
    }
    await controller.runCommand(
      tab,
      () => controller.gitService.renameBranch(tab.repoRoot, oldName, newName),
    );
  }

  Future<void> _deleteBranch(RepoTabState tab) async {
    List<String> branches;
    try {
      final refs = await controller.gitService.refs(tab.repoRoot);
      branches = refs
          .where(
            (r) =>
                r.kind == GitRefKind.localBranch &&
                r.shortName != tab.branchStatus.head,
          )
          .map((r) => r.shortName)
          .toList()
        ..sort();
    } catch (e) {
      if (mounted) DesktopUtils.showToast(context, '$e', isError: true);
      return;
    }
    if (!mounted) return;
    if (branches.isEmpty) {
      DesktopUtils.showToast(context, 'No other local branches to delete.');
      return;
    }
    String selected = branches.first;
    bool force = false;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AppDialog(
          title: 'Delete Branch',
          icon: Icons.delete_outline,
          width: 440,
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Cancel'),
            ),
            AppDestructiveButton(
              label: 'Delete',
              onPressed: () => Navigator.of(ctx).pop(true),
            ),
          ],
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AppDropdown<String>(
                dense: true,
                value: selected,
                items: [
                  for (final b in branches)
                    AppDropdownItem<String>(b, b),
                ],
                onChanged: (v) => setLocal(() => selected = v),
              ),
              const SizedBox(height: 10),
              InkWell(
                onTap: () => setLocal(() => force = !force),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Checkbox(
                      value: force,
                      onChanged: (v) => setLocal(() => force = v ?? false),
                    ),
                    const Text('Force delete (-D)'),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (confirmed != true || !mounted) return;
    await controller.runCommand(
      tab,
      () => controller.gitService.deleteBranch(
        tab.repoRoot,
        selected,
        force: force,
      ),
    );
  }

  void _showDiagnostics() {
    final tab = controller.activeTab;
    final lines = <String>[
      'Smart Git Client Diagnostics',
      'OS: ${Platform.operatingSystem} ${Platform.operatingSystemVersion}',
      'Git version: ${controller.gitVersion?.raw ?? 'not detected'}',
      'Open tabs: ${controller.entries.length}',
      if (tab != null) 'Active repo: ${tab.repoRoot}',
      if (tab != null) 'Branch: ${tab.branchStatus.displayBranch}',
      if (tab?.lastError != null) 'Last error: ${tab!.lastError}',
    ];
    final text = lines.join('\n');
    showDialog<void>(
      context: context,
      builder: (ctx) => AppDialog(
        title: 'Diagnostics',
        icon: Icons.bug_report_outlined,
        width: 520,
        actions: [
          OutlinedButton.icon(
            icon: const Icon(Icons.copy, size: 14),
            label: const Text('Copy'),
            onPressed: () {
              Clipboard.setData(ClipboardData(text: text));
              DesktopUtils.showToast(ctx, 'Diagnostics copied.');
            },
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Close'),
          ),
        ],
        child: SelectableText(
          text,
          style: AppTheme.monoStyle(fontSize: 12),
        ),
      ),
    );
  }

  AppMenuActions _menuActions() {
    final tab = controller.activeTab;
    return AppMenuActions(
      onOpenRepository: _openRepository,
      onOpenRecentRepository: (path) => controller.openRepository(path),
      onClone: _openClone,
      onInitRepository: _initRepository,
      onOpenReviewPatch: () => pickAndShowReviewPatch(context, controller),
      onCloseActiveTab: () => controller.closeTab(controller.activeIndex),
      onSettings: _openSettings,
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
      onFetch: () {
        if (tab != null) _runFetch(tab);
      },
      onFetchAll: () {
        if (tab != null) _runFetch(tab, all: true);
      },
      onFetchPrune: () {
        if (tab != null) _runFetch(tab, prune: true);
      },
      onFetchOptions: () {
        if (tab != null) _openFetchOptions(tab);
      },
      onPull: () {
        if (tab != null) _runPull(tab);
      },
      onPullRebase: () {
        if (tab != null) _runPull(tab, mode: PullMode.rebase);
      },
      onPullFfOnly: () {
        if (tab != null) _runPull(tab, mode: PullMode.ffOnly);
      },
      onPullOptions: () {
        if (tab != null) _openPullOptions(tab);
      },
      onPush: () {
        if (tab != null) _runPush(tab);
      },
      onPushForceWithLease: () {
        if (tab != null) _confirmAndForcePush(tab);
      },
      onPushTags: () {
        if (tab != null) _runPush(tab, tags: true);
      },
      onPushOptions: () {
        if (tab != null) _openPushOptions(tab);
      },
      onManageRemotes: () {
        if (tab != null) _openRemotes(tab);
      },
      onCommit: () {
        if (tab == null) return;
        tab.showLogView = false;
        controller.setInspectorPaneVisible(true);
        controller.setInspectorTab(InspectorTab.commit);
      },
      onAmendCommit: () {
        if (tab != null) _amendCommit(tab);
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
      onStash: () {
        if (tab != null) StashDialog.show(context, controller: controller, tab: tab);
      },
      onStashPop: () {
        if (tab != null) {
          controller.runCommand(
            tab,
            () => controller.gitService.stashPop(tab.repoRoot),
          );
        }
      },
      onClean: () {
        if (tab != null) CleanDialog.show(context, controller: controller, tab: tab);
      },
      onResolveConflicts: () {
        if (tab != null) _openResolveConflicts(tab);
      },
      onSwitchBranch: () {
        if (tab != null) {
          BranchQuickSwitcherDialog.show(context, controller: controller, tab: tab);
        }
      },
      onNewBranch: () {
        if (tab != null) {
          CreateBranchDialog.show(context, controller: controller, tab: tab);
        }
      },
      onRenameBranch: () {
        if (tab != null) _renameBranch(tab);
      },
      onDeleteBranch: () {
        if (tab != null) _deleteBranch(tab);
      },
      onMerge: () {
        if (tab != null) MergeDialog.show(context, controller: controller, tab: tab);
      },
      onRebase: () {
        if (tab != null) RebaseDialog.show(context, controller: controller, tab: tab);
      },
      onInteractiveRebase: () async {
        if (tab == null) return;
        final base = await _promptCommitRef(
          'Interactive Rebase',
          'Base commit/ref (e.g. HEAD~5 or main)',
        );
        if (base != null && mounted) {
          await InteractiveRebaseDialog.show(
            context,
            controller: controller,
            tab: tab,
            baseSha: base,
          );
        }
      },
      onCherryPick: () async {
        if (tab == null) return;
        final sha = await _promptCommitRef('Cherry-pick Commit', 'Commit SHA or ref');
        if (sha != null && mounted) {
          await controller.runCommand(
            tab,
            () => controller.gitService.cherryPick(tab.repoRoot, [sha]),
          );
        }
      },
      onRevert: () async {
        if (tab == null) return;
        final sha = await _promptCommitRef('Revert Commit', 'Commit SHA or ref');
        if (sha != null && mounted) {
          await controller.runCommand(
            tab,
            () => controller.gitService.revert(tab.repoRoot, [sha]),
          );
        }
      },
      onTags: () {
        if (tab != null) TagsDialog.show(context, controller: controller, tab: tab);
      },
      onBisect: () {
        if (tab != null) BisectDialog.show(context, controller: controller, tab: tab);
      },
      onOperationContinue: () {
        if (tab != null) _operationAction(tab, 'continue');
      },
      onOperationSkip: () {
        if (tab != null) _operationAction(tab, 'skip');
      },
      onOperationAbort: () {
        if (tab != null) _operationAction(tab, 'abort');
      },
      onWorktrees: () {
        if (tab != null) WorktreesDialog.show(context, controller: controller, tab: tab);
      },
      onSubmodulesInit: () {
        if (tab != null) {
          controller.runCommand(
            tab,
            () => controller.gitService.submoduleInit(tab.repoRoot),
          );
        }
      },
      onSubmodulesUpdate: () {
        if (tab != null) {
          controller.runCommand(
            tab,
            () => controller.gitService.submoduleUpdate(
              tab.repoRoot,
              init: true,
              recursive: true,
            ),
          );
        }
      },
      onSubmodulesSync: () {
        if (tab != null) {
          controller.runCommand(
            tab,
            () => controller.gitService.submoduleSync(tab.repoRoot),
          );
        }
      },
      onPatchTools: () {
        if (tab != null) PatchToolsDialog.show(context, controller: controller, tab: tab);
      },
      onArchive: () {
        if (tab != null) ArchiveDialog.show(context, controller: controller, tab: tab);
      },
      onGrep: () {
        if (tab != null) GrepDialog.show(context, controller: controller, tab: tab);
      },
      onLfs: () {
        if (tab != null) LfsDialog.show(context, controller: controller, tab: tab);
      },
      onSparseCheckout: () {
        if (tab != null) {
          SparseCheckoutDialog.show(context, controller: controller, tab: tab);
        }
      },
      onRepoSettings: () {
        if (tab != null) RepoConfigDialog.show(context, controller: controller, tab: tab);
      },
      onEditGitignore: () async {
        if (tab == null) return;
        final exists = await File('${tab.repoRoot}/.gitignore').exists();
        await controller.openFileEditor(
          tab,
          '.gitignore',
          initialText: exists ? null : '# Add ignore patterns\n',
        );
      },
      onMergeToolConfig: () => showMergeToolDialog(context, controller),
      onPullRequests: () {
        if (tab != null) controller.togglePullRequestsView(tab);
      },
      onCreatePullRequest: () {
        if (tab != null) {
          CreatePullRequestDialog.show(
            context,
            controller: controller,
            tab: tab,
          );
        }
      },
      onHostingIssues: () {
        if (tab != null) {
          controller.togglePullRequestsView(tab, issues: true);
        }
      },
      onOpenRepoInBrowser: () {
        final p = tab?.hostingProvider;
        final r = tab?.remoteUrl;
        if (p != null && r != null) {
          controller.openUrlInBrowser(p.webUrl(r.toRepoRef()));
        }
      },
      onHostingAccount: () {
        final p = tab?.hostingProvider;
        final r = tab?.remoteUrl;
        if (p != null && r != null) {
          HostingAccountDialog.show(
            context,
            controller: controller,
            provider: p,
            host: r.host,
            tab: tab,
          );
        }
      },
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
      onDiagnostics: _showDiagnostics,
      onSearchActions: _openActionSearch,
    );
  }

  ToolbarActions _toolbarActions() {
    final tab = controller.activeTab;
    return ToolbarActions(
      onOpenRepository: _openRepository,
      onClone: _openClone,
      onFetch: () {
        if (tab != null) _runFetch(tab);
      },
      onFetchAll: () {
        if (tab != null) _runFetch(tab, all: true);
      },
      onFetchPrune: () {
        if (tab != null) _runFetch(tab, prune: true);
      },
      onFetchOptions: () {
        if (tab != null) _openFetchOptions(tab);
      },
      onPull: () {
        if (tab != null) _runPull(tab);
      },
      onPullRebase: () {
        if (tab != null) _runPull(tab, mode: PullMode.rebase);
      },
      onPullFfOnly: () {
        if (tab != null) _runPull(tab, mode: PullMode.ffOnly);
      },
      onPullOptions: () {
        if (tab != null) _openPullOptions(tab);
      },
      onPush: () {
        if (tab != null) _runPush(tab);
      },
      onPushForceWithLease: () {
        if (tab != null) _confirmAndForcePush(tab);
      },
      onPushTags: () {
        if (tab != null) _runPush(tab, tags: true);
      },
      onPushOptions: () {
        if (tab != null) _openPushOptions(tab);
      },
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
      onBranch: () {
        if (tab != null) {
          BranchQuickSwitcherDialog.show(context, controller: controller, tab: tab);
        }
      },
      onMerge: () {
        if (tab != null) MergeDialog.show(context, controller: controller, tab: tab);
      },
      onRebase: () {
        if (tab != null) RebaseDialog.show(context, controller: controller, tab: tab);
      },
      onStash: () {
        if (tab != null) StashDialog.show(context, controller: controller, tab: tab);
      },
      onGraph: () {
        if (tab != null) controller.toggleLogView(tab);
      },
    );
  }

  void _openActionSearch() {
    final tab = controller.activeTab;
    showActionSearch(context, [
      ...flattenAppMenu(
        buildAppMenuModel(
          controller: controller,
          windowService: _windowService,
          actions: _menuActions(),
        ),
      ),
      ...buildExtraSearchItems(
        context: context,
        controller: controller,
        windowService: _windowService,
        onOpenSettingsPage: (page) => _openSettings(initialPage: page),
        onBisectAction: (action) {
          if (tab != null) _handleBisectAction(tab, action);
        },
      ),
    ]);
  }

  Map<ShortcutActivator, VoidCallback> _shortcutBindings(bool isMac) {
    final s = controller.shortcuts;
    final tab = controller.activeTab;
    final out = <ShortcutActivator, VoidCallback>{
      // Not configurable: Esc also closes dialogs and menus.
      const SingleActivator(LogicalKeyboardKey.escape): () {
        if (controller.diffExpanded) {
          controller.setDiffExpanded(false);
        }
      },
    };
    void bind(AppShortcutAction action, VoidCallback fn) {
      for (final kb in s.of(action)) {
        out[kb.activator(isMacOs: isMac)] = fn;
      }
    }

    bind(AppShortcutAction.searchActions, _openActionSearch);
    bind(AppShortcutAction.showShortcuts, _showShortcuts);
    bind(AppShortcutAction.settings, _openSettings);
    bind(AppShortcutAction.quit, () => _windowService.close());
    bind(AppShortcutAction.newTab, controller.openNewTab);
    bind(AppShortcutAction.openRepository, _openRepository);
    bind(AppShortcutAction.initRepository, _initRepository);
    bind(
      AppShortcutAction.openReviewPatch,
      () => pickAndShowReviewPatch(context, controller),
    );
    bind(AppShortcutAction.clone, _openClone);
    bind(
      AppShortcutAction.closeTab,
      () => controller.closeTab(controller.activeIndex),
    );
    bind(AppShortcutAction.nextTab, controller.selectNextTab);
    bind(AppShortcutAction.previousTab, controller.selectPreviousTab);
    bind(AppShortcutAction.moveTabLeft, () {
      if (controller.activeIndex > 0) {
        controller.moveTab(controller.activeIndex, controller.activeIndex - 1);
      }
    });
    bind(AppShortcutAction.moveTabRight, () {
      if (controller.activeIndex < controller.entries.length - 1) {
        controller.moveTab(controller.activeIndex, controller.activeIndex + 1);
      }
    });
    bind(AppShortcutAction.refresh, controller.refreshActive);
    bind(AppShortcutAction.toggleDirectoriesPane, controller.toggleLeftPane);
    bind(AppShortcutAction.toggleInspectorPane, controller.toggleInspectorPane);
    bind(AppShortcutAction.toggleExpandedDiff, controller.toggleDiffExpanded);
    bind(AppShortcutAction.toggleConsole, controller.toggleConsole);
    bind(AppShortcutAction.toggleTerminal, controller.toggleTerminal);
    if (tab != null) {
      bind(AppShortcutAction.selectAll, () => controller.selectAllFiles(tab));
      bind(AppShortcutAction.clearSelection, () => controller.clearSelection(tab));
      bind(AppShortcutAction.copySelectedPaths, () {
        if (tab.selectedPaths.isNotEmpty) {
          Clipboard.setData(
            ClipboardData(text: tab.selectedPaths.join('\n')),
          );
          DesktopUtils.showToast(
            context,
            'Copied ${tab.selectedPaths.length} path(s).',
          );
        }
      });
      bind(AppShortcutAction.fetch, () => _runFetch(tab));
      bind(AppShortcutAction.pull, () => _runPull(tab));
      bind(AppShortcutAction.push, () => _runPush(tab));
      bind(
        AppShortcutAction.switchBranch,
        () => BranchQuickSwitcherDialog.show(
          context,
          controller: controller,
          tab: tab,
        ),
      );
      bind(
        AppShortcutAction.merge,
        () => MergeDialog.show(context, controller: controller, tab: tab),
      );
      bind(
        AppShortcutAction.stash,
        () => StashDialog.show(context, controller: controller, tab: tab),
      );
      bind(AppShortcutAction.graph, () => controller.toggleLogView(tab));
      bind(AppShortcutAction.log, controller.showHistory);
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
      bind(AppShortcutAction.discardSelected, () async {
        if (tab.selectedPaths.isEmpty) return;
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
      });
    }
    return out;
  }

  /// Rebuilds only when the active tab or its selected paths change,
  /// keeping chrome menus/toolbar in sync without rebuilding on every tick.
  Widget _selectionAware(WidgetBuilder builder) {
    return SelectorBuilder<Object?>(
      listenable: controller.fileChanges,
      selector: () => (
        controller.activeTab,
        controller.activeTab?.selectedPaths.length,
      ),
      builder: builder,
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([controller.chromeChanges, _windowService]),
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
          // Keeps the keyboard below the shortcuts when the focused widget
          // goes away, e.g. a terminal hidden with its own shortcut.
          child: FocusScope(
            autofocus: true,
            child: WindowResizeFrame(
              windowService: _windowService,
              child: ContextMenuHost(
                child: Scaffold(
                  body: Column(
                    children: [
                      _selectionAware(
                        (_) => WindowTitleBar(
                          controller: controller,
                          windowService: _windowService,
                          menuActions: menuActions,
                          toolbarActions: toolbarActions,
                          onSettings: menuActions.onSettings,
                        ),
                      ),
                      if (controller.toolbarOnOwnRow)
                        _selectionAware(
                          (_) => TopToolbar(
                            controller: controller,
                            actions: toolbarActions,
                          ),
                        ),
                      WorkspaceTabBar(
                        controller: controller,
                        newTabShortcutLabel: newTabLabel,
                      ),
                      Expanded(child: _buildBody()),
                      // Repository and diff tabs render their own status bar.
                      if (controller.activeTab == null &&
                          controller.activeDiffTab == null)
                        DockStatusBar(info: StatusInfo(controller: controller)),
                    ],
                  ),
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
        onCloneRepository: _openClone,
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
        bisectHint: _bisectHints[repo.repoRoot],
        onSearchActions: _openActionSearch,
        onResolveConflicts: (paths) => _openResolveConflicts(repo, paths: paths),
        // Every remote, as the background fetch that may have raised the notice.
        onRetryRemote: () => _runFetch(repo, all: true),
        onFetch: ({remote}) =>
            _runFetch(repo, remote: remote, all: remote == null),
        onOperationAction: (action) => _operationAction(repo, action),
        onBisectAction: (action) => _handleBisectAction(repo, action),
      ),
    };
  }
}

class _RepositoryWorkspace extends StatelessWidget {
  const _RepositoryWorkspace({
    required this.controller,
    required this.tab,
    required this.onResolveConflicts,
    required this.onRetryRemote,
    required this.onFetch,
    required this.onOperationAction,
    required this.onBisectAction,
    required this.onSearchActions,
    this.bisectHint,
  });

  final GitController controller;
  final RepoTabState tab;
  final ValueChanged<List<String>?> onResolveConflicts;
  final VoidCallback onRetryRemote;
  final void Function({String? remote}) onFetch;
  final ValueChanged<String> onOperationAction;
  final ValueChanged<String> onBisectAction;
  final VoidCallback onSearchActions;
  final String? bisectHint;

  @override
  Widget build(BuildContext context) {
    if (controller.showsDiffOnly) return _buildExpandedDiff(context);
    return ValueListenableBuilder<PaneLayout>(
      valueListenable: controller.paneLayoutNotifier,
      builder: (context, layout, _) {
        final stagedCount = tab.files.where((f) => f.isStaged).length;
        return DockLayoutView(
          layout: layout,
          onMovePane: (pane, target, {index}) =>
              controller.movePane(pane, target, index: index),
          onSelectPane: controller.selectPane,
          onMinimizePane: controller.minimizePane,
          onShowOnlyPane: controller.showOnlyPane,
          onSetDockSize: controller.setDockSize,
          onToggleDock: controller.toggleDock,
          statusInfo: StatusInfo(controller: controller),
          labelChanges: controller.logChanges,
          labelBuilder: (pane) => switch (pane) {
            DockPane.commit => 'Commit ($stagedCount)',
            DockPane.console => 'Console (${tab.commandLog.length})',
            _ => pane.label,
          },
          paneBuilder: (pane) => switch (pane) {
            DockPane.project => DirectoryTreePane(
              controller: controller,
              tab: tab,
            ),
            DockPane.refs => RefsSidebarPane(
              controller: controller,
              tab: tab,
              onFetch: onFetch,
            ),
            DockPane.diff => DiffPane(
              controller: controller,
              tab: tab,
              isDiffExpanded: false,
              onToggleDiffExpand: controller.toggleDiffExpanded,
            ),
            DockPane.commit => CommitPane(
              controller: controller,
              tab: tab,
            ),
            DockPane.history => HistoryPane(
              controller: controller,
              tab: tab,
            ),
            DockPane.blame => BlamePane(
              controller: controller,
              tab: tab,
              onJumpToCommit: (sha) => controller.openLogAtCommit(tab, sha),
            ),
            DockPane.console => ConsolePane(controller: controller, tab: tab),
            DockPane.terminal => TerminalPane(
              key: ObjectKey(tab),
              controller: controller,
              tab: tab,
              onSearchActions: onSearchActions,
            ),
          },
          center: _buildCenter(context),
        );
      },
    );
  }

  /// The expanded diff alone, with its own status bar and no docks.
  Widget _buildExpandedDiff(BuildContext context) {
    final files = tab.filteredFiles;
    final idx = files.indexWhere((e) => e.path == tab.focusedPath);
    final canPrev = files.isNotEmpty && idx > 0;
    final canNext =
        files.isNotEmpty && (idx == -1 || idx < files.length - 1);
    void stepFile(int delta) {
      if (files.isEmpty) return;
      final nextIdx = idx == -1
          ? 0
          : (idx + delta).clamp(0, files.length - 1);
      controller.selectFile(tab, files[nextIdx].path);
    }

    return Container(
      key: const Key('expanded_diff_workspace'),
      color: Theme.of(context).cardColor,
      child: DiffPane(
        controller: controller,
        tab: tab,
        isDiffExpanded: true,
        onToggleDiffExpand: controller.toggleDiffExpanded,
        onPreviousFile: canPrev ? () => stepFile(-1) : null,
        onNextFile: canNext ? () => stepFile(1) : null,
      ),
    );
  }

  /// The area between the docks, which stay put in the graph and PR views.
  Widget _buildCenter(BuildContext context) {
    if (tab.showPullRequestsView) {
      return PullRequestsView(
        key: ValueKey('prs_${tab.repoRoot}_${tab.pullRequestsInitialIssues}'),
        controller: controller,
        tab: tab,
        initialShowIssues: tab.pullRequestsInitialIssues,
        onClose: () => controller.togglePullRequestsView(
          tab,
          issues: tab.pullRequestsInitialIssues,
        ),
      );
    }

    if (tab.showLogView) {
      return LogGraphView(
        controller: controller,
        tab: tab,
        initialCommitSha: tab.logJumpSha,
        onClose: () => controller.toggleLogView(tab),
      );
    }

    return Column(
            children: [
              OperationBanner(
                controller: controller,
                tab: tab,
                bisectHint: bisectHint,
                onResolveAll: () => onResolveConflicts(null),
                onContinue: () => onOperationAction('continue'),
                onSkip: () => onOperationAction('skip'),
                onAbort: () => onOperationAction('abort'),
                onBisectGood: () => onBisectAction('good'),
                onBisectBad: () => onBisectAction('bad'),
                onBisectSkip: () => onBisectAction('skip'),
                onBisectReset: () => onBisectAction('reset'),
              ),
              if (tab.lastError != null)
                Padding(
                  padding: const EdgeInsets.all(8),
                  child: tab.lastErrorDetails != null
                      ? ErrorDetails.fromException(
                          error: tab.lastErrorDetails!,
                          onDismiss: () {
                            tab.lastError = null;
                            controller.fileChanges.fire();
                          },
                        )
                      : ErrorDetails(
                          message: tab.lastError!,
                          onDismiss: () {
                            tab.lastError = null;
                            controller.fileChanges.fire();
                          },
                        ),
                ),
              Expanded(
                child: FileStatusTable(
                  controller: controller,
                  tab: tab,
                  onStageLines: (file) => showStageLines(
                    context,
                    controller: controller,
                    tab: tab,
                    file: file,
                  ),
                  onResolveConflict: (paths) => onResolveConflicts(paths),
                  onRetryRemote: onRetryRemote,
                  // SVN parity: double-click shows the file's diff in the
                  // expanded (diff-only) workspace, not in a new tab.
                  onShowDiffFullScreen: (file) {
                    controller.selectFile(tab, file.path);
                    controller.setDiffExpanded(true);
                  },
                ),
              ),
            ],
    );
  }
}
