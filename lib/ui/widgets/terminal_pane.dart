import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:smart_vcs_kit/smart_vcs_kit.dart';

import '../../models/shortcut_models.dart';
import '../../state/git_controller.dart';

/// Dock pane with an interactive shell in [tab]'s repository root.
class TerminalPane extends StatefulWidget {
  const TerminalPane({
    super.key,
    required this.controller,
    required this.tab,
    this.onSearchActions,
  });

  final GitController controller;
  final RepoTabState tab;
  final VoidCallback? onSearchActions;

  @override
  State<TerminalPane> createState() => _TerminalPaneState();
}

class _TerminalPaneState extends State<TerminalPane> {
  late final TerminalSession _session = widget.controller.terminalFor(
    widget.tab,
  );

  Map<ShortcutActivator, VoidCallback> _appShortcuts() {
    final c = widget.controller;
    final actions = <AppShortcutAction, VoidCallback?>{
      AppShortcutAction.toggleTerminal: c.toggleTerminal,
      AppShortcutAction.toggleConsole: c.toggleConsole,
      AppShortcutAction.nextTab: c.selectNextTab,
      AppShortcutAction.previousTab: c.selectPreviousTab,
      AppShortcutAction.searchActions: widget.onSearchActions,
    };
    return {
      for (final MapEntry(key: action, value: run) in actions.entries)
        if (run != null)
          for (final binding in c.shortcuts.of(action))
            binding.activator(isMacOs: Platform.isMacOS): run,
    };
  }

  @override
  Widget build(BuildContext context) => TerminalPanel(
    session: _session,
    appShortcuts: _appShortcuts,
    takeFocusRequest: widget.controller.takeTerminalFocusRequest,
  );
}
