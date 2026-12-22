import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:smart_vcs_kit/smart_vcs_kit.dart';

export 'package:smart_vcs_kit/smart_vcs_kit.dart' show KeyBinding;

enum ShortcutCategory {
  general('General'),
  tabs('Tabs & Repositories'),
  edit('Selection'),
  view('View'),
  git('Git'),
  hosting('Hosting');

  const ShortcutCategory(this.label);
  final String label;
}

const _pg = LogicalKeyboardKey.pageUp;
const _pd = LogicalKeyboardKey.pageDown;

/// Every command that can have a keyboard shortcut, with its defaults (D6).
/// The `name` is the stored id, so do not rename values.
enum AppShortcutAction {
  // General
  searchActions('Search Actions', ShortcutCategory.general, [
    KeyBinding(LogicalKeyboardKey.keyP, primary: true, shift: true),
  ]),
  settings('Open Settings', ShortcutCategory.general, [
    KeyBinding(LogicalKeyboardKey.comma, primary: true),
  ]),
  showShortcuts('Show Keyboard Shortcuts', ShortcutCategory.general, [
    KeyBinding(LogicalKeyboardKey.slash, primary: true),
  ]),
  quit('Exit / Quit', ShortcutCategory.general, [
    KeyBinding(LogicalKeyboardKey.keyQ, primary: true),
  ]),

  // Tabs & repositories
  newTab('New Tab', ShortcutCategory.tabs, [
    KeyBinding(LogicalKeyboardKey.keyT, primary: true),
  ]),
  openRepository('Open Repository', ShortcutCategory.tabs, [
    KeyBinding(LogicalKeyboardKey.keyO, primary: true),
  ]),
  clone('Clone Repository', ShortcutCategory.tabs, [
    KeyBinding(LogicalKeyboardKey.keyO, primary: true, shift: true),
  ]),
  initRepository('Initialize Repository', ShortcutCategory.tabs, []),
  openReviewPatch('Open Review Patch', ShortcutCategory.tabs, []),
  closeTab('Close Active Tab', ShortcutCategory.tabs, [
    KeyBinding(LogicalKeyboardKey.keyW, primary: true),
  ]),
  nextTab('Next Tab', ShortcutCategory.tabs, [
    KeyBinding(LogicalKeyboardKey.tab, control: true),
  ]),
  previousTab('Previous Tab', ShortcutCategory.tabs, [
    KeyBinding(LogicalKeyboardKey.tab, control: true, shift: true),
  ]),
  moveTabLeft('Move Tab Left', ShortcutCategory.tabs, [
    KeyBinding(_pg, control: true, shift: true),
  ]),
  moveTabRight('Move Tab Right', ShortcutCategory.tabs, [
    KeyBinding(_pd, control: true, shift: true),
  ]),

  // Selection
  selectAll('Select All Files', ShortcutCategory.edit, [
    KeyBinding(LogicalKeyboardKey.keyA, primary: true),
  ]),
  clearSelection('Clear File Selection', ShortcutCategory.edit, []),
  copySelectedPaths('Copy Selected File Path(s)', ShortcutCategory.edit, [
    KeyBinding(LogicalKeyboardKey.keyC, primary: true, shift: true),
  ]),

  // View
  refresh('Refresh Repository', ShortcutCategory.view, [
    KeyBinding(LogicalKeyboardKey.f5),
    KeyBinding(LogicalKeyboardKey.keyR, primary: true),
  ]),
  toggleDirectoriesPane('Toggle Project Pane', ShortcutCategory.view, [
    KeyBinding(LogicalKeyboardKey.keyB, primary: true),
  ]),
  toggleInspectorPane('Toggle Inspector Pane', ShortcutCategory.view, [
    KeyBinding(LogicalKeyboardKey.keyB, primary: true, alt: true),
  ]),
  toggleExpandedDiff('Expand / Restore Diff View', ShortcutCategory.view, [
    KeyBinding(LogicalKeyboardKey.f11),
    KeyBinding(LogicalKeyboardKey.keyD, primary: true, shift: true),
  ]),
  toggleConsole('Toggle Git Console', ShortcutCategory.view, [
    KeyBinding(LogicalKeyboardKey.backquote, control: true),
  ]),
  toggleTerminal('Toggle Terminal', ShortcutCategory.view, [
    KeyBinding(LogicalKeyboardKey.f12, alt: true),
  ]),

  // Git
  pull('Pull', ShortcutCategory.git, [
    KeyBinding(LogicalKeyboardKey.keyU, primary: true),
  ]),
  fetch('Fetch', ShortcutCategory.git, [
    KeyBinding(LogicalKeyboardKey.keyF, primary: true, shift: true),
  ]),
  commit('Commit Changes', ShortcutCategory.git, [
    KeyBinding(LogicalKeyboardKey.keyK, primary: true),
  ]),
  push('Push', ShortcutCategory.git, [
    KeyBinding(LogicalKeyboardKey.keyK, primary: true, shift: true),
  ]),
  stageSelected('Stage Selected', ShortcutCategory.git, [
    KeyBinding(LogicalKeyboardKey.keyA, primary: true, shift: true),
  ]),
  unstageSelected('Unstage Selected', ShortcutCategory.git, [
    KeyBinding(LogicalKeyboardKey.keyU, primary: true, shift: true),
  ]),
  discardSelected('Discard Selected Changes', ShortcutCategory.git, []),
  stash('Stash Changes', ShortcutCategory.git, [
    KeyBinding(LogicalKeyboardKey.keyS, primary: true, shift: true),
  ]),
  switchBranch('Switch Branch', ShortcutCategory.git, [
    KeyBinding(LogicalKeyboardKey.keyB, primary: true, shift: true),
  ]),
  merge('Merge…', ShortcutCategory.git, [
    KeyBinding(LogicalKeyboardKey.keyM, primary: true, shift: true),
  ]),
  log('Log / History', ShortcutCategory.git, [
    KeyBinding(LogicalKeyboardKey.keyL, primary: true),
  ]),
  graph('Log / Graph', ShortcutCategory.git, [
    KeyBinding(LogicalKeyboardKey.keyG, primary: true),
  ]),
  exportForReview('Export Changes for Review', ShortcutCategory.git, [
    KeyBinding(LogicalKeyboardKey.keyE, primary: true, shift: true),
  ]);

  const AppShortcutAction(this.label, this.category, this.defaults);

  final String label;
  final ShortcutCategory category;
  final List<KeyBinding> defaults;

  static AppShortcutAction? tryParse(String name) {
    for (final a in values) {
      if (a.name == name) return a;
    }
    return null;
  }
}

/// The effective shortcut set: defaults plus the user's overrides.
@immutable
class ShortcutMap {
  const ShortcutMap([this.overrides = const {}]);

  /// Actions whose bindings differ from the defaults (empty list = none).
  final Map<AppShortcutAction, List<KeyBinding>> overrides;

  List<KeyBinding> of(AppShortcutAction action) =>
      overrides[action] ?? action.defaults;

  bool isCustomized(AppShortcutAction action) => overrides.containsKey(action);

  /// First binding's label, for menus; null when the action has none.
  String? labelOf(AppShortcutAction action, {required bool isMacOs}) {
    final bindings = of(action);
    return bindings.isEmpty ? null : bindings.first.label(isMacOs: isMacOs);
  }

  /// The other action that already uses [binding], if any.
  AppShortcutAction? conflictFor(
    KeyBinding binding, {
    required bool isMacOs,
    AppShortcutAction? except,
  }) {
    for (final a in AppShortcutAction.values) {
      if (a == except) continue;
      if (of(a).any((b) => b.sameKeysAs(binding, isMacOs: isMacOs))) {
        return a;
      }
    }
    return null;
  }

  /// Returns a copy with [action] bound to [bindings]; the same keys are
  /// removed from any other action so each key press has one meaning.
  ShortcutMap withBindings(
    AppShortcutAction action,
    List<KeyBinding> bindings, {
    required bool isMacOs,
  }) {
    final next = <AppShortcutAction, List<KeyBinding>>{};
    for (final a in AppShortcutAction.values) {
      if (a == action) continue;
      final current = of(a);
      final kept = [
        for (final b in current)
          if (!bindings.any((n) => n.sameKeysAs(b, isMacOs: isMacOs))) b,
      ];
      if (kept.length != current.length || overrides.containsKey(a)) {
        next[a] = kept;
      }
    }
    next[action] = List.unmodifiable(bindings);
    return ShortcutMap(_normalized(next));
  }

  ShortcutMap reset(AppShortcutAction action) =>
      ShortcutMap(Map.of(overrides)..remove(action));

  /// Drops overrides that equal the defaults.
  static Map<AppShortcutAction, List<KeyBinding>> _normalized(
    Map<AppShortcutAction, List<KeyBinding>> map,
  ) => {
    for (final e in map.entries)
      if (!listEquals(e.value, e.key.defaults)) e.key: e.value,
  };

  Map<String, List<String>> toJson() => {
    for (final e in overrides.entries)
      e.key.name: [for (final b in e.value) b.serialize()],
  };

  static ShortcutMap fromJson(Map<String, dynamic> json) {
    final map = <AppShortcutAction, List<KeyBinding>>{};
    for (final e in json.entries) {
      final action = AppShortcutAction.tryParse(e.key);
      final raw = e.value;
      if (action == null || raw is! List) continue;
      map[action] = [
        for (final r in raw)
          if (r is String) ?KeyBinding.tryParse(r),
      ];
    }
    return ShortcutMap(_normalized(map));
  }
}
