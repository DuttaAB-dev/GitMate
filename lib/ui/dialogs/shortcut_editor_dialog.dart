import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:smart_vcs_kit/smart_vcs_kit.dart';

import '../../models/shortcut_models.dart';
import '../../state/git_controller.dart';

/// Lets the user record, remove or reset the shortcuts of [action].
/// Resolves to true when the change was saved.
Future<bool> showShortcutEditor(
  BuildContext context, {
  required GitController controller,
  required AppShortcutAction action,
  required bool isMacOs,
}) async {
  final saved = await showDialog<bool>(
    context: context,
    builder: (_) => ShortcutEditorDialog(
      controller: controller,
      action: action,
      isMacOs: isMacOs,
    ),
  );
  return saved ?? false;
}

class ShortcutEditorDialog extends StatefulWidget {
  const ShortcutEditorDialog({
    super.key,
    required this.controller,
    required this.action,
    required this.isMacOs,
  });

  final GitController controller;
  final AppShortcutAction action;
  final bool isMacOs;

  @override
  State<ShortcutEditorDialog> createState() => _ShortcutEditorDialogState();
}

class _ShortcutEditorDialogState extends State<ShortcutEditorDialog> {
  final _recorderFocus = FocusNode(debugLabel: 'shortcut recorder');
  late List<KeyBinding> _bindings = [
    ...widget.controller.shortcuts.of(widget.action),
  ];
  String? _hint;

  @override
  void dispose() {
    _recorderFocus.dispose();
    super.dispose();
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event.logicalKey == LogicalKeyboardKey.escape) {
      return KeyEventResult.ignored;
    }
    if (event is! KeyDownEvent) return KeyEventResult.handled;
    final binding = KeyBinding.fromKeyEvent(event, isMacOs: widget.isMacOs);
    if (binding == null) {
      if (!_isModifierOnly(event.logicalKey)) {
        setState(
          () => _hint = widget.isMacOs
              ? 'Combine the key with ⌘, ⌃ or ⌥, or use a function key.'
              : 'Combine the key with Ctrl or Alt, or use a function key.',
        );
      }
      return KeyEventResult.handled;
    }
    setState(() {
      _hint = null;
      if (!_bindings.any(
        (b) => b.sameKeysAs(binding, isMacOs: widget.isMacOs),
      )) {
        _bindings = [..._bindings, binding];
      }
    });
    return KeyEventResult.handled;
  }

  static bool _isModifierOnly(LogicalKeyboardKey key) => {
    LogicalKeyboardKey.controlLeft,
    LogicalKeyboardKey.controlRight,
    LogicalKeyboardKey.shiftLeft,
    LogicalKeyboardKey.shiftRight,
    LogicalKeyboardKey.altLeft,
    LogicalKeyboardKey.altRight,
    LogicalKeyboardKey.metaLeft,
    LogicalKeyboardKey.metaRight,
  }.contains(key);

  Future<void> _save() async {
    await widget.controller.setShortcutBindings(
      widget.action,
      _bindings,
      isMacOs: widget.isMacOs,
    );
    if (mounted) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final shortcuts = widget.controller.shortcuts;
    final isDefault = listEquals(_bindings, widget.action.defaults);
    final conflicts = [
      for (final b in _bindings)
        if (shortcuts.conflictFor(
              b,
              isMacOs: widget.isMacOs,
              except: widget.action,
            )
            case final other?)
          (b, other),
    ];

    return AppDialog(
      title: 'Edit Shortcut',
      subtitle: widget.action.label,
      icon: Icons.keyboard_outlined,
      width: 480,
      footerLeading: TextButton.icon(
        icon: const Icon(Icons.restore, size: 16),
        label: const Text('Default'),
        onPressed: isDefault
            ? null
            : () => setState(() {
                _bindings = [...widget.action.defaults];
                _hint = null;
              }),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('Cancel'),
        ),
        FilledButton(onPressed: _save, child: const Text('Save')),
      ],
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Current shortcuts',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: theme.colorScheme.onSurface.withValues(alpha: 0.75),
            ),
          ),
          const SizedBox(height: 8),
          if (_bindings.isEmpty)
            Text(
              'No shortcut. The command stays available in the menus and '
              'in Search Actions.',
              style: TextStyle(fontSize: 12.5, color: theme.hintColor),
            )
          else
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final b in _bindings)
                  _RemovableKeyCap(
                    label: b.label(isMacOs: widget.isMacOs),
                    onRemove: () => setState(() => _bindings.remove(b)),
                  ),
              ],
            ),
          const SizedBox(height: 16),
          _Recorder(
            focusNode: _recorderFocus,
            onKeyEvent: _onKey,
            isMacOs: widget.isMacOs,
          ),
          if (_hint != null) ...[
            const SizedBox(height: 10),
            AppInlineMessage(_hint!, kind: AppMessageKind.info),
          ],
          for (final (b, other) in conflicts) ...[
            const SizedBox(height: 10),
            AppInlineMessage(
              '${b.label(isMacOs: widget.isMacOs)} is used by '
              '"${other.label}". Saving moves it to this command.',
              kind: AppMessageKind.warning,
            ),
          ],
        ],
      ),
    );
  }
}

class _Recorder extends StatelessWidget {
  const _Recorder({
    required this.focusNode,
    required this.onKeyEvent,
    required this.isMacOs,
  });

  final FocusNode focusNode;
  final FocusOnKeyEventCallback onKeyEvent;
  final bool isMacOs;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Focus(
      focusNode: focusNode,
      autofocus: true,
      onKeyEvent: onKeyEvent,
      child: ListenableBuilder(
        listenable: focusNode,
        builder: (context, _) {
          final focused = focusNode.hasFocus;
          final primary = theme.colorScheme.primary;
          return MouseRegion(
            cursor: SystemMouseCursors.click,
            child: GestureDetector(
              onTap: focusNode.requestFocus,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 120),
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 14,
                ),
                decoration: BoxDecoration(
                  color: focused
                      ? primary.withValues(alpha: 0.08)
                      : theme.scaffoldBackgroundColor,
                  borderRadius: BorderRadius.circular(AppRadii.control),
                  border: Border.all(
                    color: focused ? primary : theme.dividerColor,
                    width: focused ? 1.5 : 1,
                  ),
                ),
                child: Row(
                  children: [
                    Icon(
                      focused
                          ? Icons.radio_button_checked
                          : Icons.keyboard_outlined,
                      size: 16,
                      color: focused ? primary : theme.hintColor,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        focused
                            ? 'Press a key combination to add it…'
                            : 'Click here, then press a key combination',
                        style: TextStyle(
                          fontSize: 12.5,
                          color: focused ? primary : theme.hintColor,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _RemovableKeyCap extends StatelessWidget {
  const _RemovableKeyCap({required this.label, required this.onRemove});

  final String label;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        AppKeyCap(label),
        const SizedBox(width: 2),
        IconButton(
          tooltip: 'Remove $label',
          icon: const Icon(Icons.close, size: 14),
          padding: EdgeInsets.zero,
          constraints: const BoxConstraints.tightFor(width: 22, height: 22),
          onPressed: onRemove,
        ),
      ],
    );
  }
}
