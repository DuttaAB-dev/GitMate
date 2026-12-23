import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../widgets/app_menu_bar.dart';

/// Opens the action search palette over [context] listing [items].
/// The chosen command runs after the palette closes.
Future<void> showActionSearch(
  BuildContext context,
  List<AppMenuSearchItem> items,
) async {
  final chosen = await showDialog<AppMenuCommand>(
    context: context,
    barrierColor: Colors.black.withValues(alpha: 0.25),
    builder: (_) => ActionSearchDialog(items: items),
  );
  chosen?.onPressed?.call();
}

/// Command-palette style search over every menu action.
class ActionSearchDialog extends StatefulWidget {
  const ActionSearchDialog({super.key, required this.items});

  final List<AppMenuSearchItem> items;

  @override
  State<ActionSearchDialog> createState() => _ActionSearchDialogState();
}

class _ActionSearchDialogState extends State<ActionSearchDialog> {
  static const double _rowHeight = 34;

  final _queryCtrl = TextEditingController();
  final _scrollCtrl = ScrollController();
  late List<AppMenuSearchItem> _results;
  int _highlighted = 0;

  @override
  void initState() {
    super.initState();
    _results = _filter('');
    FocusManager.instance.addEarlyKeyEventHandler(_onEarlyKey);
  }

  @override
  void dispose() {
    FocusManager.instance.removeEarlyKeyEventHandler(_onEarlyKey);
    _queryCtrl.dispose();
    _scrollCtrl.dispose();
    super.dispose();
  }

  /// Every query word must appear in the label or menu path. Matches on the
  /// label rank above path-only matches, prefix matches rank highest, and
  /// unavailable commands sort last.
  List<AppMenuSearchItem> _filter(String query) {
    final words = query
        .toLowerCase()
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty)
        .toList();

    int score(AppMenuSearchItem item) {
      final label = item.command.label.toLowerCase();
      var s = 0;
      if (words.isNotEmpty) {
        if (label.startsWith(words.first)) {
          s += 4;
        } else if (label.contains(RegExp('\\b${RegExp.escape(words.first)}'))) {
          s += 3;
        }
        s += words.where(label.contains).length;
      }
      if (item.command.onPressed != null) s += 100;
      return s;
    }

    final matches = <(AppMenuSearchItem, int, int)>[];
    for (final (i, item) in widget.items.indexed) {
      // Descriptions are searched too, so "discard" finds Revert and
      // "download" finds Checkout.
      final haystack =
          '${item.command.label} ${item.path.join(' ')} '
                  '${item.command.description ?? ''}'
              .toLowerCase();
      if (words.every(haystack.contains)) {
        matches.add((item, score(item), i));
      }
    }
    matches.sort((a, b) {
      final byScore = b.$2.compareTo(a.$2);
      return byScore != 0 ? byScore : a.$3.compareTo(b.$3);
    });
    return [for (final m in matches) m.$1];
  }

  void _onQueryChanged(String q) {
    setState(() {
      _results = _filter(q);
      _highlighted = _firstEnabledFrom(0, 1) ?? 0;
    });
    if (_scrollCtrl.hasClients) _scrollCtrl.jumpTo(0);
  }

  int? _firstEnabledFrom(int start, int step) {
    for (var i = start; i >= 0 && i < _results.length; i += step) {
      if (_results[i].command.onPressed != null) return i;
    }
    return null;
  }

  void _move(int delta) {
    if (_results.isEmpty) return;
    final next = (_highlighted + delta).clamp(0, _results.length - 1);
    setState(() => _highlighted = next);
    _ensureVisible(next);
  }

  void _ensureVisible(int index) {
    if (!_scrollCtrl.hasClients) return;
    final pos = _scrollCtrl.position;
    final top = index * _rowHeight;
    final bottom = top + _rowHeight;
    if (top < pos.pixels) {
      _scrollCtrl.jumpTo(top);
    } else if (bottom > pos.pixels + pos.viewportDimension) {
      _scrollCtrl.jumpTo(bottom - pos.viewportDimension);
    }
  }

  void _run(int index) {
    if (index < 0 || index >= _results.length) return;
    final cmd = _results[index].command;
    if (cmd.onPressed == null) return;
    Navigator.of(context).pop(cmd);
  }

  /// Closes the search on Escape. An open tooltip, such as a row's
  /// description, would otherwise use up the key press before it gets here.
  KeyEventResult _onEarlyKey(KeyEvent event) {
    if (event is! KeyDownEvent ||
        event.logicalKey != LogicalKeyboardKey.escape ||
        !(ModalRoute.of(context)?.isCurrent ?? false)) {
      return KeyEventResult.ignored;
    }
    Navigator.of(context).pop();
    return KeyEventResult.handled;
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.arrowDown) {
      _move(1);
    } else if (key == LogicalKeyboardKey.arrowUp) {
      _move(-1);
    } else if (key == LogicalKeyboardKey.pageDown) {
      _move(8);
    } else if (key == LogicalKeyboardKey.pageUp) {
      _move(-8);
    } else if (key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter) {
      _run(_highlighted);
    } else {
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurface.withValues(alpha: 0.5);

    return Align(
      alignment: Alignment.topCenter,
      child: Padding(
        padding: const EdgeInsets.only(top: 72, left: 24, right: 24),
        child: Material(
          color: theme.colorScheme.surface,
          elevation: 12,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(15),
            side: BorderSide(color: theme.dividerColor),
          ),
          clipBehavior: Clip.antiAlias,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720, maxHeight: 440),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Focus(
                  onKeyEvent: _onKey,
                  skipTraversal: true,
                  child: TextField(
                    key: const Key('action_search_field'),
                    controller: _queryCtrl,
                    autofocus: true,
                    onChanged: _onQueryChanged,
                    onSubmitted: (_) => _run(_highlighted),
                    style: const TextStyle(fontSize: 13.5),
                    decoration: const InputDecoration(
                      hintText: 'Search actions…',
                      prefixIcon: Icon(Icons.search, size: 18),
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                      filled: false,
                      contentPadding: EdgeInsets.symmetric(vertical: 14),
                    ),
                  ),
                ),
                const Divider(height: 1),
                Flexible(
                  child: _results.isEmpty
                      ? Padding(
                          padding: const EdgeInsets.all(18),
                          child: Text(
                            'No matching actions',
                            style: TextStyle(fontSize: 12.5, color: muted),
                          ),
                        )
                      : ListView.builder(
                          controller: _scrollCtrl,
                          shrinkWrap: true,
                          padding: const EdgeInsets.symmetric(vertical: 4),
                          itemExtent: _rowHeight,
                          itemCount: _results.length,
                          itemBuilder: (context, i) => _ResultRow(
                            item: _results[i],
                            highlighted: i == _highlighted,
                            onTap: () => _run(i),
                            onHover: () {
                              if (_highlighted != i) {
                                setState(() => _highlighted = i);
                              }
                            },
                          ),
                        ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// One result in three columns: label, menu path, shortcut.
class _ResultRow extends StatelessWidget {
  const _ResultRow({
    required this.item,
    required this.highlighted,
    required this.onTap,
    required this.onHover,
  });

  static const double _shortcutWidth = 130;

  final AppMenuSearchItem item;
  final bool highlighted;
  final VoidCallback onTap;
  final VoidCallback onHover;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cmd = item.command;
    final enabled = cmd.onPressed != null;
    final onSurface = theme.colorScheme.onSurface;
    final fg = enabled ? onSurface : onSurface.withValues(alpha: 0.38);
    final muted = onSurface.withValues(alpha: enabled ? 0.5 : 0.3);

    final IconData? icon = cmd.checked != null
        ? (cmd.checked! ? Icons.check : null)
        : cmd.icon;

    final row = MouseRegion(
      onHover: (_) => onHover(),
      cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          margin: const EdgeInsets.symmetric(horizontal: 4),
          padding: const EdgeInsets.symmetric(horizontal: 10),
          decoration: BoxDecoration(
            color: highlighted
                ? theme.colorScheme.primary.withValues(
                    alpha: enabled ? 0.18 : 0.07,
                  )
                : null,
            borderRadius: BorderRadius.circular(9),
          ),
          child: Row(
            children: [
              SizedBox(
                width: 24,
                child: icon == null ? null : Icon(icon, size: 15, color: fg),
              ),
              Expanded(
                child: Text(
                  cmd.label,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12.5, color: fg),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  item.path.join(' › '),
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11.5, color: muted),
                ),
              ),
              const SizedBox(width: 10),
              // Kept when empty, so the paths line up in every row.
              SizedBox(
                width: _shortcutWidth,
                child: Text(
                  cmd.shortcut ?? '',
                  textAlign: TextAlign.end,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11.5, color: muted),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    final description = cmd.description;
    if (description == null) return row;
    return Tooltip(
      message: description,
      waitDuration: const Duration(milliseconds: 600),
      constraints: const BoxConstraints(maxWidth: 360),
      child: row,
    );
  }
}
