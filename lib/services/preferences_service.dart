import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smart_vcs_kit/smart_vcs_kit.dart';

import '../models/session_models.dart';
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
  static const _keyMergeTool = '${_prefix}merge_tool_command';
  static const _keyConflictStyle = '${_prefix}merge_conflict_style';
  static const _keyRerereEnabled = '${_prefix}rerere_enabled';
  static const _keyAutoOpenResolver = '${_prefix}auto_open_conflict_resolver';
  static const _keyThemeMode = '${_prefix}theme_mode';
  static const _keyDiffViewMode = '${_prefix}diff_view_mode';
  static const _keyShowIgnored = '${_prefix}show_ignored_files';
  static const _keyAutoFetchEnabled = '${_prefix}auto_fetch_enabled';
  static const _keyAutoFetchInterval = '${_prefix}auto_fetch_interval_minutes';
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
  static const _keyLastSession = '${_prefix}last_session';

  static Future<PreferencesService> create() async {
    final prefs = await SharedPreferences.getInstance();
    return PreferencesService(prefs);
  }

  Future<void> reload() => _prefs.reload();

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
    final raw = _prefs.getString(_keyThemeMode);
    return ThemeMode.values.firstWhere(
      (m) => m.name == raw,
      orElse: () => ThemeMode.system,
    );
  }

  Future<void> setThemeMode(ThemeMode mode) =>
      _prefs.setString(_keyThemeMode, mode.name);

  DiffViewMode getDiffViewMode() {
    final raw = _prefs.getString(_keyDiffViewMode);
    return DiffViewMode.values.firstWhere(
      (m) => m.name == raw,
      orElse: () => DiffViewMode.sideBySide,
    );
  }

  Future<void> setDiffViewMode(DiffViewMode mode) =>
      _prefs.setString(_keyDiffViewMode, mode.name);

  bool getShowIgnoredFiles() => _prefs.getBool(_keyShowIgnored) ?? false;
  Future<void> setShowIgnoredFiles(bool value) =>
      _prefs.setBool(_keyShowIgnored, value);

  bool getAutoFetchEnabled() => _prefs.getBool(_keyAutoFetchEnabled) ?? true;
  Future<void> setAutoFetchEnabled(bool value) =>
      _prefs.setBool(_keyAutoFetchEnabled, value);

  int getAutoFetchIntervalMinutes() =>
      _prefs.getInt(_keyAutoFetchInterval) ?? 10;
  Future<void> setAutoFetchIntervalMinutes(int minutes) =>
      _prefs.setInt(_keyAutoFetchInterval, minutes);

  String? getUiFontFamily() => _prefs.getString(_keyUiFontFamily);
  Future<void> setUiFontFamily(String? family) async {
    if (family == null || family.trim().isEmpty) {
      await _prefs.remove(_keyUiFontFamily);
    } else {
      await _prefs.setString(_keyUiFontFamily, family.trim());
    }
  }

  String? getMonospaceFontFamily() => _prefs.getString(_keyMonospaceFontFamily);
  Future<void> setMonospaceFontFamily(String? family) async {
    if (family == null || family.trim().isEmpty) {
      await _prefs.remove(_keyMonospaceFontFamily);
    } else {
      await _prefs.setString(_keyMonospaceFontFamily, family.trim());
    }
  }

  double getMonospaceFontSize() =>
      _prefs.getDouble(_keyMonospaceFontSize) ?? 12.0;
  Future<void> setMonospaceFontSize(double size) =>
      _prefs.setDouble(_keyMonospaceFontSize, size);

  bool getToolbarVisible() => _prefs.getBool(_keyToolbarVisible) ?? true;
  Future<void> setToolbarVisible(bool value) =>
      _prefs.setBool(_keyToolbarVisible, value);

  ToolbarStyle getToolbarStyle() {
    final raw = _prefs.getString(_keyToolbarStyle);
    return ToolbarStyle.values.firstWhere(
      (s) => s.name == raw,
      orElse: () => ToolbarStyle.iconAndLabel,
    );
  }

  Future<void> setToolbarStyle(ToolbarStyle style) =>
      _prefs.setString(_keyToolbarStyle, style.name);

  ToolbarPlacement getToolbarPlacement() {
    final raw = _prefs.getString(_keyToolbarPlacement);
    return ToolbarPlacement.values.firstWhere(
      (s) => s.name == raw,
      orElse: () => ToolbarPlacement.ownRow,
    );
  }

  Future<void> setToolbarPlacement(ToolbarPlacement placement) =>
      _prefs.setString(_keyToolbarPlacement, placement.name);

  Set<ToolbarItem> getToolbarHiddenItems() {
    final raw = _prefs.getStringList(_keyToolbarHiddenItems) ?? const [];
    final out = <ToolbarItem>{};
    for (final name in raw) {
      for (final item in ToolbarItem.values) {
        if (item.name == name) out.add(item);
      }
    }
    return out;
  }

  Future<void> setToolbarHiddenItems(Set<ToolbarItem> hidden) =>
      _prefs.setStringList(
        _keyToolbarHiddenItems,
        hidden.map((e) => e.name).toList(),
      );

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
}
