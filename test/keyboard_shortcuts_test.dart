import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_git_client/models/shortcut_models.dart';

void main() {
  test('default shortcuts include D6 Git bindings', () {
    const map = ShortcutMap();
    expect(
      map.labelOf(AppShortcutAction.commit, isMacOs: false),
      'Ctrl+K',
    );
    expect(
      map.labelOf(AppShortcutAction.push, isMacOs: false),
      'Ctrl+Shift+K',
    );
    expect(
      map.labelOf(AppShortcutAction.graph, isMacOs: false),
      'Ctrl+G',
    );
    expect(
      map.labelOf(AppShortcutAction.pull, isMacOs: false),
      'Ctrl+U',
    );
  });

  test('withBindings removes conflicting keys from other actions', () {
    const map = ShortcutMap();
    const conflict = KeyBinding(LogicalKeyboardKey.keyK, primary: true);
    final updated = map.withBindings(
      AppShortcutAction.graph,
      const [conflict],
      isMacOs: false,
    );
    expect(updated.of(AppShortcutAction.graph), [conflict]);
    expect(updated.of(AppShortcutAction.commit), isEmpty);
    expect(updated.isCustomized(AppShortcutAction.graph), isTrue);
    expect(updated.isCustomized(AppShortcutAction.commit), isTrue);
  });

  test('ShortcutMap round-trips JSON and resets cleanly', () {
    const map = ShortcutMap();
    final updated = map.withBindings(
      AppShortcutAction.graph,
      const [KeyBinding(LogicalKeyboardKey.keyH, primary: true, shift: true)],
      isMacOs: false,
    );
    final decoded = ShortcutMap.fromJson(updated.toJson());
    expect(
      decoded.labelOf(AppShortcutAction.graph, isMacOs: false),
      'Ctrl+Shift+H',
    );
    final reset = decoded.reset(AppShortcutAction.graph);
    expect(reset.isCustomized(AppShortcutAction.graph), isFalse);
    expect(reset.overrides, isEmpty);
  });
}
