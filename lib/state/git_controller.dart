import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:smart_vcs_kit/smart_vcs_kit.dart';

import '../hosting/github/gh_provider.dart';
import '../hosting/gitlab/glab_provider.dart';
import '../hosting/hosting_provider.dart';
import '../hosting/provider_registry.dart';
import '../hosting/remote_url.dart';
import '../models/conflict_models.dart';
import '../models/git_models.dart';
import '../models/session_models.dart';
import '../models/shortcut_models.dart';
import '../models/toolbar_models.dart';
import '../services/git_credentials.dart';
import '../services/git_exception.dart';
import '../services/git_executable.dart';
import '../services/git_runner.dart';
import '../services/git_service.dart';
import '../services/git_service_advanced.dart';
import '../services/preferences_service.dart';
import '../services/review_export.dart';
import '../services/terminal_session.dart';
import '../models/dock_panes.dart';
import 'diff_tab_state.dart';
import 'repo_tree.dart';

export '../models/session_models.dart';
export '../services/git_credentials.dart' show GitAuthCredential, RemoteEndpoint;
export '../models/dock_panes.dart';
export 'diff_tab_state.dart';

typedef GitAuthPromptCallback = Future<GitAuthCredential?> Function(
  String remoteKey,
  GitException error,
);

typedef GitHostKeyPromptCallback = Future<bool> Function(
  String host,
  String? knownHostsLines,
  GitException error,
);

enum LeftPaneMode { files, refs }

enum InspectorTab { diff, commit, history, blame }

enum FileSortColumn { status, name, path, commit }

/// Asks whether unsaved edits in [editors] may be discarded.
typedef DiscardEditorsCallback = Future<bool> Function(
  List<FileEditorState> editors,
);

/// Asks whether the commands still running in the terminals of [repos] may be
/// stopped.
typedef StopTerminalsCallback = Future<bool> Function(List<RepoTabState> repos);

/// Discriminated wrapper for workspace tabs (repo, editor, diff, or welcome).
sealed class WorkspaceTabEntry {
  const WorkspaceTabEntry();
}

final class WelcomeTabEntry extends WorkspaceTabEntry {
  WelcomeTabEntry();
}

final class RepoTabEntry extends WorkspaceTabEntry {
  RepoTabEntry(this.repo);
  final RepoTabState repo;
}

final class EditorTabEntry extends WorkspaceTabEntry {
  EditorTabEntry(this.editor);
  final FileEditorState editor;
}

final class DiffTabEntry extends WorkspaceTabEntry {
  DiffTabEntry(this.diff);
  final DiffTabState diff;
}

/// State for an open repository workspace tab.
class RepoTabState {
  RepoTabState({
    required this.repoRoot,
    this.gitDirPath,
    this.branchStatus = const GitBranchStatus(),
    this.files = const [],
    this.operationState = RepoOperationState.none,
    this.refs = const [],
    this.selectedDirPath = '',
    this.includeSubdirectories = true,
    this.filter = GitStatusFilter.changes,
    this.searchQuery = '',
    this.sortColumn = FileSortColumn.status,
    this.sortAscending = true,
    Set<String>? selectedPaths,
    this.focusedPath,
    this.isRefreshing = false,
    this.isBusy = false,
    this.showLogView = false,
    this.logJumpSha,
    this.commitMessageDraft = '',
    this._lastError,
    this.lastErrorDetails,
    this.offlineNotice,
  }) : selectedPaths = selectedPaths ?? {};

  final String repoRoot;
  String? gitDirPath;
  GitBranchStatus branchStatus;
  List<GitFileStatus> files;
  RepoOperationState operationState;
  List<GitRef> refs;

  String selectedDirPath;
  bool includeSubdirectories;
  GitStatusFilter filter;
  String searchQuery;
  FileSortColumn sortColumn;
  bool sortAscending;
  final Set<String> selectedPaths;
  Set<String> contextMenuPaths = const {};
  String? focusedPath;
  bool isRefreshing;
  bool isBusy;
  bool showLogView;
  String? logJumpSha;
  String commitMessageDraft;
  String? _lastError;

  /// Structured error details when the last error was a [GitException] (PLAN D3).
  GitException? lastErrorDetails;

  /// Short message for the last error (kept as `String?` for existing callers).
  String? get lastError => lastErrorDetails?.message ?? _lastError;
  set lastError(String? value) {
    _lastError = value;
    if (value == null) lastErrorDetails = null;
  }

  /// Stores a structured [GitException] when available, or plain text otherwise.
  void setError(Object error) {
    if (error is GitException) {
      lastErrorDetails = error;
      _lastError = error.message;
    } else {
      lastErrorDetails = null;
      _lastError = error.toString();
    }
  }

  /// Git/hosting commands run in this repository, oldest first (console pane).
  final List<CommandLogEntry> commandLog = [];

  /// The terminal pane's shell, once it has been opened.
  RepoTerminal? terminal;

  String? offlineNotice;

  /// Set when the user closes [offlineNotice]: background fetches then stay
  /// quiet until the remote responds or the user contacts it again.
  bool offlineNoticeDismissed = false;

  /// Optional cached combined diff paths when viewing multiple files.
  List<String>? combinedDiffPaths;

  /// Whether auto-fetch failed on this repository (shows badge on branch chip).
  bool autoFetchFailed = false;

  /// True while the background focus/file watcher should reload the diff.
  bool focusedDiffStale = false;

  /// Hosting integration state for this repository (Phase 14).
  RemoteUrl? remoteUrl;
  HostingProvider? hostingProvider;
  AuthStatus? hostingAuthStatus;
  CliAvailability? hostingCli;
  CiCheckState headCiState = CiCheckState.unknown;
  bool showPullRequestsView = false;
  bool pullRequestsInitialIssues = false;
  List<ChangeRequest> cachedChangeRequests = const [];
  String? hostingOfflineNotice;

  DateTime? lastIndexMtime;
  DateTime? lastHeadMtime;
  List<String> knownDirectoryPaths = const [];

  String get name => p.basename(repoRoot);
  String get displayName => name;

  /// Whether there are changes and every one of them is fully staged.
  /// Unchanged files (listed by the "All files" filter) don't count.
  bool get allChangesStaged {
    var any = false;
    for (final f in files) {
      if (!f.isStaged && !f.isUnstaged && !f.isConflicted) continue;
      if (f.stageState != true) return false;
      any = true;
    }
    return any;
  }

  GitFileStatus? entryFor(String path) {
    for (final f in files) {
      if (f.path == path) return f;
    }
    return null;
  }

  List<GitFileStatus> get filteredFiles {
    final q = searchQuery.trim().toLowerCase();
    final dirPrefix = selectedDirPath.isEmpty ? '' : '$selectedDirPath/';
    final result = files.where((f) {
      if (dirPrefix.isNotEmpty) {
        final norm = f.path.replaceAll('\\', '/');
        if (!norm.startsWith(dirPrefix)) return false;
        if (!includeSubdirectories) {
          final rest = norm.substring(dirPrefix.length);
          if (rest.contains('/')) return false;
        }
      }
      if (q.isNotEmpty && !f.path.toLowerCase().contains(q)) return false;
      return switch (filter) {
        GitStatusFilter.changes => !f.isIgnored,
        GitStatusFilter.staged => f.isStaged,
        GitStatusFilter.unstaged => f.isUnstaged,
        GitStatusFilter.untracked => f.isUntracked,
        GitStatusFilter.conflicted => f.isConflicted,
        GitStatusFilter.ignored => f.isIgnored,
        GitStatusFilter.all => true,
      };
    }).toList();

    result.sort((a, b) {
      final cmp = switch (sortColumn) {
        FileSortColumn.status => a.xyBadge.compareTo(b.xyBadge),
        FileSortColumn.name => p
            .basename(a.path)
            .toLowerCase()
            .compareTo(p.basename(b.path).toLowerCase()),
        FileSortColumn.path =>
          a.path.toLowerCase().compareTo(b.path.toLowerCase()),
        FileSortColumn.commit => 0,
      };
      return sortAscending ? cmp : -cmp;
    });
    return result;
  }

  RepoTreeNode get directoryTree => buildRepoTree(
    name,
    files,
    knownDirectoryPaths: knownDirectoryPaths,
  );
}

/// A listenable that can be fired from outside (one change "channel").
class ChangeSignal extends ChangeNotifier {
  void fire() => notifyListeners();
}

/// Central application controller managing workspace tabs (repositories,
/// editors, diffs, welcome pages), preferences, shortcuts, fonts, session
/// persistence, command logging, and `.git` mtime polling.
class GitController extends ChangeNotifier {
  GitController({
    GitService? gitService,
    PreferencesService? prefs,
    this._credentials,
    ProviderRegistry? hostingRegistry,
    this._terminalLauncher = launchPty,
  }) : _prefs = prefs,
       hostingRegistry = hostingRegistry ?? ProviderRegistry() {
    _gitService =
        gitService ??
        GitService(
          runner: GitRunner(onCommandLogged: addCommandLog),
        );
    if (this.hostingRegistry.providers.isEmpty) {
      this.hostingRegistry.register(
        GhProvider(onCommandLogged: addCommandLog),
      );
      this.hostingRegistry.register(
        GlabProvider(onCommandLogged: addCommandLog),
      );
    }
    if (prefs != null) {
      _loadPreferences(prefs);
    }
    _startPollTimer();
  }

  late final GitService _gitService;
  GitService get gitService => _gitService;

  final ProviderRegistry hostingRegistry;
  final TerminalLauncher _terminalLauncher;

  final PreferencesService? _prefs;
  GitCredentials? _credentials;
  GitCredentials get credentials => _credentials ??= GitCredentials(
    supportDir: _defaultSupportDir(),
  );
  Timer? _pollTimer;
  Timer? _sessionSaveTimer;
  Timer? _paneLayoutSaveTimer;
  final Map<String, Timer> _autoFetchTimers = {};
  final Map<String, GitAuthCredential> _sessionCredentials = {};
  final Map<String, Future<GitAuthCredential?>> _pendingAuthPrompts = {};
  bool _sessionTrackingEnabled = false;
  bool _isDisposed = false;

  /// Optional callback invoked before closing dirty editor tabs.
  DiscardEditorsCallback? confirmDiscardEditors;

  /// Optional callback invoked before closing tabs with a busy terminal.
  StopTerminalsCallback? confirmStopTerminals;

  /// Interactive prompt shown when a user-initiated remote command fails auth.
  GitAuthPromptCallback? authPromptCallback;

  /// Interactive prompt shown when an SSH key requires a passphrase.
  GitAuthPromptCallback? sshPassphrasePromptCallback;

  /// Interactive prompt shown when an SSH host key is unknown.
  GitHostKeyPromptCallback? hostKeyPromptCallback;

  static String _defaultSupportDir() {
    if (Platform.isWindows) {
      final base =
          Platform.environment['APPDATA'] ?? Directory.systemTemp.path;
      return p.join(base, 'SmartGitClient');
    }
    if (Platform.isMacOS) {
      final home = Platform.environment['HOME'] ?? Directory.systemTemp.path;
      return p.join(home, 'Library', 'Application Support', 'SmartGitClient');
    }
    final xdg = Platform.environment['XDG_CONFIG_HOME'];
    final home = Platform.environment['HOME'] ?? Directory.systemTemp.path;
    return p.join(
      (xdg != null && xdg.isNotEmpty) ? xdg : p.join(home, '.config'),
      'smart_git_client',
    );
  }

  // ---------------------------------------------------------------------------
  // Workspace tabs
  // ---------------------------------------------------------------------------

  final List<WorkspaceTabEntry> _entries = [];
  List<WorkspaceTabEntry> get entries => List.unmodifiable(_entries);

  /// Adds already-loaded repository tabs without running Git.
  @visibleForTesting
  void debugAddRepoTabs(List<RepoTabState> repos) {
    _entries.addAll(repos.map(RepoTabEntry.new));
    _activeIndex = _entries.length - 1;
  }

  /// Repository tabs currently open (convenience list for callers/tests).
  List<RepoTabState> get tabs => [
    for (final e in _entries)
      if (e is RepoTabEntry) e.repo,
  ];

  int _activeIndex = -1;
  int get activeIndex => _activeIndex;
  int get activeTabIndex => _activeIndex;

  WorkspaceTabEntry? get activeEntry =>
      (_activeIndex >= 0 && _activeIndex < _entries.length)
          ? _entries[_activeIndex]
          : null;

  RepoTabState? get activeTab {
    final e = activeEntry;
    return e is RepoTabEntry ? e.repo : null;
  }

  FileEditorState? get activeEditor {
    final e = activeEntry;
    return e is EditorTabEntry ? e.editor : null;
  }

  DiffTabState? get activeDiffTab {
    final e = activeEntry;
    return e is DiffTabEntry ? e.diff : null;
  }

  RepoTabState? repoTabAt(int index) {
    if (index < 0 || index >= _entries.length) return null;
    final e = _entries[index];
    return e is RepoTabEntry ? e.repo : null;
  }

  FileEditorState? editorAt(int index) {
    if (index < 0 || index >= _entries.length) return null;
    final e = _entries[index];
    return e is EditorTabEntry ? e.editor : null;
  }

  DiffTabState? diffTabAt(int index) {
    if (index < 0 || index >= _entries.length) return null;
    final e = _entries[index];
    return e is DiffTabEntry ? e.diff : null;
  }

  Object tabKey(int index) {
    if (index < 0 || index >= _entries.length) return index;
    return switch (_entries[index]) {
      WelcomeTabEntry entry => entry,
      RepoTabEntry(:final repo) => repo,
      EditorTabEntry(:final editor) => editor,
      DiffTabEntry(:final diff) => diff.key,
    };
  }

  String tabTitle(int index) {
    if (index < 0 || index >= _entries.length) return '';
    return switch (_entries[index]) {
      WelcomeTabEntry() => 'New Tab',
      RepoTabEntry(:final repo) => repo.name,
      EditorTabEntry(:final editor) => editor.displayName,
      DiffTabEntry(:final diff) => diff.title,
    };
  }

  String? tabTooltip(int index) {
    if (index < 0 || index >= _entries.length) return null;
    return switch (_entries[index]) {
      WelcomeTabEntry() => 'New Tab',
      RepoTabEntry(:final repo) => repo.repoRoot,
      EditorTabEntry(:final editor) => editor.fullPath,
      DiffTabEntry(:final diff) => diff.description,
    };
  }

  // ---------------------------------------------------------------------------
  // Command log & Git binary info
  // ---------------------------------------------------------------------------


  GitVersion? _gitVersion;
  GitVersion? get gitVersion => _gitVersion;

  Future<void> initialize() async {
    await detectGitVersion();
  }

  Future<void> detectGitVersion() async {
    try {
      final res = await _gitService.runner.run(const ['--version']);
      _gitVersion = GitVersion.parse(res.stdout);
      _notify();
    } catch (_) {
      _gitVersion = null;
      _notify();
    }
  }

  /// Records [entry] in the console log of the repository it ran in. Each
  /// repository has its own log; commands outside any open one are dropped.
  void addCommandLog(CommandLogEntry entry) {
    final log = _tabForDirectory(entry.workingDirectory)?.commandLog;
    if (log == null) return;
    log.add(entry);
    if (log.length > 300) log.removeAt(0);
    _notify(logs: true);
  }

  /// The open repository containing [dir] (the innermost one when nested).
  RepoTabState? _tabForDirectory(String? dir) {
    if (dir == null) return null;
    RepoTabState? best;
    for (final tab in tabs) {
      final root = tab.repoRoot;
      if (!p.equals(root, dir) && !p.isWithin(root, dir)) continue;
      if (best == null || root.length > best.repoRoot.length) best = tab;
    }
    return best;
  }

  void clearCommandLog(RepoTabState tab) {
    tab.commandLog.clear();
    _notify(logs: true);
  }

  // ---------------------------------------------------------------------------
  // Recent items, session, appearance & chrome state
  // ---------------------------------------------------------------------------

  List<RecentRepository> _recentRepositories = [];
  List<RecentRepository> get recentRepositories =>
      List.unmodifiable(_recentRepositories);

  List<String> _recentCommitMessages = [];
  List<String> get recentCommitMessages =>
      List.unmodifiable(_recentCommitMessages);

  List<String> _recentCloneUrls = [];
  List<String> get recentCloneUrls => List.unmodifiable(_recentCloneUrls);

  String? _defaultCloneDir;
  String? get defaultCloneDir => _defaultCloneDir;

  bool _autoFetchEnabled = true;
  bool get autoFetchEnabled => _autoFetchEnabled;

  int _autoFetchIntervalMinutes = 10;
  int get autoFetchIntervalMinutes => _autoFetchIntervalMinutes;

  PullMode _pullMode = PullMode.merge;
  PullMode get pullMode => _pullMode;

  bool _autostash = false;
  bool get autostash => _autostash;

  bool _pruneOnFetch = true;
  bool get pruneOnFetch => _pruneOnFetch;

  bool _fetchTags = true;
  bool get fetchTags => _fetchTags;

  bool _pushAutoSetupRemote = true;
  bool get pushAutoSetupRemote => _pushAutoSetupRemote;

  bool _confirmBeforePush = true;
  bool get confirmBeforePush => _confirmBeforePush;

  String? _mergeToolCommand;
  String? get mergeToolCommand => _mergeToolCommand;

  String _mergeConflictStyle = 'zdiff3';
  String get mergeConflictStyle => _mergeConflictStyle;

  bool _rerereEnabled = false;
  bool get rerereEnabled => _rerereEnabled;

  bool _autoOpenConflictResolver = true;
  bool get autoOpenConflictResolver => _autoOpenConflictResolver;

  bool _diffIgnoreWhitespace = false;
  bool get diffIgnoreWhitespace => _diffIgnoreWhitespace;

  int _diffContextLines = 3;
  int get diffContextLines => _diffContextLines;

  bool _diffWordDiff = false;
  bool get diffWordDiff => _diffWordDiff;

  bool _renameDetection = true;
  bool get renameDetection => _renameDetection;

  /// Diff options from user preferences for DISPLAY diffs only.
  /// Do NOT pass these to diffs used to build patches for staging/unstaging/discarding.
  ({
    bool ignoreWhitespace,
    int contextLines,
    bool wordDiff,
    bool renameDetection,
  })
  get displayDiffOptions => (
    ignoreWhitespace: _diffIgnoreWhitespace,
    contextLines: _diffContextLines,
    wordDiff: _diffWordDiff,
    renameDetection: _renameDetection,
  );

  String _untrackedFilesMode = 'all';
  String get untrackedFilesMode => _untrackedFilesMode;

  bool _showSubmoduleChanges = true;
  bool get showSubmoduleChanges => _showSubmoduleChanges;

  int _logPageSize = 500;
  int get logPageSize => _logPageSize;

  bool _graphTopoOrder = true;
  bool get graphTopoOrder => _graphTopoOrder;

  bool _showRemoteBranchesInGraph = true;
  bool get showRemoteBranchesInGraph => _showRemoteBranchesInGraph;

  bool _relativeDates = true;
  bool get relativeDates => _relativeDates;

  bool _signOffDefault = false;
  bool get signOffDefault => _signOffDefault;

  int _subjectLengthGuide = 50;
  int get subjectLengthGuide => _subjectLengthGuide;

  bool _showCommitAndPush = true;
  bool get showCommitAndPush => _showCommitAndPush;

  MergeMethod _hostingDefaultMergeMethod = MergeMethod.squash;
  MergeMethod get hostingDefaultMergeMethod => _hostingDefaultMergeMethod;

  bool _hostingDeleteBranchAfterMerge = false;
  bool get hostingDeleteBranchAfterMerge => _hostingDeleteBranchAfterMerge;

  bool _hostingDraftByDefault = false;
  bool get hostingDraftByDefault => _hostingDraftByDefault;

  bool _hostingShowCiOnBranchChip = true;
  bool get hostingShowCiOnBranchChip => _hostingShowCiOnBranchChip;

  String? _customGhPath;
  String? get customGhPath => _customGhPath;

  List<String> _gheHosts = const [];
  List<String> get gheHosts => List.unmodifiable(_gheHosts);

  String? _customGlabPath;
  String? get customGlabPath => _customGlabPath;

  List<String> _gitlabHosts = const [];
  List<String> get gitlabHosts => List.unmodifiable(_gitlabHosts);

  String? get customGitExecutable => _gitService.runner.customExecutablePath;
  String get systemUiFont => _systemUiFont ?? '';
  String get systemMonospaceFont => _systemMonospaceFont ?? '';

  SessionSnapshot? _restorableSession;
  SessionSnapshot? get restorableSession => _restorableSession;
  SessionSnapshot? get pendingSession => _restorableSession;

  ThemeMode _themeMode = ThemeMode.dark;
  ThemeMode get themeMode => _themeMode;

  DiffViewMode _diffViewMode = DiffViewMode.sideBySide;
  DiffViewMode get diffViewMode => _diffViewMode;

  bool _diffExpanded = false;
  bool get diffExpanded => _diffExpanded;

  /// True while the active repository shows only the expanded diff, with no
  /// docks. The graph and pull request views take precedence over it.
  bool get showsDiffOnly {
    final tab = activeTab;
    return _diffExpanded &&
        tab != null &&
        !tab.showLogView &&
        !tab.showPullRequestsView;
  }

  /// Whether the active tab currently shows the docks.
  bool get docksVisible => activeTab != null && !showsDiffOnly;

  MenuBarPlacement _menuBarPlacement = MenuBarPlacement.insideTitleBar;
  MenuBarPlacement get menuBarPlacement => _menuBarPlacement;

  WindowControlsPosition _windowControlsPosition = WindowControlsPosition.auto;
  WindowControlsPosition get windowControlsPosition => _windowControlsPosition;

  bool _useMacOsGlobalMenuBar = false;
  bool get useMacOsGlobalMenuBar => _useMacOsGlobalMenuBar;

  String? _systemUiFont;
  String? _systemMonospaceFont;
  String? _uiFontFamily;
  String? _monospaceFontFamily;
  double _monospaceFontSize = 12.0;

  String? get uiFontFamily => _uiFontFamily;
  String? get monospaceFontFamily => _monospaceFontFamily;
  double get monospaceFontSize => _monospaceFontSize;
  String? get effectiveUiFontFamily =>
      _uiFontFamily ??
      ((_systemUiFont?.trim().isNotEmpty ?? false) ? _systemUiFont : null);
  String? get effectiveMonospaceFontFamily =>
      _monospaceFontFamily ??
      ((_systemMonospaceFont?.trim().isNotEmpty ?? false)
          ? _systemMonospaceFont
          : null);

  /// Pushes the chosen (or system) monospace font into [AppTheme] so every
  /// `AppTheme.monoStyle` user — diffs, blame, editor, hashes — follows it.
  void _syncThemeFonts() {
    AppTheme.configureFonts(
      monospaceFontFamily: effectiveMonospaceFontFamily,
      monospaceFontSize: _monospaceFontSize,
    );
  }

  bool _leftPaneVisible = true;
  bool get leftPaneVisible => _paneLayout.isDockExpandedFor(DockPane.project);

  bool _inspectorPaneVisible = true;
  bool get inspectorPaneVisible =>
      _paneLayout.isDockExpandedFor(dockPaneForInspectorTab(_inspectorTab));

  static DockPane dockPaneForInspectorTab(InspectorTab tab) => switch (tab) {
    InspectorTab.diff => DockPane.diff,
    InspectorTab.commit => DockPane.commit,
    InspectorTab.history => DockPane.history,
    InspectorTab.blame => DockPane.blame,
  };

  static InspectorTab? inspectorTabForDockPane(DockPane pane) => switch (pane) {
    DockPane.diff => InspectorTab.diff,
    DockPane.commit => InspectorTab.commit,
    DockPane.history => InspectorTab.history,
    DockPane.blame => InspectorTab.blame,
    _ => null,
  };

  LeftPaneMode _leftPaneMode = LeftPaneMode.files;
  LeftPaneMode get leftPaneMode => _leftPaneMode;

  PaneLayout<DockPane> _paneLayout = gitPanes.defaults();
  PaneLayout<DockPane> get paneLayout => _paneLayout;
  final ValueNotifier<PaneLayout<DockPane>> paneLayoutNotifier = ValueNotifier(
    gitPanes.defaults(),
  );

  InspectorTab _inspectorTab = InspectorTab.diff;
  InspectorTab get inspectorTab => _inspectorTab;

  /// Whether the console is the visible tab of its dock.
  bool get consoleExpanded =>
      _paneLayout.activePaneIn(_paneLayout.slotOf(DockPane.console)) ==
      DockPane.console;

  /// Whether the terminal is the visible tab of its dock.
  bool get terminalExpanded =>
      _paneLayout.activePaneIn(_paneLayout.slotOf(DockPane.terminal)) ==
      DockPane.terminal;

  bool _toolbarVisible = true;
  bool get toolbarVisible => _toolbarVisible;

  ToolbarStyle _toolbarStyle = ToolbarStyle.iconsAndLabels;
  ToolbarStyle get toolbarStyle => _toolbarStyle;

  ToolbarPlacement _toolbarPlacement = ToolbarPlacement.ownRow;
  ToolbarPlacement get toolbarPlacement => _toolbarPlacement;

  Set<ToolbarItem> _hiddenToolbarItems = const {};
  Set<ToolbarItem> get hiddenToolbarItems => _hiddenToolbarItems;

  bool get toolbarInMenuBar =>
      _toolbarVisible && _toolbarPlacement == ToolbarPlacement.menuBar;
  bool get toolbarOnOwnRow =>
      _toolbarVisible && _toolbarPlacement == ToolbarPlacement.ownRow;
  bool isToolbarItemVisible(ToolbarItem item) =>
      !_hiddenToolbarItems.contains(item);

  bool _showIgnoredFiles = false;
  bool get showIgnoredFiles => _showIgnoredFiles;

  ShortcutMap _shortcuts = const ShortcutMap();
  ShortcutMap get shortcuts => _shortcuts;

  EditorSettings _editorSettings = const EditorSettings();
  EditorSettings get editorSettings => _editorSettings;

  /// (left, right) pane widths, listened to directly by split layout so
  /// dragging a divider doesn't rebuild the whole tree.
  final ValueNotifier<(double, double)> paneWidths = ValueNotifier((240, 420));

  double get leftPaneWidth => paneWidths.value.$1;
  double get rightPaneWidth => paneWidths.value.$2;

  void _loadPreferences(PreferencesService prefs) {
    _recentRepositories = prefs.getRecentRepositories();
    _recentCloneUrls = prefs.getRecentCloneUrls();
    _recentCommitMessages = prefs.getRecentCommitMessages();
    _defaultCloneDir = prefs.getDefaultCloneDir();
    _autoFetchEnabled = prefs.getAutoFetchEnabled();
    _autoFetchIntervalMinutes = prefs.getAutoFetchIntervalMinutes();
    _pullMode = switch (prefs.getPullMode()) {
      'rebase' => PullMode.rebase,
      'ffOnly' => PullMode.ffOnly,
      _ => PullMode.merge,
    };
    _autostash = prefs.getAutostash();
    _pruneOnFetch = prefs.getPruneOnFetch();
    _fetchTags = prefs.getFetchTags();
    _pushAutoSetupRemote = prefs.getPushAutoSetupRemote();
    _confirmBeforePush = prefs.getConfirmBeforePush();
    _mergeToolCommand = prefs.getMergeToolCommand();
    _mergeConflictStyle = prefs.getMergeConflictStyle();
    _rerereEnabled = prefs.getRerereEnabled();
    _syncConflictConfig();
    _autoOpenConflictResolver = prefs.getAutoOpenConflictResolver();
    _diffIgnoreWhitespace = prefs.getDiffIgnoreWhitespace();
    _diffContextLines = prefs.getDiffContextLines();
    _diffWordDiff = prefs.getDiffWordDiff();
    _renameDetection = prefs.getRenameDetection();
    _untrackedFilesMode = prefs.getUntrackedFilesMode();
    _showSubmoduleChanges = prefs.getShowSubmoduleChanges();
    _logPageSize = prefs.getLogPageSize();
    _graphTopoOrder = prefs.getGraphTopoOrder();
    _showRemoteBranchesInGraph = prefs.getShowRemoteBranchesInGraph();
    _relativeDates = prefs.getRelativeDates();
    _signOffDefault = prefs.getSignOffDefault();
    _subjectLengthGuide = prefs.getSubjectLengthGuide();
    _showCommitAndPush = prefs.getShowCommitAndPush();
    _customGhPath = prefs.getCustomGhPath();
    _gheHosts = prefs.getGheHosts();
    _hostingDefaultMergeMethod = MergeMethod.values.firstWhere(
      (m) => m.name == prefs.getHostingDefaultMergeMethod(),
      orElse: () => MergeMethod.squash,
    );
    _hostingDeleteBranchAfterMerge = prefs.getHostingDeleteBranchAfterMerge();
    _hostingDraftByDefault = prefs.getHostingDraftByDefault();
    _hostingShowCiOnBranchChip = prefs.getHostingShowCiOnBranchChip();
    final gh = hostingRegistry.byId('github');
    if (gh != null) {
      gh.customExecutablePath = _customGhPath;
      gh.selfManagedHosts = _gheHosts;
    }
    _customGlabPath = prefs.getCustomGlabPath();
    _gitlabHosts = prefs.getGitlabHosts();
    final glab = hostingRegistry.byId('gitlab');
    if (glab != null) {
      glab.customExecutablePath = _customGlabPath;
      glab.selfManagedHosts = _gitlabHosts;
    }
    _restorableSession = prefs.getLastSession();
    _themeMode = prefs.getThemeMode();
    _diffViewMode = prefs.getDiffViewMode();
    _menuBarPlacement = prefs.getMenuBarPlacement();
    _windowControlsPosition = prefs.getWindowControlsPosition();
    _useMacOsGlobalMenuBar = prefs.getUseMacOsGlobalMenuBar();
    _uiFontFamily = prefs.getUiFontFamily();
    _monospaceFontFamily = prefs.getMonospaceFontFamily();
    _monospaceFontSize = prefs.getMonospaceFontSize();
    _syncThemeFonts();
    _leftPaneVisible = prefs.getLeftPaneVisible();
    _inspectorPaneVisible = prefs.getInspectorPaneVisible();
    _leftPaneMode = prefs.getLeftPaneMode() == 'refs'
        ? LeftPaneMode.refs
        : LeftPaneMode.files;
    final rawLayout = prefs.getPaneLayoutJson();
    if (rawLayout != null && rawLayout.isNotEmpty) {
      try {
        _paneLayout = gitPanes.fromJson(jsonDecode(rawLayout));
      } catch (_) {
        _paneLayout = paneLayoutFromLegacyPrefs(
          leftPaneVisible: _leftPaneVisible,
          inspectorPaneVisible: _inspectorPaneVisible,
          leftPaneMode: _leftPaneMode.name,
        );
      }
    } else {
      _paneLayout = paneLayoutFromLegacyPrefs(
        leftPaneVisible: _leftPaneVisible,
        inspectorPaneVisible: _inspectorPaneVisible,
        leftPaneMode: _leftPaneMode.name,
      );
    }
    _syncLegacyFromLayout();
    _toolbarVisible = prefs.getToolbarVisible();
    _toolbarStyle = prefs.getToolbarStyle();
    _toolbarPlacement = prefs.getToolbarPlacement();
    _hiddenToolbarItems = prefs.getHiddenToolbarItems();
    _showIgnoredFiles = prefs.getShowIgnoredFiles();
    _shortcuts = prefs.getShortcuts();
    _editorSettings = prefs.getEditorSettings();
    _gitService.runner.customExecutablePath = prefs.getCustomGitExecutable();
  }

  Future<void> reloadPreferences() async {
    final prefs = _prefs;
    if (prefs == null) return;
    await prefs.reload();
    _loadPreferences(prefs);
    _notify();
  }

  void updateSystemFonts({String? uiFont, String? monospaceFont}) {
    final changed =
        uiFont != _systemUiFont || monospaceFont != _systemMonospaceFont;
    _systemUiFont = uiFont;
    _systemMonospaceFont = monospaceFont;
    _syncThemeFonts();
    if (changed) _notify();
  }

  void enableSessionTracking() {
    _sessionTrackingEnabled = true;
  }

  void dismissRestorableSession() {
    _restorableSession = null;
    _notify();
  }

  void _startPollTimer() {
    _pollTimer = Timer.periodic(const Duration(seconds: 2), (_) {
      final tab = activeTab;
      if (tab == null || tab.isRefreshing || tab.isBusy) return;
      unawaited(_pollIfChanged(tab));
    });
  }

  Future<void> _pollIfChanged(RepoTabState tab) async {
    final gDir = tab.gitDirPath;
    if (gDir == null) return;
    final idxFile = File(p.join(gDir, 'index'));
    final headFile = File(p.join(gDir, 'HEAD'));
    DateTime? idxMtime;
    DateTime? headMtime;
    try {
      if (idxFile.existsSync()) idxMtime = idxFile.lastModifiedSync();
      if (headFile.existsSync()) headMtime = headFile.lastModifiedSync();
    } catch (_) {
      return;
    }
    if (idxMtime != tab.lastIndexMtime || headMtime != tab.lastHeadMtime) {
      await refreshTab(tab);
    }
  }

  /// Window chrome: tabs, settings, pane layout, busy state, inspector tab.
  final ChangeSignal chromeChanges = ChangeSignal();

  /// File list: entries, tree, filters, selection, commit checks.
  final ChangeSignal fileChanges = ChangeSignal();

  /// Inspector content: diff, history, blame and properties.
  final ChangeSignal inspectorChanges = ChangeSignal();

  /// The Git command console log.
  final ChangeSignal logChanges = ChangeSignal();

  void _syncConflictConfig() {
    _gitService.runner.extraConfig = [
      '-c',
      'merge.conflictStyle=$_mergeConflictStyle',
      '-c',
      'rerere.enabled=$_rerereEnabled',
    ];
  }

  void _notify({
    bool chrome = false,
    bool files = false,
    bool inspector = false,
    bool logs = false,
  }) {
    if (_isDisposed) return;
    final all = !chrome && !files && !inspector && !logs;
    if (all || chrome) chromeChanges.fire();
    if (all || files) fileChanges.fire();
    if (all || inspector) inspectorChanges.fire();
    if (all || logs) logChanges.fire();
    super.notifyListeners();
  }

  @override
  void notifyListeners() {
    if (_isDisposed) return;
    chromeChanges.fire();
    fileChanges.fire();
    inspectorChanges.fire();
    logChanges.fire();
    super.notifyListeners();
  }

  // ---------------------------------------------------------------------------
  // Tab management
  // ---------------------------------------------------------------------------

  void openNewTab() {
    _entries.add(WelcomeTabEntry());
    _activeIndex = _entries.length - 1;
    _notify();
  }

  void showWelcomeTab() {
    final idx = _entries.indexWhere((e) => e is WelcomeTabEntry);
    if (idx >= 0) {
      _activeIndex = idx;
      _notify();
    } else {
      openNewTab();
    }
  }

  /// Opens a repository at [path]. If [path] is inside a repo, opens its root.
  Future<bool> openRepository(String path) async {
    final root = await _gitService.findRepoRoot(path);
    if (root == null) return false;

    final existingIdx = _entries.indexWhere(
      (e) => e is RepoTabEntry && e.repo.repoRoot == root,
    );
    if (existingIdx >= 0) {
      setActiveTab(existingIdx);
      return true;
    }

    final tab = RepoTabState(repoRoot: root);
    // Replace the active Welcome tab when opening from it.
    if (activeEntry is WelcomeTabEntry) {
      _entries[_activeIndex] = RepoTabEntry(tab);
    } else {
      _entries.add(RepoTabEntry(tab));
      _activeIndex = _entries.length - 1;
    }
    await _prefs?.addRecentRepository(root, tab.name);
    if (_prefs != null) {
      _recentRepositories = _prefs.getRecentRepositories();
    }
    _scheduleSaveSession();
    _notify();

    await refreshTab(tab);
    _scheduleAutoFetchForTab(tab);
    return true;
  }

  Future<int> openFolderOrChildren(String path) async {
    if (await openRepository(path)) return 1;
    final dir = Directory(path);
    if (!await dir.exists()) return 0;
    var count = 0;
    await for (final entity in dir.list(followLinks: false)) {
      if (entity is Directory) {
        if (await openRepository(entity.path)) count++;
      }
    }
    return count;
  }

  Future<void> initRepository(
    String path, {
    String initialBranch = 'main',
  }) async {
    await _gitService.init(path, initialBranch: initialBranch);
    await openRepository(path);
  }

  void setActiveTab(int index) {
    if (index < -1 || index >= _entries.length) return;
    _activeIndex = index;
    _scheduleSaveSession();
    _notify();
    final tab = activeTab;
    if (tab != null && (tab.focusedDiffStale || tab.files.isEmpty)) {
      tab.focusedDiffStale = false;
      unawaited(refreshTab(tab));
    }
  }

  void selectNextTab() {
    if (_entries.length < 2) return;
    setActiveTab((_activeIndex + 1) % _entries.length);
  }

  void selectPreviousTab() {
    if (_entries.length < 2) return;
    setActiveTab((_activeIndex - 1 + _entries.length) % _entries.length);
  }

  void moveTab(int oldIndex, int newIndex) {
    if (oldIndex < 0 || oldIndex >= _entries.length) return;
    if (newIndex < 0 || newIndex >= _entries.length) return;
    if (oldIndex == newIndex) return;
    final entry = _entries.removeAt(oldIndex);
    _entries.insert(newIndex, entry);
    if (_activeIndex == oldIndex) {
      _activeIndex = newIndex;
    } else if (oldIndex < _activeIndex && newIndex >= _activeIndex) {
      _activeIndex--;
    } else if (oldIndex > _activeIndex && newIndex <= _activeIndex) {
      _activeIndex++;
    }
    _scheduleSaveSession();
    _notify();
  }

  void bringTabToFront(int index) => moveTab(index, 0);
  void sendTabToBack(int index) => moveTab(index, _entries.length - 1);

  Future<void> closeTab(int index) async {
    if (index < 0 || index >= _entries.length) return;
    final entry = _entries[index];
    if (entry is EditorTabEntry && entry.editor.isDirty) {
      final ok = await (confirmDiscardEditors?.call([entry.editor]) ??
          Future.value(true));
      if (!ok) return;
    }
    if (!await _mayStopTerminals([entry])) return;
    // Tabs may have moved while a confirmation was open.
    index = _entries.indexOf(entry);
    if (index < 0) return;
    if (entry is EditorTabEntry) {
      entry.editor.text.removeListener(_onEditorChanged);
      entry.editor.dispose();
    } else if (entry is RepoTabEntry) {
      _releaseRepo(entry.repo);
    }
    _entries.removeAt(index);
    if (_entries.isEmpty) {
      _entries.add(WelcomeTabEntry());
      _activeIndex = 0;
    } else if (_activeIndex >= _entries.length) {
      _activeIndex = _entries.length - 1;
    } else if (_activeIndex > index) {
      _activeIndex--;
    }
    _scheduleSaveSession();
    _notify();
  }

  /// Repositories whose terminal is still running a command.
  List<RepoTabState> get busyTerminals => [
    for (final t in tabs)
      if (t.terminal?.isBusy ?? false) t,
  ];

  Future<bool> _mayStopTerminals(List<WorkspaceTabEntry> closing) async {
    final busy = [
      for (final t in busyTerminals)
        if (closing.any((e) => e is RepoTabEntry && e.repo == t)) t,
    ];
    if (busy.isEmpty) return true;
    return await (confirmStopTerminals?.call(busy) ?? Future.value(true));
  }

  /// Stops everything that runs on behalf of a repository tab being closed.
  void _releaseRepo(RepoTabState repo) {
    _cancelAutoFetchForRepo(repo.repoRoot);
    repo.terminal?.dispose();
    repo.terminal = null;
    _savedTerminals.remove(repo.repoRoot);
  }

  Future<void> closeOtherTabs(int keepIndex) async {
    if (keepIndex < 0 || keepIndex >= _entries.length) return;
    final toClose = [
      for (var i = 0; i < _entries.length; i++)
        if (i != keepIndex) i,
    ];
    final dirty = [
      for (final i in toClose)
        if (_entries[i] case EditorTabEntry(:final editor) when editor.isDirty)
          editor,
    ];
    if (dirty.isNotEmpty) {
      final ok =
          await (confirmDiscardEditors?.call(dirty) ?? Future.value(true));
      if (!ok) return;
    }
    if (!await _mayStopTerminals([for (final i in toClose) _entries[i]])) {
      return;
    }
    final kept = _entries[keepIndex];
    for (final i in toClose) {
      final entry = _entries[i];
      if (entry is EditorTabEntry) {
        entry.editor.text.removeListener(_onEditorChanged);
        entry.editor.dispose();
      } else if (entry is RepoTabEntry) {
        _releaseRepo(entry.repo);
      }
    }
    _entries
      ..clear()
      ..add(kept);
    _activeIndex = 0;
    _scheduleSaveSession();
    _notify();
  }

  Future<void> closeTabsToRight(int fromIndex) async {
    if (fromIndex < 0 || fromIndex >= _entries.length - 1) return;
    final dirty = [
      for (var i = fromIndex + 1; i < _entries.length; i++)
        if (_entries[i] case EditorTabEntry(:final editor) when editor.isDirty)
          editor,
    ];
    if (dirty.isNotEmpty) {
      final ok =
          await (confirmDiscardEditors?.call(dirty) ?? Future.value(true));
      if (!ok) return;
    }
    if (!await _mayStopTerminals(_entries.sublist(fromIndex + 1))) return;
    for (var i = _entries.length - 1; i > fromIndex; i--) {
      final removed = _entries.removeAt(i);
      if (removed is EditorTabEntry) {
        removed.editor.text.removeListener(_onEditorChanged);
        removed.editor.dispose();
      } else if (removed is RepoTabEntry) {
        _releaseRepo(removed.repo);
      }
    }
    if (_activeIndex >= _entries.length) {
      _activeIndex = _entries.length - 1;
    }
    _scheduleSaveSession();
    _notify();
  }

  Future<void> removeRecentRepository(String path) async {
    await _prefs?.removeRecentRepository(path);
    if (_prefs != null) {
      _recentRepositories = _prefs.getRecentRepositories();
    }
    _notify();
  }

  // ---------------------------------------------------------------------------
  // Built-in File Editor tabs
  // ---------------------------------------------------------------------------

  List<FileEditorState> get unsavedEditors => [
    for (final e in _entries)
      if (e case EditorTabEntry(:final editor) when editor.isDirty) editor,
  ];

  static bool canEditInEditor(GitFileStatus file) =>
      !file.isDirectory && file.worktreeStatus != 'D' && file.indexStatus != 'D';

  void _onEditorChanged() => _notify();

  Future<void> openFileEditor(
    RepoTabState repo,
    String relPath, {
    String? initialText,
  }) async {
    final fullPath = p.normalize(p.join(repo.repoRoot, relPath));
    final existingIdx = _entries.indexWhere(
      (e) => e is EditorTabEntry && e.editor.fullPath == fullPath,
    );
    if (existingIdx >= 0) {
      setActiveTab(existingIdx);
      return;
    }

    final editor = FileEditorState(
      workingCopyRoot: repo.repoRoot,
      relPath: relPath,
    );
    editor.text.addListener(_onEditorChanged);
    _entries.add(EditorTabEntry(editor));
    _activeIndex = _entries.length - 1;
    _scheduleSaveSession();
    _notify();

    if (!await File(fullPath).exists() && initialText != null) {
      editor.openMissingFile(initialText);
    } else {
      await editor.load();
      if (initialText != null) {
        editor.applyUnsavedText(initialText);
      }
    }
    try {
      final baseText = await _gitService.showFile(repo.repoRoot, 'HEAD', relPath);
      editor.setBaseline(baseText, label: 'HEAD', key: 'HEAD:$relPath');
    } catch (_) {}
    _notify();
  }

  Future<bool> saveEditor(
    FileEditorState editor, {
    bool autoSave = false,
  }) async {
    if (!editor.isDirty && !autoSave) return true;
    await editor.save(_editorSettings);
    if (editor.saveError == null) {
      for (final e in _entries) {
        if (e is RepoTabEntry && e.repo.repoRoot == editor.workingCopyRoot) {
          e.repo.focusedDiffStale = true;
          unawaited(refreshTab(e.repo));
        }
      }
      _notify();
      return true;
    }
    _notify();
    return false;
  }

  Future<void> reloadEditor(FileEditorState editor) async {
    await editor.load();
    _notify();
  }

  Future<void> saveAllEditors({bool autoSave = false}) async {
    for (final e in _entries) {
      if (e case EditorTabEntry(:final editor) when editor.isDirty) {
        await saveEditor(editor, autoSave: autoSave);
      }
    }
  }

  // ---------------------------------------------------------------------------
  // Diff tabs
  // ---------------------------------------------------------------------------

  Future<void> openDiffTab(DiffTabState diff) async {
    final existingIdx = _entries.indexWhere(
      (e) => e is DiffTabEntry && e.diff.key == diff.key,
    );
    if (existingIdx >= 0) {
      _entries[existingIdx] = DiffTabEntry(diff);
      setActiveTab(existingIdx);
      return;
    }
    _entries.add(DiffTabEntry(diff));
    _activeIndex = _entries.length - 1;
    _notify();
  }

  Future<void> openWorkingCopyDiffTab(
    RepoTabState tab,
    String relPath, {
    bool staged = false,
  }) async {
    final file = tab.entryFor(relPath);
    Future<DiffTabContent> load() async {
      try {
        final opts = displayDiffOptions;
        final res = staged
            ? await _gitService.diffStaged(
                tab.repoRoot,
                path: relPath,
                ignoreWhitespace: opts.ignoreWhitespace,
                contextLines: opts.contextLines,
                wordDiff: opts.wordDiff,
              )
            : (file?.isUntracked ?? false)
                ? await _gitService.diffUntracked(
                    tab.repoRoot,
                    relPath,
                    contextLines: opts.contextLines,
                  )
                : await _gitService.diffWorktree(
                    tab.repoRoot,
                    path: relPath,
                    ignoreWhitespace: opts.ignoreWhitespace,
                    contextLines: opts.contextLines,
                    wordDiff: opts.wordDiff,
                  );
        String? newText;
        try {
          final f = File(p.join(tab.repoRoot, relPath));
          if (await f.exists()) newText = await f.readAsString();
        } catch (_) {}
        return (
          files: res.files,
          newFileText: newText,
          unversionedPreview: null,
          error: null,
        );
      } catch (e) {
        return (
          files: <DiffFile>[],
          newFileText: null,
          unversionedPreview: null,
          error: e.toString(),
        );
      }
    }

    final diff = DiffTabState(
      key: 'wt:${tab.repoRoot}:${staged ? 'staged' : 'unstaged'}:$relPath',
      title: p.basename(relPath),
      description: '${staged ? 'Staged' : 'Working tree'} diff — $relPath',
      repoRoot: tab.repoRoot,
      content: await load(),
      reload: load,
      onEdit: file != null && canEditInEditor(file)
          ? () => openFileEditor(tab, relPath)
          : null,
    );
    await openDiffTab(diff);
  }

  Future<void> openCombinedDiffTab(
    RepoTabState tab,
    List<String> paths,
  ) async {
    Future<DiffTabContent> load() async {
      try {
        final opts = displayDiffOptions;
        final allFiles = <DiffFile>[];
        for (final path in paths) {
          final res = await _gitService.diffWorktree(
            tab.repoRoot,
            path: path,
            ignoreWhitespace: opts.ignoreWhitespace,
            contextLines: opts.contextLines,
            wordDiff: opts.wordDiff,
          );
          allFiles.addAll(res.files);
        }
        return (
          files: allFiles,
          newFileText: null,
          unversionedPreview: null,
          error: null,
        );
      } catch (e) {
        return (
          files: <DiffFile>[],
          newFileText: null,
          unversionedPreview: null,
          error: e.toString(),
        );
      }
    }

    await openDiffTab(
      DiffTabState(
        key: 'combined:${tab.repoRoot}:${paths.join('|')}',
        title: 'Diff (${paths.length} files)',
        description: 'Combined diff of ${paths.length} selected files',
        repoRoot: tab.repoRoot,
        content: await load(),
        reload: load,
      ),
    );
  }

  Future<void> reloadDiffTab(DiffTabState diff) async {
    final loader = diff.reload;
    if (loader == null) return;
    diff.loading = true;
    _notify();
    diff.content = await loader();
    diff.loading = false;
    _notify();
  }

  // ---------------------------------------------------------------------------
  // Repository refresh & Git actions
  // ---------------------------------------------------------------------------

  Future<void> refreshActive() async {
    final tab = activeTab;
    if (tab != null) await refreshTab(tab);
  }

  Future<void> refreshTab(RepoTabState tab) async {
    tab.isRefreshing = true;
    tab.lastError = null;
    _notify();
    try {
      tab.gitDirPath ??= await _gitService.gitDir(tab.repoRoot);
      final wantIgnored =
          _showIgnoredFiles || tab.filter == GitStatusFilter.ignored;
      final (branch, statusFiles) = await _gitService.status(
        tab.repoRoot,
        untrackedFiles: _untrackedFilesMode,
        showIgnored: wantIgnored,
        ignoreSubmodules: !_showSubmoduleChanges,
      );
      var files = statusFiles;
      if (tab.filter == GitStatusFilter.all) {
        try {
          final lsRes = await _gitService.runner.run(
            const ['ls-files', '-z'],
            workingDirectory: tab.repoRoot,
            readOnly: true,
          );
          final seen = {for (final f in statusFiles) f.path};
          final merged = <GitFileStatus>[...statusFiles];
          for (final entry in lsRes.stdout.split('\x00')) {
            if (entry.isEmpty || seen.contains(entry)) continue;
            seen.add(entry);
            merged.add(GitFileStatus(path: entry));
          }
          files = merged;
        } catch (_) {}
      }
      final opState = await _gitService.operationState(tab.repoRoot);
      final refs = await _gitService.refs(tab.repoRoot);

      final validPaths = {for (final f in files) f.path};
      tab.selectedPaths.removeWhere((path) => !validPaths.contains(path));
      if (tab.focusedPath != null && !validPaths.contains(tab.focusedPath)) {
        tab.focusedPath =
            tab.selectedPaths.isNotEmpty ? tab.selectedPaths.first : null;
      }

      tab.branchStatus = branch;
      tab.files = files;
      tab.operationState = opState;
      tab.refs = refs;

      final gDir = tab.gitDirPath;
      DateTime? idxMtime;
      DateTime? headMtime;
      if (gDir != null) {
        final idxFile = File(p.join(gDir, 'index'));
        final headFile = File(p.join(gDir, 'HEAD'));
        idxMtime = idxFile.existsSync() ? idxFile.lastModifiedSync() : null;
        headMtime = headFile.existsSync() ? headFile.lastModifiedSync() : null;
      }

      final headOrIndexChanged =
          idxMtime != tab.lastIndexMtime || headMtime != tab.lastHeadMtime;
      if (headOrIndexChanged) {
        try {
          tab.knownDirectoryPaths = await _gitService.trackedDirectories(
            tab.repoRoot,
          );
        } catch (_) {}
      }

      tab.lastIndexMtime = idxMtime;
      tab.lastHeadMtime = headMtime;
      if (Directory(tab.repoRoot).existsSync()) {
        unawaited(refreshHostingInfo(tab));
      }
    } catch (e) {
      tab.lastError = e.toString();
    } finally {
      tab.isRefreshing = false;
      _notify();
    }
  }

  Future<void> runCommand(
    RepoTabState tab,
    Future<void> Function() action, {
    bool refreshAfter = true,
  }) async {
    tab.isBusy = true;
    tab.lastError = null;
    _notify();
    try {
      await action();
      if (refreshAfter) await refreshTab(tab);
    } catch (e) {
      tab.lastError = e.toString();
    } finally {
      tab.isBusy = false;
      _notify();
    }
  }

  Future<void> toggleStageFile(RepoTabState tab, GitFileStatus file) async {
    await runCommand(tab, () async {
      if (file.stageState == true) {
        await _gitService.unstage(
          tab.repoRoot,
          [file.path],
          isUnborn: tab.branchStatus.isInitial,
        );
      } else {
        await _gitService.stage(tab.repoRoot, [file.path]);
      }
    });
  }

  Future<void> stageFiles(RepoTabState tab, List<String> paths) async {
    if (paths.isEmpty) return;
    await runCommand(tab, () => _gitService.stage(tab.repoRoot, paths));
  }

  Future<void> unstageFiles(RepoTabState tab, List<String> paths) async {
    if (paths.isEmpty) return;
    await runCommand(
      tab,
      () => _gitService.unstage(
        tab.repoRoot,
        paths,
        isUnborn: tab.branchStatus.isInitial,
      ),
    );
  }

  Future<void> stageAll(RepoTabState tab) =>
      runCommand(tab, () => _gitService.stageAll(tab.repoRoot));

  Future<void> unstageAll(RepoTabState tab) =>
      runCommand(tab, () => _gitService.unstageAll(tab.repoRoot));

  Future<void> discardFiles(
    RepoTabState tab,
    List<GitFileStatus> files,
  ) async {
    if (files.isEmpty) return;
    final tracked = [
      for (final f in files)
        if (!f.isUntracked) f.path,
    ];
    final untracked = [
      for (final f in files)
        if (f.isUntracked) f.path,
    ];
    await runCommand(
      tab,
      () => _gitService.discard(
        tab.repoRoot,
        tracked,
        untrackedPaths: untracked,
      ),
    );
  }

  Future<void> addToGitignore(
    RepoTabState tab,
    String pattern, {
    bool localExclude = false,
  }) => runCommand(
    tab,
    () => _gitService.addToGitignore(
      tab.repoRoot,
      pattern,
      localExclude: localExclude,
    ),
  );

  Future<void> untrackFiles(RepoTabState tab, List<String> paths) async {
    if (paths.isEmpty) return;
    await runCommand(
      tab,
      () => _gitService.runner.run(
        ['rm', '--cached', '--', ...paths],
        workingDirectory: tab.repoRoot,
      ),
    );
  }

  Future<void> renameFile(
    RepoTabState tab,
    String oldPath,
    String newPath,
  ) => runCommand(
    tab,
    () => _gitService.runner.run(
      ['mv', '--', oldPath, newPath],
      workingDirectory: tab.repoRoot,
    ),
  );

  Future<void> deleteFiles(RepoTabState tab, List<String> paths) async {
    if (paths.isEmpty) return;
    await runCommand(tab, () async {
      for (final rel in paths) {
        final full = p.join(tab.repoRoot, rel);
        final entity = File(full);
        if (await entity.exists()) {
          await entity.delete();
        } else {
          final dir = Directory(full);
          if (await dir.exists()) await dir.delete(recursive: true);
        }
      }
    });
  }

  Future<void> recordCommitMessage(String message) async {
    await _prefs?.addRecentCommitMessage(message);
    if (_prefs != null) {
      _recentCommitMessages = _prefs.getRecentCommitMessages();
    }
    _notify();
  }

  Future<void> recordCloneUrl(String url) async {
    await _prefs?.addRecentCloneUrl(url);
    if (_prefs != null) {
      _recentCloneUrls = _prefs.getRecentCloneUrls();
    }
    _notify();
  }

  // ---------------------------------------------------------------------------
  // Remote operations, credentials retry & auto-fetch
  // ---------------------------------------------------------------------------

  void setAutoFetchEnabled(bool value) {
    _autoFetchEnabled = value;
    unawaited(_prefs?.setAutoFetchEnabled(value));
    _rescheduleAllAutoFetch();
    _notify();
  }

  void setAutoFetchIntervalMinutes(int minutes) {
    _autoFetchIntervalMinutes = minutes;
    unawaited(_prefs?.setAutoFetchIntervalMinutes(minutes));
    _rescheduleAllAutoFetch();
    _notify();
  }

  void setDefaultCloneDir(String? dir) {
    _defaultCloneDir = (dir == null || dir.trim().isEmpty) ? null : dir.trim();
    unawaited(_prefs?.setDefaultCloneDir(_defaultCloneDir));
    _notify();
  }

  void setPullMode(PullMode mode) {
    _pullMode = mode;
    unawaited(_prefs?.setPullMode(mode.name));
    _notify();
  }

  void setAutostash(bool value) {
    _autostash = value;
    unawaited(_prefs?.setAutostash(value));
    _notify();
  }

  void setPruneOnFetch(bool value) {
    _pruneOnFetch = value;
    unawaited(_prefs?.setPruneOnFetch(value));
    _notify();
  }

  void setFetchTags(bool value) {
    _fetchTags = value;
    unawaited(_prefs?.setFetchTags(value));
    _notify();
  }

  void setPushAutoSetupRemote(bool value) {
    _pushAutoSetupRemote = value;
    unawaited(_prefs?.setPushAutoSetupRemote(value));
    _notify();
  }

  void setConfirmBeforePush(bool value) {
    _confirmBeforePush = value;
    unawaited(_prefs?.setConfirmBeforePush(value));
    _notify();
  }

  void setMergeToolCommand(String? cmd) {
    _mergeToolCommand = (cmd == null || cmd.trim().isEmpty) ? null : cmd.trim();
    unawaited(_prefs?.setMergeToolCommand(_mergeToolCommand));
    _notify();
  }

  void setMergeConflictStyle(String style) {
    _mergeConflictStyle = style;
    _syncConflictConfig();
    unawaited(_prefs?.setMergeConflictStyle(style));
    _notify();
  }

  void setRerereEnabled(bool value) {
    _rerereEnabled = value;
    _syncConflictConfig();
    unawaited(_prefs?.setRerereEnabled(value));
    _notify();
  }

  void setAutoOpenConflictResolver(bool value) {
    _autoOpenConflictResolver = value;
    unawaited(_prefs?.setAutoOpenConflictResolver(value));
    _notify();
  }

  Future<void> setCustomGitExecutable(String? path) async {
    final clean = (path == null || path.trim().isEmpty) ? null : path.trim();
    _gitService.runner.customExecutablePath = clean;
    await _prefs?.setCustomGitExecutable(clean);
    await detectGitVersion();
    _notify();
  }

  Future<GitVersion?> verifyGitBinary({String? overridePath}) async {
    final prev = _gitService.runner.customExecutablePath;
    if (overridePath != null) {
      _gitService.runner.customExecutablePath =
          overridePath.trim().isEmpty ? null : overridePath.trim();
    }
    try {
      final res = await _gitService.runner.version();
      if (res.exitCode != 0) return null;
      return GitVersion.parse(res.stdout);
    } catch (_) {
      return null;
    } finally {
      _gitService.runner.customExecutablePath = prev;
    }
  }

  Future<void> clearRecentRepositories() async {
    await _prefs?.clearRecentRepositories();
    _recentRepositories = const [];
    _notify();
  }

  Future<void> setUiFontFamily(String? family) async {
    final clean = (family == null || family.trim().isEmpty)
        ? null
        : family.trim();
    _uiFontFamily = clean;
    await _prefs?.setUiFontFamily(clean);
    _notify();
  }

  Future<void> setMonospaceFontFamily(String? family) async {
    final clean = (family == null || family.trim().isEmpty)
        ? null
        : family.trim();
    _monospaceFontFamily = clean;
    await _prefs?.setMonospaceFontFamily(clean);
    _syncThemeFonts();
    _notify();
  }

  Future<void> setMonospaceFontSize(double size) async {
    _monospaceFontSize = size.clamp(9.0, 20.0);
    await _prefs?.setMonospaceFontSize(_monospaceFontSize);
    _syncThemeFonts();
    _notify();
  }

  Future<void> setToolbarItemVisible(ToolbarItem item, bool visible) async {
    final next = Set<ToolbarItem>.of(_hiddenToolbarItems);
    if (visible) {
      next.remove(item);
    } else {
      next.add(item);
    }
    _hiddenToolbarItems = next;
    await _prefs?.setHiddenToolbarItems(next);
    _notify();
  }

  Future<void> setDiffIgnoreWhitespace(bool value) async {
    _diffIgnoreWhitespace = value;
    await _prefs?.setDiffIgnoreWhitespace(value);
    _notify();
  }

  Future<void> setDiffContextLines(int lines) async {
    _diffContextLines = lines.clamp(0, 50);
    await _prefs?.setDiffContextLines(_diffContextLines);
    _notify();
  }

  Future<void> setDiffWordDiff(bool value) async {
    _diffWordDiff = value;
    await _prefs?.setDiffWordDiff(value);
    _notify();
  }

  Future<void> setRenameDetection(bool value) async {
    _renameDetection = value;
    await _prefs?.setRenameDetection(value);
    _notify();
  }

  Future<void> setUntrackedFilesMode(String mode) async {
    _untrackedFilesMode = mode;
    await _prefs?.setUntrackedFilesMode(mode);
    _notify();
    await refreshActive();
  }

  Future<void> setShowSubmoduleChanges(bool value) async {
    _showSubmoduleChanges = value;
    await _prefs?.setShowSubmoduleChanges(value);
    _notify();
  }

  Future<void> setLogPageSize(int size) async {
    _logPageSize = size.clamp(50, 2000);
    await _prefs?.setLogPageSize(_logPageSize);
    _notify();
  }

  Future<void> setGraphTopoOrder(bool value) async {
    _graphTopoOrder = value;
    await _prefs?.setGraphTopoOrder(value);
    _notify();
  }

  Future<void> setShowRemoteBranchesInGraph(bool value) async {
    _showRemoteBranchesInGraph = value;
    await _prefs?.setShowRemoteBranchesInGraph(value);
    _notify();
  }

  Future<void> setRelativeDates(bool value) async {
    _relativeDates = value;
    await _prefs?.setRelativeDates(value);
    _notify();
  }

  Future<void> setSignOffDefault(bool value) async {
    _signOffDefault = value;
    await _prefs?.setSignOffDefault(value);
    _notify();
  }

  Future<void> setSubjectLengthGuide(int length) async {
    _subjectLengthGuide = length.clamp(40, 100);
    await _prefs?.setSubjectLengthGuide(_subjectLengthGuide);
    _notify();
  }

  Future<void> setShowCommitAndPush(bool value) async {
    _showCommitAndPush = value;
    await _prefs?.setShowCommitAndPush(value);
    _notify();
  }

  Future<void> setCustomGhPath(String? path) async {
    final clean = (path == null || path.trim().isEmpty) ? null : path.trim();
    _customGhPath = clean;
    hostingRegistry.byId('github')?.customExecutablePath = clean;
    await _prefs?.setCustomGhPath(clean);
    _notify();
  }

  Future<void> setGheHosts(List<String> hosts) async {
    _gheHosts = [
      for (final h in hosts)
        if (h.trim().isNotEmpty) h.trim().toLowerCase(),
    ];
    hostingRegistry.byId('github')?.selfManagedHosts = _gheHosts;
    await _prefs?.setGheHosts(_gheHosts);
    _notify();
  }

  Future<void> setCustomGlabPath(String? path) async {
    final clean = (path == null || path.trim().isEmpty) ? null : path.trim();
    _customGlabPath = clean;
    hostingRegistry.byId('gitlab')?.customExecutablePath = clean;
    await _prefs?.setCustomGlabPath(clean);
    _notify();
  }

  Future<void> setGitlabHosts(List<String> hosts) async {
    _gitlabHosts = [
      for (final h in hosts)
        if (h.trim().isNotEmpty) h.trim().toLowerCase(),
    ];
    hostingRegistry.byId('gitlab')?.selfManagedHosts = _gitlabHosts;
    await _prefs?.setGitlabHosts(_gitlabHosts);
    _notify();
  }

  Future<void> setHostingDefaultMergeMethod(MergeMethod method) async {
    _hostingDefaultMergeMethod = method;
    await _prefs?.setHostingDefaultMergeMethod(method.name);
    _notify();
  }

  Future<void> setHostingDeleteBranchAfterMerge(bool value) async {
    _hostingDeleteBranchAfterMerge = value;
    await _prefs?.setHostingDeleteBranchAfterMerge(value);
    _notify();
  }

  Future<void> setHostingDraftByDefault(bool value) async {
    _hostingDraftByDefault = value;
    await _prefs?.setHostingDraftByDefault(value);
    _notify();
  }

  Future<void> setHostingShowCiOnBranchChip(bool value) async {
    _hostingShowCiOnBranchChip = value;
    await _prefs?.setHostingShowCiOnBranchChip(value);
    _notify();
  }

  void togglePullRequestsView(RepoTabState tab, {bool issues = false}) {
    if (tab.showPullRequestsView && tab.pullRequestsInitialIssues == issues) {
      tab.showPullRequestsView = false;
    } else {
      tab.showPullRequestsView = true;
      tab.pullRequestsInitialIssues = issues;
      tab.showLogView = false;
    }
    _notify();
  }

  /// Refreshes detected hosting provider, auth state, and HEAD CI status.
  /// Always fails gracefully so offline/missing CLI never disturbs local work.
  Future<void> refreshHostingInfo(RepoTabState tab) async {
    if (_isDisposed) return;
    try {
      final remotes = await _gitService.remotes(tab.repoRoot);
      final target =
          remotes.where((r) => r.name == 'origin').firstOrNull ??
          remotes.firstOrNull;
      final parsed =
          target != null ? RemoteUrl.tryParse(target.fetchUrl) : null;
      tab.remoteUrl = parsed;
      final provider = hostingRegistry.providerFor(parsed);
      tab.hostingProvider = provider;
      if (provider == null || parsed == null) {
        tab.hostingAuthStatus = null;
        tab.hostingCli = null;
        tab.headCiState = CiCheckState.unknown;
        _notify();
        return;
      }
      final cli = await provider.checkCli();
      tab.hostingCli = cli;
      if (!cli.installed) {
        tab.hostingAuthStatus = null;
        tab.headCiState = CiCheckState.unknown;
        _notify();
        return;
      }
      final auth = await provider.authStatus(parsed.host);
      tab.hostingAuthStatus = auth;
      if (auth.authenticated &&
          _hostingShowCiOnBranchChip &&
          tab.branchStatus.oid.isNotEmpty) {
        try {
          final checks = await provider.checksForRef(
            parsed.toRepoRef(),
            tab.branchStatus.oid,
          );
          tab.headCiState = summarizeCiChecks(checks);
        } catch (_) {
          tab.headCiState = CiCheckState.unknown;
        }
      } else {
        tab.headCiState = CiCheckState.unknown;
      }
      _notify();
    } catch (_) {}
  }

  Future<void> openUrlInBrowser(Uri uri) async {
    try {
      if (Platform.isMacOS) {
        await Process.start('open', [uri.toString()]);
      } else if (Platform.isWindows) {
        await Process.start('cmd', ['/c', 'start', '', uri.toString()]);
      } else {
        await Process.start('xdg-open', [uri.toString()]);
      }
    } catch (_) {}
  }

  Future<void> setShortcutBindings(
    AppShortcutAction action,
    List<KeyBinding> bindings, {
    required bool isMacOs,
  }) async {
    _shortcuts = _shortcuts.withBindings(action, bindings, isMacOs: isMacOs);
    await _prefs?.setShortcuts(_shortcuts);
    _notify();
  }

  Future<void> resetShortcut(AppShortcutAction action) async {
    _shortcuts = _shortcuts.reset(action);
    await _prefs?.setShortcuts(_shortcuts);
    _notify();
  }

  Future<void> resetAllShortcuts() async {
    _shortcuts = const ShortcutMap();
    await _prefs?.setShortcuts(_shortcuts);
    _notify();
  }

  Future<void> resetSettingsToDefaults() async {
    final recents = List<RecentRepository>.of(_recentRepositories);
    await _prefs?.resetAll();
    if (_prefs != null) {
      for (final r in recents.reversed) {
        await _prefs.addRecentRepository(r.path, r.name);
      }
      _loadPreferences(_prefs);
    }
    _notify();
  }

  /// Resolves conflicted [paths] using [accept] and refreshes [tab].
  Future<void> resolveConflictPaths(
    RepoTabState tab,
    List<String> paths,
    GitConflictAccept accept,
  ) async {
    if (paths.isEmpty) return;
    await runCommand(tab, () async {
      for (final rel in paths) {
        final entry = tab.files.where((f) => f.path == rel).firstOrNull;
        final kind = entry != null ? conflictKindOf(entry) : null;
        if (kind != null && accept.deletesFor(kind)) {
          await _gitService.resolveByDelete(tab.repoRoot, rel);
          continue;
        }
        switch (accept) {
          case GitConflictAccept.working:
            await _gitService.markResolved(tab.repoRoot, rel);
          case GitConflictAccept.ours:
            await _gitService.resolveUseOurs(tab.repoRoot, rel);
          case GitConflictAccept.theirs:
            await _gitService.resolveUseTheirs(tab.repoRoot, rel);
          case GitConflictAccept.base:
            final versions = await _gitService.conflictVersions(
              tab.repoRoot,
              rel,
            );
            if (versions.base == null) {
              throw GitException(
                kind: GitErrorKind.unknown,
                message: 'No common ancestor (:1:) recorded for $rel.',
                stderr: '',
                exitCode: 1,
                commandLine: 'git show :1:$rel',
              );
            }
            await File(p.join(tab.repoRoot, rel)).writeAsString(versions.base!);
            await _gitService.markResolved(tab.repoRoot, rel);
        }
      }
    });
  }

  /// Writes merged conflict text to disk and optionally stages it as resolved.
  Future<void> saveMergedFile(
    RepoTabState tab,
    String relPath,
    String text, {
    required Encoding encoding,
    bool markResolved = true,
  }) async {
    await runCommand(tab, () async {
      final full = p.join(tab.repoRoot, relPath);
      await File(full).writeAsBytes(encodeConflictText(text, encoding));
      if (markResolved) {
        await _gitService.markResolved(tab.repoRoot, relPath);
      }
    });
  }

  void _scheduleAutoFetchForTab(RepoTabState tab) {
    _cancelAutoFetchForRepo(tab.repoRoot);
    if (!_autoFetchEnabled || _autoFetchIntervalMinutes <= 0 || _isDisposed) {
      return;
    }
    _autoFetchTimers[tab.repoRoot] = Timer.periodic(
      Duration(minutes: _autoFetchIntervalMinutes),
      (_) => unawaited(autoFetchTab(tab)),
    );
  }

  void _cancelAutoFetchForRepo(String repoRoot) {
    _autoFetchTimers.remove(repoRoot)?.cancel();
  }

  void _rescheduleAllAutoFetch() {
    for (final timer in _autoFetchTimers.values) {
      timer.cancel();
    }
    _autoFetchTimers.clear();
    if (!_autoFetchEnabled || _autoFetchIntervalMinutes <= 0) return;
    for (final tab in tabs) {
      _scheduleAutoFetchForTab(tab);
    }
  }

  final Set<String> _autoFetchInFlight = {};

  /// Runs a silent, non-interactive `git fetch` in the background.
  /// Failures never open a login dialog and only flag [tab.autoFetchFailed].
  Future<void> autoFetchTab(RepoTabState tab) async {
    if (tab.isBusy || tab.isRefreshing || _isDisposed) return;
    if (_autoFetchInFlight.contains(tab.repoRoot)) return;
    _autoFetchInFlight.add(tab.repoRoot);
    try {
      try {
        await credentials.ensureScripts();
      } catch (_) {}
      final res = await _gitService.fetch(
        tab.repoRoot,
        all: true,
        prune: _pruneOnFetch,
        tags: false,
        environment: credentials.nonInteractiveEnv,
      );
      if (res.cancelled || res.timedOut) return;
      tab.autoFetchFailed = false;
      tab.offlineNotice = null;
      tab.offlineNoticeDismissed = false;
      await refreshTab(tab);
    } on GitException catch (e) {
      tab.autoFetchFailed = true;
      if (e.isNetworkError && !tab.offlineNoticeDismissed) {
        tab.offlineNotice = e.message;
      }
      _notify();
    } catch (_) {
      tab.autoFetchFailed = true;
      _notify();
    } finally {
      _autoFetchInFlight.remove(tab.repoRoot);
    }
  }

  void dismissOfflineNotice(RepoTabState tab) {
    tab.offlineNotice = null;
    tab.offlineNoticeDismissed = true;
    _notify();
  }

  Future<GitAuthCredential?> _promptAuthShared(
    String remoteKey,
    GitException error,
  ) {
    final existing = _pendingAuthPrompts[remoteKey];
    if (existing != null) return existing;

    final callback = error.isSshPassphraseError
        ? (sshPassphrasePromptCallback ?? authPromptCallback)
        : authPromptCallback;
    if (callback == null) return Future.value(null);

    final future = callback(remoteKey, error).whenComplete(() {
      _pendingAuthPrompts.remove(remoteKey);
    });
    _pendingAuthPrompts[remoteKey] = future;
    return future;
  }

  /// Runs a remote Git call, retrying with askpass credentials on auth errors
  /// and prompting to trust unknown SSH host keys. Network errors are never
  /// treated as auth errors and never open a login prompt.
  Future<T> runWithAuthRetry<T>(
    String remoteKey,
    Future<T> Function(Map<String, String>? authEnv) action, {
    String? workingDirectory,
    RepoTabState? tab,
    bool interactive = true,
  }) async {
    final cached = _sessionCredentials[remoteKey];
    Map<String, String>? currentEnv;
    if (cached != null) {
      try {
        await credentials.ensureScripts();
      } catch (_) {}
      currentEnv = credentials.authEnv(
        username: cached.username,
        password: cached.password,
      );
    }

    tab?.offlineNoticeDismissed = false;
    var hostKeyTried = false;
    while (true) {
      try {
        final result = await action(currentEnv);
        if (tab != null) {
          tab.offlineNotice = null;
          tab.autoFetchFailed = false;
        }
        return result;
      } on GitException catch (e) {
        if (e.isNetworkError) {
          if (tab != null) {
            tab.offlineNotice = e.message;
            _notify();
          }
          rethrow;
        }

        if (e.isHostKeyError && interactive && !hostKeyTried) {
          final cb = hostKeyPromptCallback;
          final endpoint =
              RemoteEndpoint.fromStderr(e.stderr) ??
              RemoteEndpoint.tryParse(remoteKey);
          if (cb != null && endpoint != null) {
            final scanned = await credentials.scanHostKey(
              endpoint.host,
              port: endpoint.port,
            );
            final trusted = await cb(endpoint.host, scanned, e);
            if (trusted && scanned != null && scanned.isNotEmpty) {
              await credentials.trustHostKey(scanned);
              hostKeyTried = true;
              continue;
            }
          }
          rethrow;
        }

        if (!e.isAuthError || !interactive) rethrow;

        // Clear any previously cached credentials that just failed.
        if (currentEnv != null) {
          _sessionCredentials.remove(remoteKey);
          currentEnv = null;
        }

        final cred = await _promptAuthShared(remoteKey, e);
        if (cred == null) rethrow;

        try {
          await credentials.ensureScripts();
        } catch (_) {}
        _sessionCredentials[remoteKey] = cred;
        currentEnv = credentials.authEnv(
          username: cred.username,
          password: cred.password,
        );

        // If the retry succeeds and user asked to remember, save via helper.
        final endpoint =
            RemoteEndpoint.fromStderr(e.stderr) ??
            RemoteEndpoint.tryParse(remoteKey);
        try {
          final res = await action(currentEnv);
          if (cred.remember && !cred.isPassphrase && endpoint != null) {
            try {
              await credentials.approve(
                _gitService.runner,
                protocol: endpoint.protocol,
                host: endpoint.port == null
                    ? endpoint.host
                    : '${endpoint.host}:${endpoint.port}',
                username: cred.username,
                password: cred.password,
                workingDirectory: workingDirectory,
              );
            } catch (_) {}
          }
          if (tab != null) {
            tab.offlineNotice = null;
            tab.autoFetchFailed = false;
          }
          return res;
        } on GitException catch (retryErr) {
          if (retryErr.isAuthError) {
            _sessionCredentials.remove(remoteKey);
            currentEnv = null;
            continue;
          }
          if (retryErr.isNetworkError && tab != null) {
            tab.offlineNotice = retryErr.message;
            _notify();
          }
          rethrow;
        }
      }
    }
  }

  Future<String> _remoteKeyForRepo(RepoTabState tab, String? remoteName) async {
    try {
      final list = await _gitService.remotes(tab.repoRoot);
      if (list.isEmpty) return tab.repoRoot;
      final target = remoteName != null
          ? list.where((r) => r.name == remoteName).firstOrNull
          : (list.where((r) => r.name == 'origin').firstOrNull ?? list.first);
      if (target != null && target.fetchUrl.isNotEmpty) {
        return RemoteEndpoint.tryParse(target.fetchUrl)?.key ?? target.fetchUrl;
      }
    } catch (_) {}
    return tab.repoRoot;
  }

  Future<CommandResult> fetchTab(
    RepoTabState tab, {
    String? remote,
    bool all = false,
    bool? prune,
    bool? tags,
    void Function(GitProgress progress)? onProgress,
    CommandCancelToken? cancelToken,
  }) async {
    final key = await _remoteKeyForRepo(tab, remote);
    tab.isBusy = true;
    tab.lastError = null;
    _notify();
    try {
      final res = await runWithAuthRetry(
        key,
        (env) => _gitService.fetch(
          tab.repoRoot,
          remote: remote,
          all: all,
          prune: prune ?? _pruneOnFetch,
          tags: tags ?? _fetchTags,
          environment: env,
          onProgress: onProgress,
          cancelToken: cancelToken,
        ),
        workingDirectory: tab.repoRoot,
        tab: tab,
      );
      if (!res.cancelled) await refreshTab(tab);
      return res;
    } on GitException catch (e) {
      if (!e.isNetworkError) tab.lastError = e.message;
      rethrow;
    } finally {
      tab.isBusy = false;
      _notify();
    }
  }

  Future<CommandResult> pullTab(
    RepoTabState tab, {
    PullMode? mode,
    bool? autostash,
    String? remote,
    String? branch,
    void Function(GitProgress progress)? onProgress,
    CommandCancelToken? cancelToken,
  }) async {
    final key = await _remoteKeyForRepo(tab, remote);
    tab.isBusy = true;
    tab.lastError = null;
    _notify();
    try {
      final res = await runWithAuthRetry(
        key,
        (env) => _gitService.pull(
          tab.repoRoot,
          mode: mode ?? _pullMode,
          autostash: autostash ?? _autostash,
          remote: remote,
          branch: branch,
          environment: env,
          onProgress: onProgress,
          cancelToken: cancelToken,
        ),
        workingDirectory: tab.repoRoot,
        tab: tab,
      );
      if (!res.cancelled) await refreshTab(tab);
      return res;
    } on GitException catch (e) {
      if (!e.isNetworkError) tab.lastError = e.message;
      rethrow;
    } finally {
      tab.isBusy = false;
      _notify();
    }
  }

  Future<CommandResult> pushTab(
    RepoTabState tab, {
    String? remote,
    String? refspec,
    bool? setUpstream,
    bool forceWithLease = false,
    bool tags = false,
    void Function(GitProgress progress)? onProgress,
    CommandCancelToken? cancelToken,
  }) async {
    var effectiveRemote = remote;
    var effectiveSetUpstream = setUpstream ?? false;
    var effectiveRefspec = refspec;

    // D4: Push of a new branch sets upstream automatically when one remote exists.
    if (tab.branchStatus.upstream == null &&
        !tab.branchStatus.isDetached &&
        tab.branchStatus.head.isNotEmpty &&
        setUpstream == null &&
        _pushAutoSetupRemote) {
      try {
        final remoteList = await _gitService.remotes(tab.repoRoot);
        if (effectiveRemote == null && remoteList.length == 1) {
          effectiveRemote = remoteList.first.name;
          effectiveSetUpstream = true;
          effectiveRefspec ??= tab.branchStatus.head;
        }
      } catch (_) {}
    }

    final key = await _remoteKeyForRepo(tab, effectiveRemote);
    tab.isBusy = true;
    tab.lastError = null;
    _notify();
    try {
      final res = await runWithAuthRetry(
        key,
        (env) => _gitService.push(
          tab.repoRoot,
          remote: effectiveRemote,
          refspec: effectiveRefspec,
          setUpstream: effectiveSetUpstream,
          forceWithLease: forceWithLease,
          forceIfIncludes: forceWithLease,
          tags: tags,
          environment: env,
          onProgress: onProgress,
          cancelToken: cancelToken,
        ),
        workingDirectory: tab.repoRoot,
        tab: tab,
      );
      if (!res.cancelled) await refreshTab(tab);
      return res;
    } on GitException catch (e) {
      if (!e.isNetworkError) tab.lastError = e.message;
      rethrow;
    } finally {
      tab.isBusy = false;
      _notify();
    }
  }

  Future<CommandResult> cloneRepository({
    required String url,
    required String targetDir,
    String? branch,
    int? depth,
    bool recurseSubmodules = false,
    bool filterBlobNone = false,
    void Function(GitProgress progress)? onProgress,
    CommandCancelToken? cancelToken,
  }) async {
    final key = RemoteEndpoint.tryParse(url)?.key ?? url;
    final res = await runWithAuthRetry(
      key,
      (env) => _gitService.clone(
        url,
        targetDir,
        branch: branch,
        depth: depth,
        recurseSubmodules: recurseSubmodules,
        filterBlobNone: filterBlobNone,
        environment: env,
        onProgress: onProgress,
        cancelToken: cancelToken,
      ),
    );
    if (!res.cancelled && !res.timedOut) {
      await recordCloneUrl(url);
      await openRepository(targetDir);
    }
    return res;
  }

  Future<ReviewExport> buildReviewExport(
    RepoTabState tab, {
    required List<GitFileStatus> files,
    bool stagedOnly = false,
    String title = '',
    String description = '',
  }) async {
    final changes = <ReviewFileChange>[];
    final skipped = <ReviewSkippedItem>[];
    for (final f in files) {
      try {
        final res = stagedOnly
            ? await _gitService.diffStaged(tab.repoRoot, path: f.path)
            : f.isUntracked
                ? await _gitService.diffUntracked(tab.repoRoot, f.path)
                : await _gitService.diffRange(
                    tab.repoRoot,
                    'HEAD',
                    '',
                    path: f.path,
                  );
        if (res.raw.trim().isEmpty) {
          skipped.add(ReviewSkippedItem(f.path, 'No diff output'));
        } else {
          changes.add(
            ReviewFileChange(
              path: f.path,
              statusCode: f.xyBadge.trim(),
              diff: res.raw,
              note: stagedOnly ? 'staged' : null,
            ),
          );
        }
      } catch (e) {
        skipped.add(ReviewSkippedItem(f.path, e.toString()));
      }
    }
    String author = '';
    try {
      final name = await _gitService.getConfig(tab.repoRoot, 'user.name') ?? '';
      final email =
          await _gitService.getConfig(tab.repoRoot, 'user.email') ?? '';
      author = [
        if (name.isNotEmpty) name,
        if (email.isNotEmpty) '<$email>',
      ].join(' ');
    } catch (_) {}

    return ReviewExport(
      files: changes,
      skipped: skipped,
      createdAt: DateTime.now(),
      title: title,
      description: description,
      author: author,
      repoName: tab.name,
      branch: tab.branchStatus.displayBranch,
      baseSha: tab.branchStatus.oid.isEmpty ? null : tab.branchStatus.oid,
    );
  }

  Future<ReviewExport> buildRangeReviewExport(
    RepoTabState tab, {
    required String revA,
    required String revB,
    String title = '',
    String description = '',
  }) async {
    final changes = <ReviewFileChange>[];
    final skipped = <ReviewSkippedItem>[];
    final res = await _gitService.diffRange(tab.repoRoot, revA, revB);
    if (res.raw.trim().isNotEmpty) {
      for (final file in res.files) {
        changes.add(
          ReviewFileChange(
            path: file.path,
            statusCode: 'M',
            diff: res.raw,
            note: '$revA..$revB',
          ),
        );
      }
      if (changes.isEmpty) {
        skipped.add(ReviewSkippedItem('$revA..$revB', 'No diff output'));
      }
    } else {
      skipped.add(ReviewSkippedItem('$revA..$revB', 'No diff output'));
    }
    String author = '';
    try {
      final name = await _gitService.getConfig(tab.repoRoot, 'user.name') ?? '';
      final email =
          await _gitService.getConfig(tab.repoRoot, 'user.email') ?? '';
      author = [
        if (name.isNotEmpty) name,
        if (email.isNotEmpty) '<$email>',
      ].join(' ');
    } catch (_) {}

    return ReviewExport(
      files: changes,
      skipped: skipped,
      createdAt: DateTime.now(),
      title: title,
      description: description,
      author: author,
      repoName: tab.name,
      branch: tab.branchStatus.displayBranch,
      baseSha: revA,
    );
  }

  void toggleLogView(RepoTabState tab) {
    tab.showLogView = !tab.showLogView;
    _notify();
  }

  void openLogAtCommit(RepoTabState tab, String sha) {
    tab.showLogView = true;
    tab.logJumpSha = sha;
    _notify();
  }

  void setFilter(RepoTabState tab, GitStatusFilter filter) {
    final needsIgnoredReload =
        filter == GitStatusFilter.ignored && !_showIgnoredFiles;
    final needsAllReload = filter == GitStatusFilter.all;
    tab.filter = filter;
    _scheduleSaveSession();
    _notify();
    if (needsIgnoredReload || needsAllReload) unawaited(refreshTab(tab));
  }

  void setSearchQuery(RepoTabState tab, String query) {
    tab.searchQuery = query;
    _notify();
  }

  void toggleSort(RepoTabState tab, FileSortColumn column) {
    if (tab.sortColumn == column) {
      tab.sortAscending = !tab.sortAscending;
    } else {
      tab.sortColumn = column;
      tab.sortAscending = true;
    }
    _scheduleSaveSession();
    _notify();
  }

  void selectDirectory(RepoTabState tab, String relPath) {
    tab.selectedDirPath = relPath;
    _scheduleSaveSession();
    _notify();
  }

  void toggleIncludeSubdirectories(RepoTabState tab) {
    tab.includeSubdirectories = !tab.includeSubdirectories;
    _scheduleSaveSession();
    _notify();
  }

  void selectFile(
    RepoTabState tab,
    String path, {
    bool toggle = false,
    bool range = false,
  }) {
    if (range && tab.focusedPath != null) {
      final list = tab.filteredFiles;
      final a = list.indexWhere((f) => f.path == tab.focusedPath);
      final b = list.indexWhere((f) => f.path == path);
      if (a >= 0 && b >= 0) {
        final start = a < b ? a : b;
        final end = a < b ? b : a;
        tab.selectedPaths.addAll([
          for (var i = start; i <= end; i++) list[i].path,
        ]);
      } else {
        tab.selectedPaths
          ..clear()
          ..add(path);
      }
    } else if (toggle) {
      if (tab.selectedPaths.contains(path)) {
        tab.selectedPaths.remove(path);
      } else {
        tab.selectedPaths.add(path);
      }
    } else {
      tab.selectedPaths
        ..clear()
        ..add(path);
    }
    tab.focusedPath = path;
    _notify();
  }

  void selectAllFiles(RepoTabState tab) {
    tab.selectedPaths
      ..clear()
      ..addAll(tab.filteredFiles.map((f) => f.path));
    _notify();
  }

  void clearSelection(RepoTabState tab) {
    tab.selectedPaths.clear();
    _notify();
  }

  void setContextMenuPaths(RepoTabState tab, Set<String> paths) {
    tab.contextMenuPaths = paths;
    _notify();
  }

  Future<void> toggleStageSelection(RepoTabState tab) async {
    final targets = tab.files
        .where((f) => tab.selectedPaths.contains(f.path))
        .toList();
    if (targets.isEmpty) return;
    final allStaged = targets.every((f) => f.stageState == true);
    if (allStaged) {
      await unstageFiles(tab, targets.map((f) => f.path).toList());
    } else {
      await stageFiles(tab, targets.map((f) => f.path).toList());
    }
  }

  // ---------------------------------------------------------------------------
  // Layout, appearance, toolbar & shortcut setters
  // ---------------------------------------------------------------------------

  void setThemeMode(ThemeMode mode) {
    _themeMode = mode;
    unawaited(_prefs?.setThemeMode(mode));
    _notify();
  }

  void setDiffViewMode(DiffViewMode mode) {
    _diffViewMode = mode;
    unawaited(_prefs?.setDiffViewMode(mode));
    _notify();
  }

  void setDiffExpanded(bool expanded) {
    if (_diffExpanded == expanded) return;
    _diffExpanded = expanded;
    // "Expand diff" always shows the Diff tab, whichever inspector tab or
    // dock pane was active before.
    if (expanded) _inspectorTab = InspectorTab.diff;
    _scheduleSaveSession();
    _notify();
  }

  void toggleDiffExpanded() => setDiffExpanded(!_diffExpanded);

  void setMenuBarPlacement(MenuBarPlacement placement) {
    _menuBarPlacement = placement;
    unawaited(_prefs?.setMenuBarPlacement(placement));
    _notify();
  }

  void setWindowControlsPosition(WindowControlsPosition pos) {
    _windowControlsPosition = pos;
    unawaited(_prefs?.setWindowControlsPosition(pos));
    _notify();
  }

  void setUseMacOsGlobalMenuBar(bool value) {
    _useMacOsGlobalMenuBar = value;
    unawaited(_prefs?.setUseMacOsGlobalMenuBar(value));
    _notify();
  }

  void setToolbarVisible(bool value) {
    _toolbarVisible = value;
    unawaited(_prefs?.setToolbarVisible(value));
    _notify();
  }

  void setToolbarStyle(ToolbarStyle style) {
    _toolbarStyle = style;
    unawaited(_prefs?.setToolbarStyle(style));
    _notify();
  }

  void setToolbarPlacement(ToolbarPlacement placement) {
    _toolbarPlacement = placement;
    unawaited(_prefs?.setToolbarPlacement(placement));
    _notify();
  }

  void toggleToolbarItem(ToolbarItem item) {
    final next = Set<ToolbarItem>.of(_hiddenToolbarItems);
    if (!next.add(item)) next.remove(item);
    _hiddenToolbarItems = next;
    unawaited(_prefs?.setHiddenToolbarItems(next));
    _notify();
  }

  void resetToolbar() {
    _toolbarVisible = true;
    _toolbarStyle = ToolbarStyle.iconsAndLabels;
    _toolbarPlacement = ToolbarPlacement.ownRow;
    _hiddenToolbarItems = const {};
    unawaited(_prefs?.setToolbarVisible(true));
    unawaited(_prefs?.setToolbarStyle(ToolbarStyle.iconsAndLabels));
    unawaited(_prefs?.setToolbarPlacement(ToolbarPlacement.ownRow));
    unawaited(_prefs?.setHiddenToolbarItems(const {}));
    _notify();
  }

  void setShortcuts(ShortcutMap map) {
    _shortcuts = map;
    unawaited(_prefs?.setShortcuts(map));
    _notify();
  }

  void setEditorSettings(EditorSettings settings) {
    _editorSettings = settings;
    unawaited(_prefs?.setEditorSettings(settings));
    _notify();
  }

  void _syncLegacyFromLayout() {
    _leftPaneVisible = _paneLayout.isDockExpandedFor(DockPane.project);
    _inspectorPaneVisible = _paneLayout.isDockExpandedFor(
      dockPaneForInspectorTab(_inspectorTab),
    );
    final leftActive = _paneLayout.activePaneIn(_paneLayout.slotOf(DockPane.project));
    _leftPaneMode =
        leftActive == DockPane.refs ? LeftPaneMode.refs : LeftPaneMode.files;
    paneLayoutNotifier.value = _paneLayout;
    paneWidths.value = (
      _paneLayout.sizeOf(DockSlot.left),
      _paneLayout.sizeOf(DockSlot.right),
    );
  }

  void _applyPaneLayout(PaneLayout<DockPane> next, {bool persist = true}) {
    _paneLayout = next;
    _syncLegacyFromLayout();
    if (persist) _schedulePaneLayoutSave();
    _scheduleSaveSession();
    // Layout changes only affect chrome (menus, toolbar, docks) and the
    // inspector panes; the dock view itself listens to paneLayoutNotifier.
    // Avoid an app-wide rebuild (file table, log) on every tab click.
    _notify(chrome: true, inspector: true);
  }

  /// Pane layout writes are debounced: SharedPreferences rewrites the whole
  /// prefs file, which made tab clicks and drags stutter.
  void _schedulePaneLayoutSave() {
    _paneLayoutSaveTimer?.cancel();
    _paneLayoutSaveTimer = Timer(const Duration(milliseconds: 300), () {
      unawaited(_prefs?.setPaneLayoutJson(jsonEncode(_paneLayout.toJson())));
      unawaited(_prefs?.setLeftPaneVisible(_leftPaneVisible));
      unawaited(_prefs?.setInspectorPaneVisible(_inspectorPaneVisible));
      unawaited(_prefs?.setLeftPaneMode(_leftPaneMode.name));
    });
  }

  void movePane(DockPane pane, DockSlot target, {int? index}) {
    _applyPaneLayout(_paneLayout.movePane(pane, target, index: index));
  }

  void selectPane(DockPane pane) {
    _requestTerminalFocusFor(pane);
    final tab = inspectorTabForDockPane(pane);
    if (tab != null) _inspectorTab = tab;
    _applyPaneLayout(_paneLayout.selectPane(pane));
  }

  void minimizePane(DockPane pane) {
    _applyPaneLayout(_paneLayout.minimizePane(pane));
  }

  /// Side-rail click: opens [pane] beside the dock's open tabs, or alone
  /// when the dock is collapsed (see [PaneLayout.openFromRail]).
  void showOnlyPane(DockPane pane) {
    _requestTerminalFocusFor(pane);
    final tab = inspectorTabForDockPane(pane);
    if (tab != null) _inspectorTab = tab;
    _applyPaneLayout(_paneLayout.openFromRail(pane));
  }

  void setDockSize(DockSlot slot, double size) {
    final next = _paneLayout.setDockSize(slot, size);
    if (next == _paneLayout) return;
    _paneLayout = next;
    paneLayoutNotifier.value = next;
    paneWidths.value = (
      next.sizeOf(DockSlot.left),
      next.sizeOf(DockSlot.right),
    );
    _schedulePaneLayoutSave();
    _scheduleSaveSession();
  }

  /// The tabs each dock had open when [toggleDock] hid it.
  final Map<DockSlot, ({List<DockPane> panes, DockPane? active})>
  _hiddenDockTabs = {};

  /// Hides [slot]'s dock, or shows it again with the tabs it had open.
  void toggleDock(DockSlot slot) {
    if (!docksVisible) return;
    final shown = _paneLayout.shownPanesIn(slot);
    if (shown.isNotEmpty) {
      _hiddenDockTabs[slot] = (
        panes: shown,
        active: _paneLayout.activePaneIn(slot),
      );
      _applyPaneLayout(_paneLayout.setCollapsed(slot, true));
      return;
    }
    final last = _hiddenDockTabs.remove(slot);
    final next = _paneLayout.showPanesInDock(
      slot,
      last?.panes ?? const [],
      active: last?.active,
    );
    final active = next.activePaneIn(slot);
    if (active != null) _requestTerminalFocusFor(active);
    _applyPaneLayout(next);
  }

  void resetPaneLayout() {
    _hiddenDockTabs.clear();
    _applyPaneLayout(gitPanes.defaults());
  }

  void toggleLeftPane() {
    if (showsDiffOnly) return;
    setLeftPaneVisible(!leftPaneVisible);
  }

  void setLeftPaneVisible(bool value) {
    final slot = _paneLayout.slotOf(DockPane.project);
    final next = value
        ? _paneLayout.showAllInDock(slot)
        : _paneLayout.setCollapsed(slot, true);
    _applyPaneLayout(next);
  }

  void toggleInspectorPane() {
    if (showsDiffOnly) return;
    setInspectorPaneVisible(!inspectorPaneVisible);
  }

  void setInspectorPaneVisible(bool value) {
    final pane = dockPaneForInspectorTab(_inspectorTab);
    final slot = _paneLayout.slotOf(pane);
    final next = value
        ? _paneLayout.showAllInDock(slot)
        : _paneLayout.setCollapsed(slot, true);
    _applyPaneLayout(next);
  }

  void setLeftPaneMode(LeftPaneMode mode) {
    final target = mode == LeftPaneMode.refs ? DockPane.refs : DockPane.project;
    _applyPaneLayout(_paneLayout.selectPane(target));
  }

  void setInspectorTab(InspectorTab tab) {
    _inspectorTab = tab;
    _applyPaneLayout(_paneLayout.selectPane(dockPaneForInspectorTab(tab)));
  }

  /// Opens the History pane, leaving the expanded diff, which hides it.
  void showHistory() {
    if (activeTab == null) return;
    setDiffExpanded(false);
    setInspectorTab(InspectorTab.history);
  }

  void toggleConsole() {
    if (!docksVisible) return;
    if (consoleExpanded) {
      minimizePane(DockPane.console);
    } else {
      selectPane(DockPane.console);
    }
  }

  void toggleTerminal() {
    if (!docksVisible || !gitPanes.isAvailable(DockPane.terminal)) return;
    if (terminalExpanded) {
      minimizePane(DockPane.terminal);
    } else {
      selectPane(DockPane.terminal);
    }
  }

  bool _terminalFocusRequested = false;

  void _requestTerminalFocusFor(DockPane pane) {
    if (pane == DockPane.terminal && !terminalExpanded) {
      _terminalFocusRequested = true;
    }
  }

  /// True once after the user opened the terminal, so that it takes the
  /// keyboard then but not when a tab switch or restore merely shows it.
  bool takeTerminalFocusRequest() {
    final requested = _terminalFocusRequested;
    _terminalFocusRequested = false;
    return requested;
  }

  /// Terminals of the restored session by repository root, until they are
  /// opened.
  final Map<String, SavedTerminal> _savedTerminals = {};

  /// The terminal of [tab], created on first use.
  RepoTerminal terminalFor(RepoTabState tab) => tab.terminal ??= RepoTerminal(
    workingDirectory: tab.repoRoot,
    launcher: _terminalLauncher,
    onCommandSettled: () => _refreshAfterTerminal(tab),
    saved: _savedTerminals.remove(tab.repoRoot),
  );

  /// Polling only watches the index and HEAD, so file edits made from the
  /// terminal need their own refresh. Returns false when it must wait.
  bool _refreshAfterTerminal(RepoTabState tab) {
    if (_isDisposed || !tabs.contains(tab)) return true;
    _scheduleSaveSession();
    if (tab.isRefreshing || tab.isBusy) return false;
    unawaited(refreshTab(tab));
    return true;
  }

  void setLeftPaneWidth(double width) {
    setDockSize(DockSlot.left, width);
  }

  void setRightPaneWidth(double width) {
    setDockSize(DockSlot.right, width);
  }

  void setShowIgnoredFiles(bool value) {
    _showIgnoredFiles = value;
    unawaited(_prefs?.setShowIgnoredFiles(value));
    unawaited(refreshActive());
  }

  // ---------------------------------------------------------------------------
  // Session persistence & restore
  // ---------------------------------------------------------------------------

  SessionSnapshot? buildSessionSnapshot() {
    final savedTabs = <SessionTab>[];
    var mappedActive = -1;
    for (var i = 0; i < _entries.length; i++) {
      final entry = _entries[i];
      if (entry is RepoTabEntry) {
        final t = entry.repo;
        if (i == _activeIndex) mappedActive = savedTabs.length;
        final terminal = t.terminal == null
            ? _savedTerminals[t.repoRoot]
            : t.terminal!.save();
        savedTabs.add(
          SessionTab.repository(
            path: t.repoRoot,
            selectedDirPath: t.selectedDirPath,
            includeSubdirectories: t.includeSubdirectories,
            statusFilter: t.filter.name,
            searchQuery: t.searchQuery,
            sortColumn: t.sortColumn.name,
            sortAscending: t.sortAscending,
            focusedPath: t.focusedPath,
            terminalOutput: terminal?.output,
            terminalDirectory: terminal?.directory,
          ),
        );
      } else if (entry is EditorTabEntry) {
        final ed = entry.editor;
        if (i == _activeIndex) mappedActive = savedTabs.length;
        savedTabs.add(
          SessionTab.editor(
            path: ed.workingCopyRoot,
            relPath: ed.relPath,
            unsavedText: ed.isDirty ? ed.text.text : null,
          ),
        );
      }
    }
    if (savedTabs.isEmpty) return null;
    return SessionSnapshot(
      tabs: savedTabs,
      activeIndex: mappedActive < 0 ? 0 : mappedActive,
      savedAt: DateTime.now(),
      leftPaneVisible: _leftPaneVisible,
      inspectorPaneVisible: _inspectorPaneVisible,
      consoleExpanded: consoleExpanded,
      inspectorTab: _inspectorTab.name,
      leftPaneMode: _leftPaneMode.name,
      diffExpanded: _diffExpanded,
      leftPaneWidth: paneWidths.value.$1,
      rightPaneWidth: paneWidths.value.$2,
      paneLayout: _paneLayout.toJson(),
    );
  }

  void _scheduleSaveSession() {
    if (!_sessionTrackingEnabled) return;
    _sessionSaveTimer?.cancel();
    _sessionSaveTimer = Timer(
      const Duration(milliseconds: 400),
      saveSessionNow,
    );
  }

  Future<void> saveSessionNow() async {
    final snap = buildSessionSnapshot();
    if (snap != null) {
      await _prefs?.setLastSessionJson(jsonEncode(snap.toJson()));
    }
  }

  Future<void> restoreSession() async {
    final snap = _restorableSession;
    if (snap == null) return;
    _restorableSession = null;
    _leftPaneVisible = snap.leftPaneVisible;
    _inspectorPaneVisible = snap.inspectorPaneVisible;
    _diffExpanded = snap.diffExpanded;
    if (snap.leftPaneMode == 'refs') _leftPaneMode = LeftPaneMode.refs;
    if (snap.inspectorTab != null) {
      _inspectorTab = InspectorTab.values.firstWhere(
        (t) => t.name == snap.inspectorTab,
        orElse: () => InspectorTab.diff,
      );
    }
    paneWidths.value = (
      (snap.leftPaneWidth ?? 240).clamp(160.0, 420.0),
      (snap.rightPaneWidth ?? 420).clamp(280.0, 900.0),
    );
    if (snap.paneLayout != null) {
      _paneLayout = gitPanes.fromJson(snap.paneLayout);
    } else {
      _paneLayout = paneLayoutFromLegacyPrefs(
        leftPaneVisible: snap.leftPaneVisible,
        inspectorPaneVisible: snap.inspectorPaneVisible,
        leftPaneMode: snap.leftPaneMode ?? 'files',
        leftPaneWidth: snap.leftPaneWidth,
        rightPaneWidth: snap.rightPaneWidth,
      );
    }
    // Sessions saved before the console became a dock pane.
    if (snap.consoleExpanded && !gitPanes.jsonHasPane(snap.paneLayout, DockPane.console)) {
      _paneLayout = _paneLayout.selectPane(DockPane.console);
    }
    _syncLegacyFromLayout();
    for (final st in snap.tabs) {
      if (!st.isEditor) {
        // Before the tab exists: its terminal pane may open right away.
        if (st.terminalOutput case final output?) {
          _savedTerminals[st.path] = SavedTerminal(
            output: output,
            directory: st.terminalDirectory,
          );
        }
        await openRepository(st.path);
        final repo = tabs.where((t) => t.repoRoot == st.path).firstOrNull;
        if (repo != null) {
          repo.selectedDirPath = st.selectedDirPath;
          repo.includeSubdirectories = st.includeSubdirectories;
          repo.searchQuery = st.searchQuery;
          repo.sortAscending = st.sortAscending;
          repo.focusedPath = st.focusedPath;
          if (st.statusFilter != null) {
            repo.filter = GitStatusFilter.values.firstWhere(
              (f) => f.name == st.statusFilter,
              orElse: () => GitStatusFilter.changes,
            );
          }
          if (st.sortColumn != null) {
            repo.sortColumn = FileSortColumn.values.firstWhere(
              (c) => c.name == st.sortColumn,
              orElse: () => FileSortColumn.status,
            );
          }
        }
      } else if (st.relPath != null) {
        final repo = tabs.where((t) => t.repoRoot == st.path).firstOrNull;
        if (repo != null) {
          await openFileEditor(
            repo,
            st.relPath!,
            initialText: st.unsavedText,
          );
        }
      }
    }
    if (snap.activeIndex >= 0 && snap.activeIndex < _entries.length) {
      setActiveTab(snap.activeIndex);
    }
    _notify();
  }

  @override
  void dispose() {
    if (_paneLayoutSaveTimer?.isActive ?? false) {
      _paneLayoutSaveTimer!.cancel();
      unawaited(_prefs?.setPaneLayoutJson(jsonEncode(_paneLayout.toJson())));
    }
    _isDisposed = true;
    _pollTimer?.cancel();
    _sessionSaveTimer?.cancel();
    for (final timer in _autoFetchTimers.values) {
      timer.cancel();
    }
    _autoFetchTimers.clear();
    for (final e in _entries) {
      if (e is EditorTabEntry) {
        e.editor.text.removeListener(_onEditorChanged);
        e.editor.dispose();
      } else if (e is RepoTabEntry) {
        e.repo.terminal?.dispose();
      }
    }
    paneWidths.dispose();
    paneLayoutNotifier.dispose();
    chromeChanges.dispose();
    fileChanges.dispose();
    inspectorChanges.dispose();
    logChanges.dispose();
    super.dispose();
  }
}
