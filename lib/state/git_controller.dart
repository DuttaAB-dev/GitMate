import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:smart_vcs_kit/smart_vcs_kit.dart';

import '../models/git_models.dart';
import '../models/session_models.dart';
import '../models/toolbar_models.dart';
import '../services/git_runner.dart';
import '../services/git_service.dart';
import '../services/git_service_advanced.dart';
import '../services/preferences_service.dart';

enum LeftPaneMode { files, refs }

enum InspectorTab { diff, commit, history, blame }

enum FileSortColumn { status, name, path }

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
    this.sortColumn = FileSortColumn.path,
    this.sortAscending = true,
    Set<String>? selectedPaths,
    this.focusedPath,
    this.isRefreshing = false,
    this.isBusy = false,
    this.showLogView = false,
    this.logJumpSha,
    this.lastError,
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
  String? focusedPath;
  bool isRefreshing;
  bool isBusy;
  bool showLogView;
  String? logJumpSha;
  String? lastError;

  DateTime? lastIndexMtime;
  DateTime? lastHeadMtime;

  String get name => p.basename(repoRoot);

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
        FileSortColumn.name =>
          p.basename(a.path).toLowerCase().compareTo(p.basename(b.path).toLowerCase()),
        FileSortColumn.path => a.path.toLowerCase().compareTo(b.path.toLowerCase()),
      };
      return sortAscending ? cmp : -cmp;
    });
    return result;
  }
}

/// Central app controller managing open repository tabs, session state,
/// preferences, command log, and periodic `.git` mtime polling.
class GitController extends ChangeNotifier {
  GitController({
    GitService? gitService,
    PreferencesService? prefs,
  }) : _prefs = prefs {
    _gitService =
        gitService ??
        GitService(
          runner: GitRunner(onCommandLogged: _handleCommandLogged),
        );
    if (prefs != null) {
      _loadPreferences(prefs);
    }
    _startPollTimer();
  }

  late final GitService _gitService;
  GitService get gitService => _gitService;

  final PreferencesService? _prefs;
  Timer? _pollTimer;

  final List<RepoTabState> _tabs = [];
  List<RepoTabState> get tabs => List.unmodifiable(_tabs);

  int _activeIndex = -1;
  int get activeIndex => _activeIndex;

  RepoTabState? get activeTab =>
      (_activeIndex >= 0 && _activeIndex < _tabs.length)
      ? _tabs[_activeIndex]
      : null;

  final List<CommandLogEntry> _commandLog = [];
  List<CommandLogEntry> get commandLog => List.unmodifiable(_commandLog);

  List<RecentRepository> _recentRepositories = [];
  List<RecentRepository> get recentRepositories =>
      List.unmodifiable(_recentRepositories);

  SessionSnapshot? _pendingSession;
  SessionSnapshot? get pendingSession => _pendingSession;

  ThemeMode _themeMode = ThemeMode.system;
  ThemeMode get themeMode => _themeMode;

  bool _leftPaneVisible = true;
  bool get leftPaneVisible => _leftPaneVisible;

  bool _inspectorPaneVisible = true;
  bool get inspectorPaneVisible => _inspectorPaneVisible;

  LeftPaneMode _leftPaneMode = LeftPaneMode.files;
  LeftPaneMode get leftPaneMode => _leftPaneMode;

  InspectorTab _inspectorTab = InspectorTab.diff;
  InspectorTab get inspectorTab => _inspectorTab;

  bool _consoleExpanded = false;
  bool get consoleExpanded => _consoleExpanded;

  bool _toolbarVisible = true;
  bool get toolbarVisible => _toolbarVisible;

  ToolbarStyle _toolbarStyle = ToolbarStyle.iconAndLabel;
  ToolbarStyle get toolbarStyle => _toolbarStyle;

  double _leftPaneWidth = 240;
  double get leftPaneWidth => _leftPaneWidth;

  double _rightPaneWidth = 380;
  double get rightPaneWidth => _rightPaneWidth;

  bool _showIgnoredFiles = false;
  bool get showIgnoredFiles => _showIgnoredFiles;

  bool _isDisposed = false;

  void _loadPreferences(PreferencesService prefs) {
    _recentRepositories = prefs.getRecentRepositories();
    _pendingSession = prefs.getLastSession();
    _themeMode = prefs.getThemeMode();
    _leftPaneVisible = prefs.getLeftPaneVisible();
    _inspectorPaneVisible = prefs.getInspectorPaneVisible();
    _leftPaneMode = prefs.getLeftPaneMode() == 'refs'
        ? LeftPaneMode.refs
        : LeftPaneMode.files;
    _toolbarVisible = prefs.getToolbarVisible();
    _toolbarStyle = prefs.getToolbarStyle();
    _showIgnoredFiles = prefs.getShowIgnoredFiles();
    _gitService.runner.customExecutablePath = prefs.getCustomGitExecutable();
  }

  void _startPollTimer() {
    _pollTimer = Timer.periodic(const Duration(seconds: 2), (_) {
      final tab = activeTab;
      if (tab == null || tab.isRefreshing) return;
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

  void _handleCommandLogged(CommandLogEntry entry) {
    _commandLog.add(entry);
    if (_commandLog.length > 300) {
      _commandLog.removeAt(0);
    }
    _notify();
  }

  void clearCommandLog() {
    _commandLog.clear();
    _notify();
  }

  void _notify() {
    if (!_isDisposed) notifyListeners();
  }

  // ---------------------------------------------------------------------------
  // Tab & repository operations
  // ---------------------------------------------------------------------------

  /// Opens a repository at [path]. If [path] is inside a repo, opens its root.
  /// Returns `true` if opened successfully.
  Future<bool> openRepository(String path) async {
    final root = await _gitService.findRepoRoot(path);
    if (root == null) return false;

    final existingIdx = _tabs.indexWhere((t) => t.repoRoot == root);
    if (existingIdx >= 0) {
      setActiveTab(existingIdx);
      return true;
    }

    final tab = RepoTabState(repoRoot: root);
    _tabs.add(tab);
    _activeIndex = _tabs.length - 1;
    await _prefs?.addRecentRepository(root, tab.name);
    if (_prefs != null) {
      _recentRepositories = _prefs.getRecentRepositories();
    }
    _saveSession();
    _notify();

    await refreshTab(tab);
    return true;
  }

  /// Opens a folder containing one repository or several repos one level deep.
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

  Future<void> initRepository(String path, {String initialBranch = 'main'}) async {
    await _gitService.init(path, initialBranch: initialBranch);
    await openRepository(path);
  }

  void setActiveTab(int index) {
    if (index < -1 || index >= _tabs.length) return;
    _activeIndex = index;
    _saveSession();
    _notify();
    final tab = activeTab;
    if (tab != null) {
      unawaited(refreshTab(tab));
    }
  }

  void closeTab(int index) {
    if (index < 0 || index >= _tabs.length) return;
    _tabs.removeAt(index);
    if (_tabs.isEmpty) {
      _activeIndex = -1;
    } else if (_activeIndex >= _tabs.length) {
      _activeIndex = _tabs.length - 1;
    }
    _saveSession();
    _notify();
  }

  void showWelcomeTab() {
    _activeIndex = -1;
    _notify();
  }

  Future<void> removeRecentRepository(String path) async {
    await _prefs?.removeRecentRepository(path);
    if (_prefs != null) {
      _recentRepositories = _prefs.getRecentRepositories();
    }
    _notify();
  }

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
      final (branch, files) = await _gitService.status(
        tab.repoRoot,
        showIgnored: _showIgnoredFiles,
      );
      final opState = await _gitService.operationState(tab.repoRoot);
      final refs = await _gitService.refs(tab.repoRoot);

      tab.branchStatus = branch;
      tab.files = files;
      tab.operationState = opState;
      tab.refs = refs;

      final gDir = tab.gitDirPath;
      if (gDir != null) {
        final idxFile = File(p.join(gDir, 'index'));
        final headFile = File(p.join(gDir, 'HEAD'));
        tab.lastIndexMtime =
            idxFile.existsSync() ? idxFile.lastModifiedSync() : null;
        tab.lastHeadMtime =
            headFile.existsSync() ? headFile.lastModifiedSync() : null;
      }
    } catch (e) {
      tab.lastError = e.toString();
    } finally {
      tab.isRefreshing = false;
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

  Future<void> stageAll(RepoTabState tab) async {
    await runCommand(tab, () => _gitService.stageAll(tab.repoRoot));
  }

  Future<void> unstageAll(RepoTabState tab) async {
    await runCommand(tab, () => _gitService.unstageAll(tab.repoRoot));
  }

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
  }) async {
    await runCommand(
      tab,
      () => _gitService.addToGitignore(
        tab.repoRoot,
        pattern,
        localExclude: localExclude,
      ),
    );
  }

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
  ) async {
    await runCommand(
      tab,
      () => _gitService.runner.run(
        ['mv', '--', oldPath, newPath],
        workingDirectory: tab.repoRoot,
      ),
    );
  }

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
    tab.filter = filter;
    _saveSession();
    _notify();
    if (needsIgnoredReload) {
      unawaited(refreshTab(tab));
    }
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
    _saveSession();
    _notify();
  }

  void selectDirectory(RepoTabState tab, String relPath) {
    tab.selectedDirPath = relPath;
    _saveSession();
    _notify();
  }

  void toggleIncludeSubdirectories(RepoTabState tab) {
    tab.includeSubdirectories = !tab.includeSubdirectories;
    _saveSession();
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
  // Layout & preferences toggles
  // ---------------------------------------------------------------------------

  void setThemeMode(ThemeMode mode) {
    _themeMode = mode;
    unawaited(_prefs?.setThemeMode(mode));
    _notify();
  }

  void toggleLeftPane() {
    _leftPaneVisible = !_leftPaneVisible;
    unawaited(_prefs?.setLeftPaneVisible(_leftPaneVisible));
    _saveSession();
    _notify();
  }

  void toggleInspectorPane() {
    _inspectorPaneVisible = !_inspectorPaneVisible;
    unawaited(_prefs?.setInspectorPaneVisible(_inspectorPaneVisible));
    _saveSession();
    _notify();
  }

  void setLeftPaneMode(LeftPaneMode mode) {
    _leftPaneMode = mode;
    unawaited(_prefs?.setLeftPaneMode(mode.name));
    _saveSession();
    _notify();
  }

  void setInspectorTab(InspectorTab tab) {
    _inspectorTab = tab;
    _saveSession();
    _notify();
  }

  void toggleConsole() {
    _consoleExpanded = !_consoleExpanded;
    _saveSession();
    _notify();
  }

  void setLeftPaneWidth(double width) {
    _leftPaneWidth = width.clamp(160.0, 420.0);
    _saveSession();
    _notify();
  }

  void setRightPaneWidth(double width) {
    _rightPaneWidth = width.clamp(280.0, 800.0);
    _saveSession();
    _notify();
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
    if (_tabs.isEmpty) return null;
    return SessionSnapshot(
      tabs: [
        for (final t in _tabs)
          SessionTab.repository(
            path: t.repoRoot,
            selectedDirPath: t.selectedDirPath,
            includeSubdirectories: t.includeSubdirectories,
            statusFilter: t.filter.name,
            searchQuery: t.searchQuery,
            sortColumn: t.sortColumn.name,
            sortAscending: t.sortAscending,
            focusedPath: t.focusedPath,
          ),
      ],
      activeIndex: _activeIndex,
      savedAt: DateTime.now(),
      leftPaneVisible: _leftPaneVisible,
      inspectorPaneVisible: _inspectorPaneVisible,
      consoleExpanded: _consoleExpanded,
      inspectorTab: _inspectorTab.name,
      leftPaneMode: _leftPaneMode.name,
      leftPaneWidth: _leftPaneWidth,
      rightPaneWidth: _rightPaneWidth,
    );
  }

  void _saveSession() {
    final snap = buildSessionSnapshot();
    if (snap != null) {
      unawaited(_prefs?.setLastSession(snap));
    }
  }

  Future<void> restoreSession() async {
    final snap = _pendingSession;
    if (snap == null) return;
    _pendingSession = null;
    _leftPaneVisible = snap.leftPaneVisible;
    _inspectorPaneVisible = snap.inspectorPaneVisible;
    _consoleExpanded = snap.consoleExpanded;
    if (snap.leftPaneWidth != null) _leftPaneWidth = snap.leftPaneWidth!;
    if (snap.rightPaneWidth != null) _rightPaneWidth = snap.rightPaneWidth!;
    for (final tab in snap.tabs) {
      if (!tab.isEditor) {
        await openRepository(tab.path);
      }
    }
    if (snap.activeIndex >= 0 && snap.activeIndex < _tabs.length) {
      setActiveTab(snap.activeIndex);
    }
    _notify();
  }

  @override
  void dispose() {
    _isDisposed = true;
    _pollTimer?.cancel();
    super.dispose();
  }
}
