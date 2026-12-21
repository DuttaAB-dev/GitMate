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

/// Default shortcuts matching design spec D6.
/// Do not rename enum values once shipped.
enum AppShortcutAction {
  searchActions('Search Actions', ShortcutCategory.general, [
    KeyBinding(LogicalKeyboardKey.keyP, primary: true, shift: true),
  ]),
  settings('Open Settings', ShortcutCategory.general, [
    KeyBinding(LogicalKeyboardKey.comma, primary: true),
  ]),
  showShortcuts('Keyboard Shortcuts', ShortcutCategory.general, [
    KeyBinding(LogicalKeyboardKey.slash, primary: true),
  ]),
  quit('Exit / Quit', ShortcutCategory.general, [
    KeyBinding(LogicalKeyboardKey.keyQ, primary: true),
  ]),

  newTab('New Tab', ShortcutCategory.tabs, [
    KeyBinding(LogicalKeyboardKey.keyT, primary: true),
  ]),
  openRepository('Open Repository', ShortcutCategory.tabs, [
    KeyBinding(LogicalKeyboardKey.keyO, primary: true),
  ]),
  clone('Clone Repository', ShortcutCategory.tabs, [
    KeyBinding(LogicalKeyboardKey.keyO, primary: true, shift: true),
  ]),
  logGraph('Log / Graph', ShortcutCategory.tabs, [
    KeyBinding(LogicalKeyboardKey.keyL, primary: true),
  ]),
  closeTab('Close Active Tab', ShortcutCategory.tabs, [
    KeyBinding(LogicalKeyboardKey.keyW, primary: true),
  ]),
  nextTab('Next Tab', ShortcutCategory.tabs, [
    KeyBinding(LogicalKeyboardKey.tab, control: true),
  ]),
  previousTab('Previous Tab', ShortcutCategory.tabs, [
    KeyBinding(LogicalKeyboardKey.tab, control: true, shift: true),
  ]),

  selectAll('Select All Files', ShortcutCategory.edit, [
    KeyBinding(LogicalKeyboardKey.keyA, primary: true),
  ]),
  copySelectedPaths('Copy Selected Path(s)', ShortcutCategory.edit, [
    KeyBinding(LogicalKeyboardKey.keyC, primary: true, shift: true),
  ]),

  refresh('Refresh', ShortcutCategory.view, [
    KeyBinding(LogicalKeyboardKey.f5),
    KeyBinding(LogicalKeyboardKey.keyR, primary: true),
  ]),
  toggleProjectPane('Toggle Project Pane', ShortcutCategory.view, [
    KeyBinding(LogicalKeyboardKey.keyB, primary: true),
  ]),
  toggleInspector('Toggle Inspector', ShortcutCategory.view, [
    KeyBinding(LogicalKeyboardKey.keyB, primary: true, alt: true),
  ]),
  expandDiff('Expand Diff', ShortcutCategory.view, [
    KeyBinding(LogicalKeyboardKey.f11),
    KeyBinding(LogicalKeyboardKey.keyD, primary: true, shift: true),
  ]),
  toggleConsole('Git Command Console', ShortcutCategory.view, [
    KeyBinding(LogicalKeyboardKey.backquote, primary: true),
  ]),

  pull('Pull', ShortcutCategory.git, [
    KeyBinding(LogicalKeyboardKey.keyU, primary: true),
  ]),
  fetch('Fetch', ShortcutCategory.git, [
    KeyBinding(LogicalKeyboardKey.keyF, primary: true, shift: true),
  ]),
  commit('Commit', ShortcutCategory.git, [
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
  stash('Stash', ShortcutCategory.git, [
    KeyBinding(LogicalKeyboardKey.keyS, primary: true, shift: true),
  ]),
  switchBranch('Switch Branch', ShortcutCategory.git, [
    KeyBinding(LogicalKeyboardKey.keyB, primary: true, shift: true),
  ]),
  merge('Merge…', ShortcutCategory.git, [
    KeyBinding(LogicalKeyboardKey.keyM, primary: true, shift: true),
  ]),
  graph('Graph', ShortcutCategory.git, [
    KeyBinding(LogicalKeyboardKey.keyG, primary: true),
  ]),
  exportReview('Export for Review', ShortcutCategory.git, [
    KeyBinding(LogicalKeyboardKey.keyE, primary: true, shift: true),
  ]);

  const AppShortcutAction(this.label, this.category, this.defaults);

  final String label;
  final ShortcutCategory category;
  final List<KeyBinding> defaults;
}
