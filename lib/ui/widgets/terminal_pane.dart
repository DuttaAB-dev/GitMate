import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:smart_vcs_kit/smart_vcs_kit.dart';
import 'package:xterm2/xterm.dart';

import '../../models/shortcut_models.dart';
import '../../services/terminal_session.dart';
import '../../state/git_controller.dart';

/// Restarts [session], asking first when a command is still running in it.
/// Returns false when the user cancelled.
Future<bool> confirmRestartTerminal(
  BuildContext context,
  RepoTerminal session,
) async {
  if (session.isBusy) {
    final ok = await showAppConfirmDialog(
      context,
      title: 'Restart terminal?',
      message: 'A command is still running in this terminal. Restarting '
          'stops it.',
      confirmLabel: 'Restart',
      destructive: true,
    );
    if (!ok || !context.mounted) return false;
  }
  await session.restart();
  return true;
}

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
  final FocusNode _focus = FocusNode(debugLabel: 'terminal');
  late final RepoTerminal _session = widget.controller.terminalFor(widget.tab);

  static final ButtonStyle _compactButton = TextButton.styleFrom(
    minimumSize: Size.zero,
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
  );

  @override
  void initState() {
    super.initState();
    // After the first layout, so the shell starts with the pane's size.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _session.ensureStarted();
      if (widget.controller.takeTerminalFocusRequest()) _focus.requestFocus();
    });
  }

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  /// The focused terminal receives every key, including ones the app uses
  /// elsewhere (Ctrl+W, Ctrl+K…). Only these few still reach the app.
  KeyEventResult _onKeyEvent(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final c = widget.controller;
    final actions = <AppShortcutAction, VoidCallback?>{
      AppShortcutAction.toggleTerminal: c.toggleTerminal,
      AppShortcutAction.toggleConsole: c.toggleConsole,
      AppShortcutAction.nextTab: c.selectNextTab,
      AppShortcutAction.previousTab: c.selectPreviousTab,
      AppShortcutAction.searchActions: widget.onSearchActions,
    };
    for (final MapEntry(key: action, value: run) in actions.entries) {
      if (run == null) continue;
      for (final binding in c.shortcuts.of(action)) {
        final activator = binding.activator(isMacOs: Platform.isMacOS);
        if (activator.accepts(event, HardwareKeyboard.instance)) {
          run();
          return KeyEventResult.handled;
        }
      }
    }
    return KeyEventResult.ignored;
  }

  String? get _selectedText {
    final range = _session.selection.selection;
    if (range == null) return null;
    final text = _session.terminal.buffer.getText(range);
    return text.isEmpty ? null : text;
  }

  Future<void> _paste() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text;
    if (text != null && text.isNotEmpty) _session.terminal.paste(text);
    if (mounted) _focus.requestFocus();
  }

  void _showMenu(Offset position) {
    final text = _selectedText;
    final running = _session.status == TerminalStatus.running;
    ContextMenuHost.maybeOf(context)?.show(position, [
      ContextMenuItem(
        label: 'Copy',
        icon: Icons.copy,
        onPressed: text == null
            ? null
            : () => Clipboard.setData(ClipboardData(text: text)),
      ),
      ContextMenuItem(
        label: 'Paste',
        icon: Icons.paste,
        onPressed: running ? _paste : null,
      ),
      const MenuSeparator(),
      ContextMenuItem(
        label: 'Clear',
        icon: Icons.clear_all,
        onPressed: _session.clear,
      ),
      ContextMenuItem(
        label: 'Restart Terminal',
        icon: Icons.restart_alt,
        onPressed: _restart,
      ),
    ]);
  }

  Future<void> _restart() async {
    final restarted = await confirmRestartTerminal(context, _session);
    if (restarted && mounted) _focus.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final mono = AppTheme.monoStyle(fontSize: 12.5);
    return Column(
      children: [
        ListenableBuilder(
          listenable: _session,
          builder: (context, _) => _header(theme),
        ),
        Expanded(
          child: TerminalView(
            _session.terminal,
            controller: _session.selection,
            focusNode: _focus,
            theme: _terminalTheme(theme),
            textStyle: TerminalStyle(
              fontSize: mono.fontSize!,
              fontFamily: mono.fontFamily!,
            ),
            padding: const EdgeInsets.fromLTRB(8, 4, 4, 4),
            keyboardAppearance: theme.brightness,
            onKeyEvent: _onKeyEvent,
            onSecondaryTapDown: (details, _) =>
                _showMenu(details.globalPosition),
          ),
        ),
      ],
    );
  }

  Widget _header(ThemeData theme) {
    final (message, isError) = switch (_session.status) {
      TerminalStatus.idle || TerminalStatus.starting => ('Starting…', false),
      TerminalStatus.running => (widget.tab.repoRoot, false),
      TerminalStatus.exited => (
        'Shell exited (code ${_session.exitCode})',
        false,
      ),
      TerminalStatus.failed => (
        'Could not start the shell: ${_session.error}',
        true,
      ),
    };
    return Container(
      height: 28,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: theme.dividerColor)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Tooltip(
              message: message,
              child: Text(
                message,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11.5,
                  color: isError ? theme.colorScheme.error : null,
                ),
              ),
            ),
          ),
          TextButton(
            style: _compactButton,
            onPressed: _session.clear,
            child: const Text('Clear', style: TextStyle(fontSize: 11)),
          ),
          IconButton(
            tooltip: 'Restart Terminal',
            icon: const Icon(Icons.restart_alt),
            iconSize: 15,
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints.tightFor(width: 24, height: 24),
            onPressed: _session.status == TerminalStatus.starting
                ? null
                : _restart,
          ),
        ],
      ),
    );
  }
}

/// GitHub's terminal palettes on the workspace tab bar's background.
TerminalTheme _terminalTheme(ThemeData theme) {
  final accent = theme.colorScheme.primary;
  final background = theme.scaffoldBackgroundColor;
  final foreground = theme.colorScheme.onSurface;
  final selection = accent.withValues(alpha: 0.35);
  const hit = Color(0xFFD29922);
  if (theme.brightness == Brightness.dark) {
    return TerminalTheme(
      cursor: accent,
      selection: selection,
      foreground: foreground,
      background: background,
      black: const Color(0xFF484F58),
      red: const Color(0xFFFF7B72),
      green: const Color(0xFF3FB950),
      yellow: const Color(0xFFD29922),
      blue: const Color(0xFF58A6FF),
      magenta: const Color(0xFFBC8CFF),
      cyan: const Color(0xFF39C5CF),
      white: const Color(0xFFB1BAC4),
      brightBlack: const Color(0xFF6E7681),
      brightRed: const Color(0xFFFFA198),
      brightGreen: const Color(0xFF56D364),
      brightYellow: const Color(0xFFE3B341),
      brightBlue: const Color(0xFF79C0FF),
      brightMagenta: const Color(0xFFD2A8FF),
      brightCyan: const Color(0xFF56D4DD),
      brightWhite: const Color(0xFFFFFFFF),
      searchHitBackground: hit.withValues(alpha: 0.4),
      searchHitBackgroundCurrent: hit,
      searchHitForeground: const Color(0xFF000000),
    );
  }
  return TerminalTheme(
    cursor: accent,
    selection: selection,
    foreground: foreground,
    background: background,
    black: const Color(0xFF24292F),
    red: const Color(0xFFCF222E),
    green: const Color(0xFF116329),
    yellow: const Color(0xFF4D2D00),
    blue: const Color(0xFF0969DA),
    magenta: const Color(0xFF8250DF),
    cyan: const Color(0xFF1B7C83),
    white: const Color(0xFF6E7781),
    brightBlack: const Color(0xFF57606A),
    brightRed: const Color(0xFFA40E26),
    brightGreen: const Color(0xFF1A7F37),
    brightYellow: const Color(0xFF633C01),
    brightBlue: const Color(0xFF218BFF),
    brightMagenta: const Color(0xFFA475F9),
    brightCyan: const Color(0xFF3192AA),
    brightWhite: const Color(0xFF8C959F),
    searchHitBackground: hit.withValues(alpha: 0.4),
    searchHitBackgroundCurrent: hit,
    searchHitForeground: const Color(0xFF000000),
  );
}
