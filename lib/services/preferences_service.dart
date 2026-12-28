import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smart_vcs_kit/smart_vcs_kit.dart';

import '../models/session_models.dart';
import '../models/shortcut_models.dart';
import '../models/toolbar_models.dart';

/// Persists application preferences using the `smart_git_` key prefix (D5).
class PreferencesService {
  PreferencesService(this._prefs);

  final SharedPreferences _prefs;

  static const _prefix = 'smart_git_';

  static const _keyRecentRepos = '${_prefix}recent_repositories';
  static const _keyRecentCloneUrls = '${_prefix}recent_clone_urls';
  static const _keyRecentCommitMsgs = '${_prefix}recent_commit_messages';
  static const _keyGitPath = '${_prefix}custom_git_executable';
  static const _keyDefaultCloneDir = '${_prefix}default_clone_dir';
  static const _keyMergeTool = '${_prefix}merge_tool_command';
  static const _keyConflictStyle = '${_prefix}merge_conflict_style';
  static const _keyRerereEnabled = '${_prefix}rerere_enabled';
  static const _keyAutoOpenResolver = '${_prefix}auto_open_conflict_resolver';
  static const _keyThemeMode = '${_prefix}theme_mode';
  static const _keyDiffViewMode = '${_prefix}diff_view_mode';
  static const _keyDiffIgnoreWhitespace = '${_prefix}diff_ignore_whitespace';
  static const _keyDiffContextLines = '${_prefix}diff_context_lines';
  static const _keyDiffWordDiff = '${_prefix}diff_word_diff';
  static const _keyRenameDetection = '${_prefix}rename_detection';
  static const _keyShowIgnored = '${_prefix}show_ignored_files';
  static const _keyUntrackedMode = '${_prefix}untracked_files_mode';
  static const _keyShowSubmoduleChanges = '${_prefix}show_submodule_changes';
  static const _keyLogPageSize = '${_prefix}log_page_size';
  static const _keyGraphTopoOrder = '${_prefix}graph_topo_order';
  static const _keyShowRemoteInGraph = '${_prefix}show_remote_branches_in_graph';
  static const _keyRelativeDates = '${_prefix}relative_dates';
  static const _keyAutoFetchEnabled = '${_prefix}auto_fetch_enabled';
  static const _keyAutoFetchInterval = '${_prefix}auto_fetch_interval_minutes';
  static const _keyPullMode = '${_prefix}pull_mode';
  static const _keyAutostash = '${_prefix}autostash';
  static const _keyPruneOnFetch = '${_prefix}prune_on_fetch';
  static const _keyFetchTags = '${_prefix}fetch_tags';
  static const _keyPushAutoSetupRemote = '${_prefix}push_auto_setup_remote';
  static const _keyConfirmBeforePush = '${_prefix}confirm_before_push';
  static const _keySignOffDefault = '${_prefix}sign_off_default';
  static const _keySubjectLengthGuide = '${_prefix}subject_length_guide';
  static const _keyShowCommitAndPush = '${_prefix}show_commit_and_push';
  static const _keyMenuBarPlacement = '${_prefix}menu_bar_placement';
  static const _keyWindowControlsPosition = '${_prefix}window_controls_position';
  static const _keyUseMacOsGlobalMenuBar = '${_prefix}use_macos_global_menu_bar';
  static const _keyUiFontFamily = '${_prefix}ui_font_family';
  static const _keyMonospaceFontFamily = '${_prefix}monospace_font_family';
  static const _keyMonospaceFontSize = '${_prefix}monospace_font_size';
  static const _keyToolbarVisible = '${_prefix}toolbar_visible';
  static const _keyToolbarStyle = '${_prefix}toolbar_style';
  static const _keyToolbarPlacement = '${_prefix}toolbar_placement';
  static const _keyToolbarHiddenItems = '${_prefix}toolbar_hidden_items';
  static const _keyLeftPaneVisible = '${_prefix}directories_pane_visible';
  static const _keyInspectorPaneVisible = '${_prefix}inspector_pane_visible';
  static const _keyLeftPaneMode = '${_prefix}left_pane_mode';
  static const _keyPaneLayout = 'smart_git_pane_layout';
  static const _keyShortcuts = '${_prefix}keyboard_shortcuts';
  static const _keyLastSession = '${_prefix}last_session';
  static const _keyEditorSettings = '${_prefix}editor_settings';
  static const _keyCustomGhPath = '${_prefix}hosting_custom_gh_path';
  static const _keyCustomGlabPath = '${_prefix}hosting_custom_glab_path';
  static const _keyGheHosts = '${_prefix}hosting_ghe_hosts';
  static const _keyGitlabHosts = '${_prefix}hosting_gitlab_hosts';
  static const _keyHostingMergeMethod = '${_prefix}hosting_default_merge_method';
  static const _keyHostingDeleteBranch =
      '${_prefix}hosting_delete_branch_after_merge';
  static const _keyHostingDraftDefault = '${_prefix}hosting_draft_by_default';
  static const _keyHostingShowCiDot =
      '${_prefix}hosting_show_ci_on_branch_chip';

  static Future<PreferencesService> create() async {
    final prefs = await SharedPreferences.getInstance();
    return PreferencesService(prefs);
  }

  Future<void> reload() => _prefs.reload();

  Future<void> resetAll() async {
    final keys = _prefs.getKeys().where((k) => k.startsWith(_prefix)).toList();
    for (final k in keys) {
      await _prefs.remove(k);
    }
  }

  List<RecentRepository> getRecentRepositories() {
    final rawList = _prefs.getStringList(_keyRecentRepos) ?? const [];
    final items = <RecentRepository>[];
    for (final raw in rawList) {
      try {
        final decoded = jsonDecode(raw) as Map<String, dynamic>;
        final repo = RecentRepository.fromJson(decoded);
        if (repo.path.isNotEmpty) items.add(repo);
      } catch (_) {}
    }
    return items;
  }

  Future<void> addRecentRepository(String path, String name) async {
    final existing = getRecentRepositories()
        .where((e) => e.path != path)
        .toList();
    existing.insert(
      0,
      RecentRepository(path: path, name: name, lastOpened: DateTime.now()),
    );
    await _prefs.setStringList(
      _keyRecentRepos,
      existing.take(12).map((e) => jsonEncode(e.toJson())).toList(),
    );
  }

  Future<void> removeRecentRepository(String path) async {
    final updated = getRecentRepositories()
        .where((e) => e.path != path)
        .map((e) => jsonEncode(e.toJson()))
        .toList();
    await _prefs.setStringList(_keyRecentRepos, updated);
  }

  Future<void> clearRecentRepositories() => _prefs.remove(_keyRecentRepos);

  List<String> getRecentCloneUrls() =>
      _prefs.getStringList(_keyRecentCloneUrls) ?? const [];

  Future<void> addRecentCloneUrl(String url) async {
    final clean = url.trim();
    if (clean.isEmpty) return;
    final list = getRecentCloneUrls().where((u) => u != clean).toList();
    list.insert(0, clean);
    await _prefs.setStringList(_keyRecentCloneUrls, list.take(15).toList());
  }

  List<String> getRecentCommitMessages() =>
      _prefs.getStringList(_keyRecentCommitMsgs) ?? const [];

  Future<void> addRecentCommitMessage(String message) async {
    final clean = message.trim();
    if (clean.isEmpty) return;
    final list = getRecentCommitMessages().where((m) => m != clean).toList();
    list.insert(0, clean);
    await _prefs.setStringList(_keyRecentCommitMsgs, list.take(15).toList());
  }

  String? getCustomGitExecutable() => _prefs.getString(_keyGitPath);
  Future<void> setCustomGitExecutable(String? path) async {
    if (path == null || path.trim().isEmpty) {
      await _prefs.remove(_keyGitPath);
    } else {
      await _prefs.setString(_keyGitPath, path.trim());
    }
  }

  String? getDefaultCloneDir() => _prefs.getString(_keyDefaultCloneDir);
  Future<void> setDefaultCloneDir(String? dir) async {
    if (dir == null || dir.trim().isEmpty) {
      await _prefs.remove(_keyDefaultCloneDir);
    } else {
      await _prefs.setString(_keyDefaultCloneDir, dir.trim());
    }
  }

  String? getMergeToolCommand() => _prefs.getString(_keyMergeTool);
  Future<void> setMergeToolCommand(String? cmd) async {
    if (cmd == null || cmd.trim().isEmpty) {
      await _prefs.remove(_keyMergeTool);
    } else {
      await _prefs.setString(_keyMergeTool, cmd.trim());
    }
  }

  String getMergeConflictStyle() =>
      _prefs.getString(_keyConflictStyle) ?? 'zdiff3';
  Future<void> setMergeConflictStyle(String style) =>
      _prefs.setString(_keyConflictStyle, style);

  bool getRerereEnabled() => _prefs.getBool(_keyRerereEnabled) ?? false;
  Future<void> setRerereEnabled(bool enabled) =>
      _prefs.setBool(_keyRerereEnabled, enabled);

  bool getAutoOpenConflictResolver() =>
      _prefs.getBool(_keyAutoOpenResolver) ?? true;
  Future<void> setAutoOpenConflictResolver(bool value) =>
      _prefs.setBool(_keyAutoOpenResolver, value);

  ThemeMode getThemeMode() {
    switch (_prefs.getString(_keyThemeMode)) {
      case 'light':
        return ThemeMode.light;
      case 'system':
        return ThemeMode.system;
      case 'dark':
      default:
        return ThemeMode.dark;
    }
  }

  Future<void> setThemeMode(ThemeMode mode) =>
      _prefs.setString(_keyThemeMode, mode.name);

  DiffViewMode getDiffViewMode() =>
      _prefs.getString(_keyDiffViewMode) == 'unified'
          ? DiffViewMode.unified
          : DiffViewMode.sideBySide;

  Future<void> setDiffViewMode(DiffViewMode mode) =>
      _prefs.setString(_keyDiffViewMode, mode.name);

  bool getDiffIgnoreWhitespace() =>
      _prefs.getBool(_keyDiffIgnoreWhitespace) ?? false;
  Future<void> setDiffIgnoreWhitespace(bool value) =>
      _prefs.setBool(_keyDiffIgnoreWhitespace, value);

  int getDiffContextLines() => _prefs.getInt(_keyDiffContextLines) ?? 3;
  Future<void> setDiffContextLines(int lines) =>
      _prefs.setInt(_keyDiffContextLines, lines.clamp(0, 50));

  bool getDiffWordDiff() => _prefs.getBool(_keyDiffWordDiff) ?? false;
  Future<void> setDiffWordDiff(bool value) =>
      _prefs.setBool(_keyDiffWordDiff, value);

  bool getRenameDetection() => _prefs.getBool(_keyRenameDetection) ?? true;
  Future<void> setRenameDetection(bool value) =>
      _prefs.setBool(_keyRenameDetection, value);

  bool getShowIgnoredFiles() => _prefs.getBool(_keyShowIgnored) ?? false;
  Future<void> setShowIgnoredFiles(bool value) =>
      _prefs.setBool(_keyShowIgnored, value);

  String getUntrackedFilesMode() =>
      _prefs.getString(_keyUntrackedMode) ?? 'all';
  Future<void> setUntrackedFilesMode(String mode) =>
      _prefs.setString(_keyUntrackedMode, mode);

  bool getShowSubmoduleChanges() =>
      _prefs.getBool(_keyShowSubmoduleChanges) ?? true;
  Future<void> setShowSubmoduleChanges(bool value) =>
      _prefs.setBool(_keyShowSubmoduleChanges, value);

  int getLogPageSize() => (_prefs.getInt(_keyLogPageSize) ?? 500).clamp(50, 2000);
  Future<void> setLogPageSize(int size) =>
      _prefs.setInt(_keyLogPageSize, size.clamp(50, 2000));

  bool getGraphTopoOrder() => _prefs.getBool(_keyGraphTopoOrder) ?? true;
  Future<void> setGraphTopoOrder(bool value) =>
      _prefs.setBool(_keyGraphTopoOrder, value);

  bool getShowRemoteBranchesInGraph() =>
      _prefs.getBool(_keyShowRemoteInGraph) ?? true;
  Future<void> setShowRemoteBranchesInGraph(bool value) =>
      _prefs.setBool(_keyShowRemoteInGraph, value);

  bool getRelativeDates() => _prefs.getBool(_keyRelativeDates) ?? true;
  Future<void> setRelativeDates(bool value) =>
      _prefs.setBool(_keyRelativeDates, value);

  bool getAutoFetchEnabled() => _prefs.getBool(_keyAutoFetchEnabled) ?? true;
  Future<void> setAutoFetchEnabled(bool value) =>
      _prefs.setBool(_keyAutoFetchEnabled, value);

  int getAutoFetchIntervalMinutes() =>
      _prefs.getInt(_keyAutoFetchInterval) ?? 10;
  Future<void> setAutoFetchIntervalMinutes(int minutes) =>
      _prefs.setInt(_keyAutoFetchInterval, minutes);

  String getPullMode() => _prefs.getString(_keyPullMode) ?? 'merge';
  Future<void> setPullMode(String mode) =>
      _prefs.setString(_keyPullMode, mode);

  bool getAutostash() => _prefs.getBool(_keyAutostash) ?? false;
  Future<void> setAutostash(bool value) =>
      _prefs.setBool(_keyAutostash, value);

  bool getPruneOnFetch() => _prefs.getBool(_keyPruneOnFetch) ?? true;
  Future<void> setPruneOnFetch(bool value) =>
      _prefs.setBool(_keyPruneOnFetch, value);

  bool getFetchTags() => _prefs.getBool(_keyFetchTags) ?? true;
  Future<void> setFetchTags(bool value) =>
      _prefs.setBool(_keyFetchTags, value);

  bool getPushAutoSetupRemote() =>
      _prefs.getBool(_keyPushAutoSetupRemote) ?? true;
  Future<void> setPushAutoSetupRemote(bool value) =>
      _prefs.setBool(_keyPushAutoSetupRemote, value);

  bool getConfirmBeforePush() => _prefs.getBool(_keyConfirmBeforePush) ?? true;
  Future<void> setConfirmBeforePush(bool value) =>
      _prefs.setBool(_keyConfirmBeforePush, value);

  bool getSignOffDefault() => _prefs.getBool(_keySignOffDefault) ?? false;
  Future<void> setSignOffDefault(bool value) =>
      _prefs.setBool(_keySignOffDefault, value);

  int getSubjectLengthGuide() => _prefs.getInt(_keySubjectLengthGuide) ?? 50;
  Future<void> setSubjectLengthGuide(int length) =>
      _prefs.setInt(_keySubjectLengthGuide, length.clamp(40, 100));

  bool getShowCommitAndPush() => _prefs.getBool(_keyShowCommitAndPush) ?? true;
  Future<void> setShowCommitAndPush(bool value) =>
      _prefs.setBool(_keyShowCommitAndPush, value);

  MenuBarPlacement getMenuBarPlacement() {
    return _prefs.getString(_keyMenuBarPlacement) ==
            MenuBarPlacement.belowTitleBar.name
        ? MenuBarPlacement.belowTitleBar
        : MenuBarPlacement.insideTitleBar;
  }

  Future<void> setMenuBarPlacement(MenuBarPlacement placement) =>
      _prefs.setString(_keyMenuBarPlacement, placement.name);

  WindowControlsPosition getWindowControlsPosition() {
    switch (_prefs.getString(_keyWindowControlsPosition)) {
      case 'left':
        return WindowControlsPosition.left;
      case 'right':
        return WindowControlsPosition.right;
      case 'auto':
      default:
        return WindowControlsPosition.auto;
    }
  }

  Future<void> setWindowControlsPosition(WindowControlsPosition pos) =>
      _prefs.setString(_keyWindowControlsPosition, pos.name);

  bool getUseMacOsGlobalMenuBar() =>
      _prefs.getBool(_keyUseMacOsGlobalMenuBar) ?? false;

  Future<void> setUseMacOsGlobalMenuBar(bool value) =>
      _prefs.setBool(_keyUseMacOsGlobalMenuBar, value);

  String? getUiFontFamily() {
    final v = _prefs.getString(_keyUiFontFamily)?.trim();
    return (v == null || v.isEmpty) ? null : v;
  }

  Future<void> setUiFontFamily(String? family) async {
    if (family == null || family.trim().isEmpty) {
      await _prefs.remove(_keyUiFontFamily);
    } else {
      await _prefs.setString(_keyUiFontFamily, family.trim());
    }
  }

  String? getMonospaceFontFamily() {
    final v = _prefs.getString(_keyMonospaceFontFamily)?.trim();
    return (v == null || v.isEmpty) ? null : v;
  }

  Future<void> setMonospaceFontFamily(String? family) async {
    if (family == null || family.trim().isEmpty) {
      await _prefs.remove(_keyMonospaceFontFamily);
    } else {
      await _prefs.setString(_keyMonospaceFontFamily, family.trim());
    }
  }

  double getMonospaceFontSize() =>
      (_prefs.getDouble(_keyMonospaceFontSize) ?? 12.0).clamp(9.0, 20.0);

  Future<void> setMonospaceFontSize(double size) =>
      _prefs.setDouble(_keyMonospaceFontSize, size.clamp(9.0, 20.0));

  bool getToolbarVisible() => _prefs.getBool(_keyToolbarVisible) ?? true;
  Future<void> setToolbarVisible(bool value) =>
      _prefs.setBool(_keyToolbarVisible, value);

  ToolbarStyle getToolbarStyle() =>
      _prefs.getString(_keyToolbarStyle) == ToolbarStyle.iconsOnly.name
          ? ToolbarStyle.iconsOnly
          : ToolbarStyle.iconsAndLabels;

  Future<void> setToolbarStyle(ToolbarStyle style) =>
      _prefs.setString(_keyToolbarStyle, style.name);

  ToolbarPlacement getToolbarPlacement() =>
      ToolbarPlacement.parse(_prefs.getString(_keyToolbarPlacement));

  Future<void> setToolbarPlacement(ToolbarPlacement placement) =>
      _prefs.setString(_keyToolbarPlacement, placement.name);

  Set<ToolbarItem> getHiddenToolbarItems() => {
    for (final name
        in _prefs.getStringList(_keyToolbarHiddenItems) ?? const <String>[])
      ?ToolbarItem.tryParse(name),
  };

  Future<void> setHiddenToolbarItems(Set<ToolbarItem> items) async {
    if (items.isEmpty) {
      await _prefs.remove(_keyToolbarHiddenItems);
    } else {
      await _prefs.setStringList(_keyToolbarHiddenItems, [
        for (final i in items) i.name,
      ]);
    }
  }

  bool getLeftPaneVisible() => _prefs.getBool(_keyLeftPaneVisible) ?? true;
  Future<void> setLeftPaneVisible(bool value) =>
      _prefs.setBool(_keyLeftPaneVisible, value);

  bool getInspectorPaneVisible() =>
      _prefs.getBool(_keyInspectorPaneVisible) ?? true;
  Future<void> setInspectorPaneVisible(bool value) =>
      _prefs.setBool(_keyInspectorPaneVisible, value);

  String getLeftPaneMode() => _prefs.getString(_keyLeftPaneMode) ?? 'files';
  Future<void> setLeftPaneMode(String mode) =>
      _prefs.setString(_keyLeftPaneMode, mode);

  String? getPaneLayoutJson() => _prefs.getString(_keyPaneLayout);
  Future<void> setPaneLayoutJson(String json) =>
      _prefs.setString(_keyPaneLayout, json);

  ShortcutMap getShortcuts() {
    final raw = _prefs.getString(_keyShortcuts);
    if (raw == null || raw.isEmpty) return defaultShortcuts;
    try {
      return ShortcutMap.fromJson(AppShortcutAction.values, jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      return defaultShortcuts;
    }
  }

  Future<void> setShortcuts(ShortcutMap shortcuts) async {
    if (shortcuts.overrides.isEmpty) {
      await _prefs.remove(_keyShortcuts);
    } else {
      await _prefs.setString(_keyShortcuts, jsonEncode(shortcuts.toJson()));
    }
  }

  SessionSnapshot? getLastSession() {
    final raw = _prefs.getString(_keyLastSession);
    if (raw == null || raw.isEmpty) return null;
    try {
      return SessionSnapshot.fromJson(jsonDecode(raw));
    } catch (_) {
      return null;
    }
  }

  Future<void> setLastSession(SessionSnapshot? snapshot) async {
    if (snapshot == null) {
      await _prefs.remove(_keyLastSession);
    } else {
      await _prefs.setString(_keyLastSession, jsonEncode(snapshot.toJson()));
    }
  }

  Future<void> setLastSessionJson(String encodedSession) =>
      _prefs.setString(_keyLastSession, encodedSession);

  EditorSettings getEditorSettings() {
    final raw = _prefs.getString(_keyEditorSettings);
    if (raw == null || raw.isEmpty) return const EditorSettings();
    try {
      return EditorSettings.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      return const EditorSettings();
    }
  }

  Future<void> setEditorSettings(EditorSettings settings) async {
    if (settings == const EditorSettings()) {
      await _prefs.remove(_keyEditorSettings);
    } else {
      await _prefs.setString(_keyEditorSettings, jsonEncode(settings.toJson()));
    }
  }

  String? getCustomGhPath() => _prefs.getString(_keyCustomGhPath);
  Future<void> setCustomGhPath(String? path) async {
    if (path == null || path.trim().isEmpty) {
      await _prefs.remove(_keyCustomGhPath);
    } else {
      await _prefs.setString(_keyCustomGhPath, path.trim());
    }
  }

  String? getCustomGlabPath() => _prefs.getString(_keyCustomGlabPath);
  Future<void> setCustomGlabPath(String? path) async {
    if (path == null || path.trim().isEmpty) {
      await _prefs.remove(_keyCustomGlabPath);
    } else {
      await _prefs.setString(_keyCustomGlabPath, path.trim());
    }
  }

  List<String> getGheHosts() => _prefs.getStringList(_keyGheHosts) ?? const [];
  Future<void> setGheHosts(List<String> hosts) =>
      _prefs.setStringList(_keyGheHosts, hosts);

  List<String> getGitlabHosts() =>
      _prefs.getStringList(_keyGitlabHosts) ?? const [];
  Future<void> setGitlabHosts(List<String> hosts) =>
      _prefs.setStringList(_keyGitlabHosts, hosts);

  String getHostingDefaultMergeMethod() =>
      _prefs.getString(_keyHostingMergeMethod) ?? 'squash';
  Future<void> setHostingDefaultMergeMethod(String method) =>
      _prefs.setString(_keyHostingMergeMethod, method);

  bool getHostingDeleteBranchAfterMerge() =>
      _prefs.getBool(_keyHostingDeleteBranch) ?? false;
  Future<void> setHostingDeleteBranchAfterMerge(bool value) =>
      _prefs.setBool(_keyHostingDeleteBranch, value);

  bool getHostingDraftByDefault() =>
      _prefs.getBool(_keyHostingDraftDefault) ?? false;
  Future<void> setHostingDraftByDefault(bool value) =>
      _prefs.setBool(_keyHostingDraftDefault, value);

  bool getHostingShowCiOnBranchChip() =>
      _prefs.getBool(_keyHostingShowCiDot) ?? true;
  Future<void> setHostingShowCiOnBranchChip(bool value) =>
      _prefs.setBool(_keyHostingShowCiDot, value);
}
