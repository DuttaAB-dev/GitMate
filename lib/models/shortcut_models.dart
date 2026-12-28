import 'package:flutter/services.dart';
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
enum AppShortcutAction implements ShortcutCommand {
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

  @override
  final String label;
  final ShortcutCategory category;
  @override
  final List<KeyBinding> defaults;
}

/// The effective shortcut set of this app.
typedef ShortcutMap = ShortcutBindings<AppShortcutAction>;

/// Every command with its default shortcuts.
const defaultShortcuts = ShortcutMap(AppShortcutAction.values);
