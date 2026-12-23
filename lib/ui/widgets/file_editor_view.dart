import 'dart:async';

import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/gestures.dart' show GestureBinding, PointerScrollEvent;
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:smart_vcs_kit/smart_vcs_kit.dart';

import '../../state/git_controller.dart';
import '../dialogs/conflict_resolver_dialog.dart';

/// Quick-edit text editor for one repository file, shown in its own
/// workspace tab (see [GitController.openFileEditor]).
///
/// Plain text with line numbers and optional soft wrap, a find/replace
/// panel and line-editing commands ([EditorCommand], also offered by the
/// Editor menu). Tab inserts the file's indentation, or indents the
/// selected lines.
class FileEditorView extends StatefulWidget {
  const FileEditorView({
    super.key,
    required this.controller,
    required this.editor,
  });

  final GitController controller;
  final FileEditorState editor;

  @override
  State<FileEditorView> createState() => _FileEditorViewState();
}

class _FileEditorViewState extends State<FileEditorView> {
  final FocusNode _focus = FocusNode(debugLabel: 'file_editor');
  final ScrollController _vScroll = ScrollController();
  final ScrollController _hScroll = ScrollController();

  final FocusNode _findFocus = FocusNode(debugLabel: 'editor_find');
  final FocusNode _replaceFocus = FocusNode(debugLabel: 'editor_replace');

  /// Re-searches shortly after typing in the editor while the find panel
  /// is open.
  Timer? _researchTimer;
  String? _searchedText;

  FileEditorState get _editor => widget.editor;
  EditorFindState get _find => _editor.find;

  static bool get _isMacOs => defaultTargetPlatform == TargetPlatform.macOS;

  @override
  void initState() {
    super.initState();
    _attach(widget.editor);
  }

  @override
  void didUpdateWidget(FileEditorView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.editor != widget.editor) {
      _detach(oldWidget.editor);
      _attach(widget.editor);
    }
  }

  @override
  void dispose() {
    _detach(widget.editor);
    _researchTimer?.cancel();
    _focus.dispose();
    _findFocus.dispose();
    _replaceFocus.dispose();
    _vScroll.dispose();
    _hScroll.dispose();
    super.dispose();
  }

  void _attach(FileEditorState editor) {
    editor.commandHandler = _run;
    editor.text.addListener(_onTextChanged);
    _searchedText = null;
    if (editor.find.visible) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && identical(_editor, editor)) _research();
      });
    }
  }

  void _detach(FileEditorState editor) {
    if (editor.commandHandler == _run) editor.commandHandler = null;
    editor.text.removeListener(_onTextChanged);
  }

  // ---------------------------------------------------------------------
  // Commands

  /// Runs [command] (from a shortcut or the Editor menu).
  void _run(EditorCommand command) {
    if (!mounted || _editor.loading || _editor.loadError != null) return;
    final v = _editor.text.value;
    final settings = widget.controller.editorSettings;
    final unit = _editor.indentUnitFor(settings);
    switch (command) {
      case EditorCommand.undo:
        _focus.requestFocus();
        _editor.undo.undo();
      case EditorCommand.redo:
        _focus.requestFocus();
        _editor.undo.redo();
      case EditorCommand.cut:
        _invoke(CopySelectionTextIntent.cut(SelectionChangedCause.keyboard));
      case EditorCommand.copy:
        _invoke(CopySelectionTextIntent.copy);
      case EditorCommand.paste:
        _invoke(const PasteTextIntent(SelectionChangedCause.keyboard));
      case EditorCommand.selectAll:
        _invoke(const SelectAllTextIntent(SelectionChangedCause.keyboard));
      case EditorCommand.find:
        _openFind(replace: false);
      case EditorCommand.replace:
        _openFind(replace: true);
      case EditorCommand.findNext:
        _findStep(1);
      case EditorCommand.findPrevious:
        _findStep(-1);
      case EditorCommand.goToLine:
        _goToLine();
      case EditorCommand.nextChange:
        _goToChange(1);
      case EditorCommand.previousChange:
        _goToChange(-1);
      case EditorCommand.duplicateLines:
        _apply(TextOperations.duplicateLines(v));
      case EditorCommand.deleteLines:
        _apply(TextOperations.deleteLines(v));
      case EditorCommand.moveLinesUp:
        _apply(TextOperations.moveLines(v, up: true));
      case EditorCommand.moveLinesDown:
        _apply(TextOperations.moveLines(v, up: false));
      case EditorCommand.joinLines:
        _apply(TextOperations.joinLines(v));
      case EditorCommand.indent:
        _apply(TextOperations.indentLines(v, unit));
      case EditorCommand.outdent:
        _apply(TextOperations.outdentLines(v, unit));
      case EditorCommand.toggleComment:
        final prefix = TextOperations.commentPrefixFor(_editor.fullPath);
        if (prefix == null) {
          DesktopUtils.showToast(
            context,
            'No line comment is known for ${_editor.displayName}.',
          );
          return;
        }
        _apply(TextOperations.toggleLineComment(v, prefix));
      case EditorCommand.upperCase:
        _apply(TextOperations.transformSelection(v, (s) => s.toUpperCase()));
      case EditorCommand.lowerCase:
        _apply(TextOperations.transformSelection(v, (s) => s.toLowerCase()));
      case EditorCommand.titleCase:
        _apply(TextOperations.transformSelection(v, TextOperations.titleCase));
      case EditorCommand.trimTrailingWhitespace:
        _apply(TextOperations.trimTrailingWhitespace(v));
      case EditorCommand.indentToSpaces:
        _apply(
          TextOperations.convertIndentation(
            v,
            toTabs: false,
            tabSize: settings.indentSize,
          ),
        );
      case EditorCommand.indentToTabs:
        _apply(
          TextOperations.convertIndentation(
            v,
            toTabs: true,
            tabSize: settings.indentSize,
          ),
        );
      case EditorCommand.sortAscending:
        _apply(TextOperations.sortLines(v));
      case EditorCommand.sortDescending:
        _apply(TextOperations.sortLines(v, descending: true));
      case EditorCommand.reverseLines:
        _apply(TextOperations.reverseLines(v));
      case EditorCommand.removeDuplicateLines:
        _apply(TextOperations.removeDuplicateLines(v));
      case EditorCommand.removeBlankLines:
        _apply(TextOperations.removeBlankLines(v));
      case EditorCommand.save:
        if (_editor.isDirty && !_editor.saving) _save();
      case EditorCommand.reload:
        if (!_editor.saving) _reload();
    }
  }

  /// Runs one of the text field's own actions (clipboard, select all).
  void _invoke(Intent intent) {
    _focus.requestFocus();
    final ctx = _focus.context;
    if (ctx != null) Actions.maybeInvoke(ctx, intent);
  }

  /// Replaces the editor value with [next] (one undo step) and keeps the
  /// caret in view; null means the command had nothing to change.
  void _apply(TextEditingValue? next) {
    _focus.requestFocus();
    if (next == null) return;
    _editor.text.value = next;
    _reveal(next.selection.extentOffset);
  }

  /// Scrolls so [offset] is visible, centring it when it is off-screen.
  void _reveal(int offset) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final settings = widget.controller.editorSettings;
      if (!settings.wordWrap && _vScroll.hasClients) {
        final text = _editor.text.text;
        var line = 0;
        for (var i = 0; i < offset && i < text.length; i++) {
          if (text.codeUnitAt(i) == 0x0A) line++;
        }
        final lineHeight = _lineHeight;
        final top = line * lineHeight;
        final pos = _vScroll.position;
        if (top < pos.pixels ||
            top + lineHeight > pos.pixels + pos.viewportDimension) {
          _vScroll.jumpTo(
            (top - pos.viewportDimension / 2 + lineHeight / 2).clamp(
              0.0,
              pos.maxScrollExtent,
            ),
          );
        }
      }
      // Horizontal (and wrapped vertical) reveal by the text field itself.
      _focus.context
          ?.findAncestorStateOfType<EditableTextState>()
          ?.bringIntoView(TextPosition(offset: offset));
    });
  }

  // ---------------------------------------------------------------------
  // Find / replace

  void _openFind({required bool replace}) {
    final sel = _editor.text.selection;
    final text = _editor.text.text;
    if (sel.isValid && !sel.isCollapsed) {
      final selected = sel.textInside(text);
      if (!selected.contains('\n') && selected.length <= 200) {
        _find.query.text = _find.regex ? RegExp.escape(selected) : selected;
      }
    }
    _find.update(() {
      _find.visible = true;
      _find.showReplace = replace;
    });
    _searchedText = null;
    _research();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final toReplace = replace && _find.query.text.isNotEmpty;
      final field = toReplace ? _find.replacement : _find.query;
      (toReplace ? _replaceFocus : _findFocus).requestFocus();
      field.selection = TextSelection(
        baseOffset: 0,
        extentOffset: field.text.length,
      );
    });
  }

  void _closeFind() {
    _researchTimer?.cancel();
    _find.update(() => _find.visible = false);
    _editor.text.setHighlights(const []);
    _focus.requestFocus();
  }

  /// Searches the editor text again and refreshes the highlights.
  void _research() {
    _researchTimer?.cancel();
    if (!_find.visible) return;
    _searchedText = _editor.text.text;
    _find.search(_searchedText!, _editor.text.selection);
    _highlight();
  }

  void _highlight() {
    if (!mounted) return;
    final dark = Theme.of(context).brightness == Brightness.dark;
    _editor.text.setHighlights(
      _find.visible ? _find.matches : const [],
      current: _find.current,
      matchColor: Colors.amber.withValues(alpha: dark ? 0.28 : 0.38),
      currentColor: Colors.orange.withValues(alpha: dark ? 0.6 : 0.55),
    );
  }

  void _onTextChanged() {
    if (!_find.visible) return;
    final text = _editor.text.text;
    if (!identical(text, _searchedText) && text != _searchedText) {
      // Typing: search again once it pauses (files can be large).
      _researchTimer?.cancel();
      _researchTimer = Timer(const Duration(milliseconds: 120), () {
        if (mounted) _research();
      });
      return;
    }
    // Selection only: update which match is current.
    final sel = _editor.text.selection;
    final current = _find.matches.indexWhere(
      (m) => m.start == sel.start && m.end == sel.end,
    );
    if (current != _find.current) {
      _find.update(() => _find.current = current);
      _highlight();
    }
  }

  /// Selects the next ([direction] 1) or previous (-1) match, wrapping.
  void _findStep(int direction) {
    if (!_find.visible || _find.query.text.isEmpty) {
      _openFind(replace: false);
      return;
    }
    if (_searchedText != _editor.text.text) _research();
    final matches = _find.matches;
    if (matches.isEmpty) return;
    final sel = _editor.text.selection;
    final from = sel.isValid ? sel : const TextSelection.collapsed(offset: 0);
    int index;
    if (direction > 0) {
      index = matches.indexWhere((m) => m.start >= from.end);
      if (index < 0) index = 0;
    } else {
      index = matches.lastIndexWhere((m) => m.end <= from.start);
      if (index < 0) index = matches.length - 1;
    }
    _select(index);
  }

  void _select(int index) {
    final m = _find.matches[index];
    _editor.text.selection = TextSelection(
      baseOffset: m.start,
      extentOffset: m.end,
    );
    _find.update(() => _find.current = index);
    _highlight();
    _reveal(m.start);
  }

  RegExp? _pattern() {
    try {
      return TextSearch.pattern(_find.query.text, _find.options);
    } on FormatException {
      return null;
    }
  }

  /// Replaces the selected match and moves to the next one.
  void _replaceOne() {
    final pattern = _pattern();
    if (pattern == null) return;
    if (_searchedText != _editor.text.text) _research();
    final v = _editor.text.value;
    final sel = v.selection;
    final m = sel.isValid && !sel.isCollapsed
        ? pattern.matchAsPrefix(v.text, sel.start)
        : null;
    if (m == null || m.end != sel.end) {
      _findStep(1);
      return;
    }
    final replacement = TextSearch.expand(
      m,
      _find.replacement.text,
      regex: _find.regex,
    );
    final text = v.text.replaceRange(m.start, m.end, replacement);
    _editor.text.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: m.start + replacement.length),
    );
    _research();
    _findStep(1);
  }

  void _replaceAll() {
    final pattern = _pattern();
    if (pattern == null) return;
    final v = _editor.text.value;
    final (text, count) = TextSearch.replaceAll(
      v.text,
      pattern,
      _find.replacement.text,
      regex: _find.regex,
    );
    if (count == 0) return;
    final caret = v.selection.isValid ? v.selection.start : 0;
    _editor.text.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: caret.clamp(0, text.length)),
    );
    _research();
    DesktopUtils.showToast(
      context,
      'Replaced $count occurrence${count == 1 ? '' : 's'}.',
    );
  }

  Future<void> _goToLine() async {
    final offset = await showGoToLineDialog(context, _editor.text.text);
    if (offset == null || !mounted) return;
    _focus.requestFocus();
    _editor.text.selection = TextSelection.collapsed(offset: offset);
    _reveal(offset);
  }

  /// Line index of the current text (rebuilt when the text changes).
  EditorLineIndex? _lineIndex;
  EditorLineIndex get _lines {
    final text = _editor.text.text;
    final cached = _lineIndex;
    if (cached != null && identical(cached.text, text)) return cached;
    return _lineIndex = EditorLineIndex.of(text);
  }

  int _caretLine() {
    final sel = _editor.text.selection;
    final offset = sel.isValid ? sel.extentOffset : 0;
    return _lines.lineOf(offset.clamp(0, _editor.text.text.length));
  }

  /// Moves the caret to the next ([direction] 1) or previous (-1) change
  /// against BASE, wrapping around.
  void _goToChange(int direction) {
    _editor.recomputeChanges();
    final changes = _editor.changes.value;
    if (changes.isEmpty) {
      DesktopUtils.showToast(
        context,
        'No changes compared with ${_editor.baselineLabel}.',
      );
      return;
    }
    final line = _caretLine();
    final i = direction > 0
        ? changes.nextHunk(line)
        : changes.previousHunk(line);
    _goToLineIndex(changes.hunks[i].start);
  }

  void _goToLineIndex(int line) {
    final lines = _lines;
    final offset = lines.starts[line.clamp(0, lines.lineCount - 1)];
    _focus.requestFocus();
    _editor.text.selection = TextSelection.collapsed(offset: offset);
    _reveal(offset);
  }

  /// A click in the gutter's change column: shows the change under it.
  void _onGutterTap(int line, Offset globalPosition) {
    if (!widget.controller.editorSettings.showChangeMarkers) return;
    _editor.recomputeChanges();
    final hunk = _editor.changes.value.hunkAt(line);
    if (hunk != null) _showChangeMenu(hunk, globalPosition);
  }

  /// Popup for one change: what it replaced, and revert / copy / step.
  Future<void> _showChangeMenu(LineDiffHunk hunk, Offset globalPosition) async {
    final theme = Theme.of(context);
    final colors = EditorChangeColors.of(theme);
    final base = _editor.baseLinesOf(hunk);
    String lines(int n) => '$n line${n == 1 ? '' : 's'}';
    final title = switch (hunk.kind) {
      LineChangeKind.added => 'Added ${lines(hunk.count)}',
      LineChangeKind.deleted => 'Deleted ${lines(hunk.baseCount)}',
      LineChangeKind.modified =>
        'Modified: ${lines(hunk.baseCount)} \u2192 ${lines(hunk.count)}',
    };
    const maxPreview = 12;
    final mono = AppTheme.monoStyle().copyWith(fontSize: 11.5, height: 1.35);
    final overlay = Overlay.of(context).context.findRenderObject() as RenderBox;
    final choice = await showMenu<String>(
      context: context,
      constraints: const BoxConstraints(minWidth: 240, maxWidth: 520),
      position: RelativeRect.fromRect(
        globalPosition & const Size(1, 1),
        Offset.zero & overlay.size,
      ),
      items: [
        PopupMenuItem<String>(
          enabled: false,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460),
            child: Column(
              key: const Key('editor_change_popup'),
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Container(
                      width: 4,
                      height: 14,
                      color: colors.of(hunk.kind),
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        title,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: theme.textTheme.bodyMedium?.color,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        'vs ${_editor.baselineLabel}',
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11,
                          color: theme.textTheme.bodySmall?.color,
                        ),
                      ),
                    ),
                  ],
                ),
                if (base.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(6),
                    decoration: BoxDecoration(
                      color: colors.deleted.withValues(alpha: 0.08),
                      border: Border(
                        left: BorderSide(color: colors.deleted, width: 2),
                      ),
                    ),
                    child: Text(
                      [
                        for (final l in base.take(maxPreview)) '\u2212 $l',
                        if (base.length > maxPreview)
                          '\u2026 ${base.length - maxPreview} more',
                      ].join('\n'),
                      maxLines: maxPreview + 1,
                      overflow: TextOverflow.ellipsis,
                      softWrap: false,
                      style: mono.copyWith(
                        color: theme.textTheme.bodyMedium?.color,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
        const PopupMenuDivider(),
        const PopupMenuItem(
          value: 'revert',
          key: Key('editor_revert_change'),
          child: _MenuRow(Icons.undo, 'Revert This Change'),
        ),
        if (base.isNotEmpty)
          const PopupMenuItem(
            value: 'copy',
            child: _MenuRow(Icons.content_copy, 'Copy Original Lines'),
          ),
        const PopupMenuItem(
          value: 'previous',
          child: _MenuRow(Icons.keyboard_arrow_up, 'Previous Change'),
        ),
        const PopupMenuItem(
          value: 'next',
          child: _MenuRow(Icons.keyboard_arrow_down, 'Next Change'),
        ),
      ],
    );
    if (!mounted) return;
    switch (choice) {
      case 'revert':
        _focus.requestFocus();
        final offset = _editor.revertHunk(hunk);
        if (offset != null) _reveal(offset);
      case 'copy':
        await Clipboard.setData(ClipboardData(text: base.join('\n')));
        if (mounted) {
          DesktopUtils.showToast(context, 'Copied ${lines(base.length)}.');
        }
      case 'previous':
        _goToLineIndex(hunk.start);
        _goToChange(-1);
      case 'next':
        _goToLineIndex(hunk.start);
        _goToChange(1);
    }
  }

  /// Mouse-wheel over the gutter scrolls the text (which the gutter
  /// follows).
  void _scrollFromGutter(PointerScrollEvent event) {
    if (!_vScroll.hasClients) return;
    GestureBinding.instance.pointerSignalResolver.register(
      event,
      (e) => _vScroll.position.pointerScroll(
        (e as PointerScrollEvent).scrollDelta.dy,
      ),
    );
  }

  Future<void> _save() async {
    final ok = await widget.controller.saveEditor(_editor);
    if (!mounted) return;
    DesktopUtils.showToast(
      context,
      ok
          ? 'Saved ${_editor.displayName}.'
          : (_editor.saveError ?? 'Could not save ${_editor.displayName}.'),
    );
  }

  Future<void> _reload() async {
    if (_editor.isDirty) {
      final confirmed = await showAppConfirmDialog(
        context,
        title: 'Reload File',
        message:
            'Discard your unsaved changes to ${_editor.displayName} and '
            'reload it from disk?',
        confirmLabel: 'Reload',
        icon: Icons.refresh,
        destructive: true,
      );
      if (!confirmed || !mounted) return;
    }
    await widget.controller.reloadEditor(_editor);
  }

  /// Tab: indents the selected lines when the selection spans several,
  /// otherwise replaces the selection with one indent.
  void _insertIndent() {
    final value = _editor.text.value;
    final sel = value.selection;
    if (!sel.isValid) return;
    final unit = _editor.indentUnitFor(widget.controller.editorSettings);
    if (sel.textInside(value.text).contains('\n')) {
      _apply(TextOperations.indentLines(value, unit));
      return;
    }
    _editor.text.value = TextEditingValue(
      text: value.text.replaceRange(sel.start, sel.end, unit),
      selection: TextSelection.collapsed(offset: sel.start + unit.length),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return CallbackShortcuts(
      // While focus is anywhere in the editor (text or find panel); these
      // take precedence over the window's shortcuts.
      bindings: _bindingsFor(const {
        EditorCommand.find,
        EditorCommand.replace,
        EditorCommand.findNext,
        EditorCommand.findPrevious,
        EditorCommand.goToLine,
        EditorCommand.nextChange,
        EditorCommand.previousChange,
        EditorCommand.save,
      }),
      child: _buildBody(theme),
    );
  }

  /// Keyboard bindings that run [commands].
  Map<ShortcutActivator, VoidCallback> _bindingsFor(
    Set<EditorCommand> commands,
  ) => {
    for (final c in commands)
      for (final b in c.bindingsFor(isMacOs: _isMacOs))
        b.activator(isMacOs: _isMacOs): () => _run(c),
  };

  Widget _buildBody(ThemeData theme) {
    return Container(
      key: const Key('file_editor_view'),
      color: theme.cardColor,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _buildHeader(theme),
          if (_conflictTab() case final wc?) _buildConflictNotice(theme, wc),
          if (!_editor.loading && _editor.loadError == null)
            ListenableBuilder(
              listenable: _find,
              builder: (context, _) => _find.visible
                  ? EditorFindBar(
                      find: _find,
                      queryFocus: _findFocus,
                      replaceFocus: _replaceFocus,
                      onQueryChanged: _research,
                      onNext: () => _findStep(1),
                      onPrevious: () => _findStep(-1),
                      onReplace: _replaceOne,
                      onReplaceAll: _replaceAll,
                      onClose: _closeFind,
                    )
                  : const SizedBox.shrink(),
            ),
          Expanded(
            child: _editor.loading
                ? const DelayedSpinner()
                : _editor.loadError != null
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: SelectableText(
                        _editor.loadError!,
                        textAlign: TextAlign.center,
                      ),
                    ),
                  )
                : _buildEditor(theme),
          ),
        ],
      ),
    );
  }

  /// The repository tab this file belongs to, when the file is conflicted
  /// there.
  RepoTabState? _conflictTab() {
    for (final repo in widget.controller.tabs) {
      if (repo.repoRoot == _editor.workingCopyRoot &&
          (repo.entryFor(_editor.relPath)?.isConflicted ?? false)) {
        return repo;
      }
    }
    return null;
  }

  /// Saves pending edits first; false when the user cancels or the save fails.
  Future<bool> _saveBeforeResolving() async {
    if (!_editor.isDirty) return true;
    final ok = await showAppConfirmDialog(
      context,
      title: 'Save Changes First',
      message:
          'Save your changes to ${_editor.displayName} before resolving? '
          'Resolving works on the file on disk.',
      confirmLabel: 'Save',
      icon: Icons.save_outlined,
    );
    if (!ok || !mounted) return false;
    return widget.controller.saveEditor(_editor);
  }

  Future<void> _markResolved(RepoTabState repo) async {
    if (!await _saveBeforeResolving() || !mounted) return;
    if (ConflictDocument.hasMarkers(_editor.text.text)) {
      final ok = await showAppConfirmDialog(
        context,
        title: 'Conflict Markers Remain',
        message:
            'The file still contains conflict markers (<<<<<<< ======= '
            '>>>>>>>). Mark it resolved anyway? The markers would be '
            'committed as-is.',
        confirmLabel: 'Mark Resolved',
        icon: Icons.warning_amber_rounded,
        destructive: true,
      );
      if (!ok || !mounted) return;
    }
    await widget.controller.stageFiles(repo, [_editor.relPath]);
    if (mounted) {
      DesktopUtils.showToast(
        context,
        'Marked ${_editor.displayName} resolved.',
      );
    }
  }

  Future<void> _openResolver(RepoTabState repo) async {
    if (!await _saveBeforeResolving() || !mounted) return;
    await showConflictResolver(
      context,
      controller: widget.controller,
      tab: repo,
      paths: [_editor.relPath],
      focusPath: _editor.relPath,
    );
  }

  Widget _buildConflictNotice(ThemeData theme, RepoTabState repo) {
    final color = AppInlineMessage.colorFor(AppMessageKind.warning, theme);
    return Container(
      key: const Key('editor_conflict_notice'),
      padding: const EdgeInsets.fromLTRB(10, 4, 6, 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        border: Border(bottom: BorderSide(color: theme.dividerColor)),
      ),
      child: Row(
        children: [
          Icon(Icons.call_merge, size: 15, color: color),
          const SizedBox(width: 8),
          const Expanded(
            child: Text(
              'This file is in conflict. Edit the <<<<<<< / ======= / '
              '>>>>>>> blocks and save, then mark it resolved — or use the '
              'resolver.',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 12),
            ),
          ),
          TextButton(
            onPressed: () => _openResolver(repo),
            child: const Text('Open Resolver'),
          ),
          TextButton(
            onPressed: () => _markResolved(repo),
            child: const Text('Mark Resolved'),
          ),
        ],
      ),
    );
  }

  Widget _buildHeader(ThemeData theme) {
    final dim = theme.textTheme.bodySmall?.color?.withValues(alpha: 0.7);
    final dirty = _editor.isDirty;
    final canSave = dirty && !_editor.saving && _editor.loadError == null;
    final folder = p.dirname(_editor.relPath);
    return Container(
      height: 38,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: theme.dividerColor)),
      ),
      child: Row(
        children: [
          Icon(Icons.edit_note, size: 17, color: theme.colorScheme.primary),
          const SizedBox(width: 8),
          Text(
            _editor.displayName,
            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
          ),
          if (dirty)
            Padding(
              padding: const EdgeInsets.only(left: 6),
              child: Tooltip(
                message: 'Unsaved changes',
                child: Icon(
                  Icons.circle,
                  key: const Key('editor_unsaved_marker'),
                  size: 8,
                  color: theme.colorScheme.primary,
                ),
              ),
            ),
          const SizedBox(width: 10),
          Expanded(
            child: Tooltip(
              message: _editor.fullPath,
              waitDuration: const Duration(milliseconds: 600),
              child: Text(
                folder == '.'
                    ? p.basename(_editor.workingCopyRoot)
                    : '${p.basename(_editor.workingCopyRoot)} / $folder',
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12, color: dim),
              ),
            ),
          ),
          if (_editor.saveError != null)
            Flexible(
              child: Padding(
                padding: const EdgeInsets.only(right: 8),
                child: Text(
                  _editor.saveError!,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    color: theme.colorScheme.error,
                  ),
                ),
              ),
            ),
          if (_editor.saving)
            const Padding(
              padding: EdgeInsets.only(right: 8),
              child: SizedBox(
                width: 14,
                height: 14,
                child: CircularProgressIndicator(strokeWidth: 1.6),
              ),
            ),
          if (!_editor.loading && _editor.loadError == null)
            EditorChangeSummary(
              changes: _editor.changes,
              baselineLabel: _editor.baselineLabel,
              onPrevious: () => _goToChange(-1),
              onNext: () => _goToChange(1),
            ),
          TextButton.icon(
            key: const Key('editor_reload_button'),
            icon: const Icon(Icons.refresh, size: 16),
            label: const Text('Reload'),
            onPressed: _editor.loading || _editor.saving ? null : _reload,
          ),
          const SizedBox(width: 4),
          FilledButton.icon(
            key: const Key('editor_save_button'),
            icon: const Icon(Icons.save_outlined, size: 16),
            label: const Text('Save'),
            onPressed: canSave ? _save : null,
          ),
        ],
      ),
    );
  }

  Widget _buildEditor(ThemeData theme) {
    final settings = widget.controller.editorSettings;
    final fontSize = settings.fontSize;
    final wrap = settings.wordWrap;
    // Line numbers and change markers need one visual row per line, so
    // they are off while long lines wrap.
    final showNumbers = settings.showLineNumbers && !wrap;
    final showMarkers = settings.showChangeMarkers && !wrap;
    final showGutter = showNumbers || showMarkers;
    final base = AppTheme.monoStyle().copyWith(fontSize: fontSize);
    // The leading is split evenly above and below the glyphs, spelled out
    // for every layer: the text field would otherwise inherit `even` from
    // the theme while the line-number gutter's strut fell back to
    // proportional, placing the numbers a few pixels off the text.
    final style = base.copyWith(
      height: 1.45,
      leadingDistribution: TextLeadingDistribution.even,
      color: theme.textTheme.bodyMedium?.color,
    );
    final strut = StrutStyle(
      fontFamily: style.fontFamily,
      fontFamilyFallback: style.fontFamilyFallback,
      fontSize: fontSize,
      height: 1.45,
      leadingDistribution: TextLeadingDistribution.even,
      forceStrutHeight: true,
    );
    final gutterStyle = style.copyWith(
      color: theme.textTheme.bodySmall?.color?.withValues(alpha: 0.45),
    );
    final charWidth = (TextPainter(
      text: TextSpan(text: 'M', style: style),
      textDirection: TextDirection.ltr,
    )..layout()).width;
    const pad = EdgeInsets.symmetric(vertical: 8);
    // Exact height of a text line as laid out (strut and text scaling).
    final linePainter = TextPainter(
      text: TextSpan(text: 'M\nM', style: style),
      strutStyle: strut,
      textScaler: MediaQuery.textScalerOf(context),
      textDirection: TextDirection.ltr,
    )..layout();
    final lineHeight = linePainter.height / 2;
    linePainter.dispose();
    _lineHeight = lineHeight;
    final colors = EditorChangeColors.of(theme);
    final onSurface = theme.colorScheme.onSurface;
    final dark = theme.brightness == Brightness.dark;

    return CallbackShortcuts(
      // Line commands, only while the text itself has focus (not the find
      // panel); they take precedence over the window's shortcuts (Ctrl/
      // Cmd+A would otherwise select all files).
      bindings: {
        ..._bindingsFor({
          for (final c in EditorCommand.values)
            if (!c.native &&
                (c.group == EditorCommandGroup.lines ||
                    c.group == EditorCommandGroup.transform ||
                    c.group == EditorCommandGroup.sort ||
                    c == EditorCommand.selectAll))
              c,
        }),
        const SingleActivator(LogicalKeyboardKey.tab): _insertIndent,
        const SingleActivator(LogicalKeyboardKey.tab, shift: true): () =>
            _run(EditorCommand.outdent),
        const SingleActivator(LogicalKeyboardKey.escape): () {
          final menu = ContextMenuHost.maybeOf(context);
          if (menu != null && menu.isOpen) {
            menu.close();
          } else if (_find.visible) {
            _closeFind();
          }
        },
      },
      // The text field scrolls itself vertically (expands + _vScroll)
      // rather than sitting in an outer vertical scroll view: while
      // drag-selecting, Flutter only compensates for scrolling of the
      // text field's own viewport and its *nearest* ancestor Scrollable
      // (the horizontal one when not wrapping), so an outer vertical
      // scroll view moved the selection's anchor whenever the view
      // scrolled (auto-scroll past the edge, or the mouse wheel).
      //
      // The gutter, scrollbars and minimap count as part of the text
      // field: clicking them must not unfocus it (a desktop text field
      // drops focus on any click outside itself).
      child: TextFieldTapRegion(
        child: ValueListenableBuilder<TextEditingValue>(
          valueListenable: _editor.text,
          builder: (context, value, _) {
            final (lines, longest) = _measure(value.text);
            final sel = value.selection;
            final index = _lines;
            final caretLine = sel.isValid
                ? index.lineOf(sel.extentOffset.clamp(0, value.text.length))
                : -1;
            // No band while a selection spans lines (it would hide it).
            final highlightLine =
                settings.highlightCurrentLine &&
                    sel.isValid &&
                    (sel.isCollapsed ||
                        index.lineOf(sel.start) == index.lineOf(sel.end))
                ? caretLine
                : -1;
            // Always a Stack, so the text field keeps its place in the
            // tree (and its state, mid-gesture) as the band comes and goes.
            final field = Stack(
              children: [
                Positioned.fill(
                  child: highlightLine < 0
                      ? const SizedBox.shrink()
                      : Padding(
                          key: const Key('editor_current_line'),
                          padding: pad,
                          child: CustomPaint(
                            key: _bandKey,
                            painter: CurrentLinePainter(
                              repaint: Listenable.merge([_vScroll, _focus]),
                              lineHeight: lineHeight,
                              focused: () => _focus.hasFocus,
                              fill: onSurface.withValues(
                                alpha: dark ? 0.06 : 0.045,
                              ),
                              blurredFill: onSurface.withValues(
                                alpha: dark ? 0.035 : 0.025,
                              ),
                              border: onSurface.withValues(alpha: 0.07),
                              lineTop: () => _currentLineTop(
                                highlightLine,
                                lineHeight,
                                wrap,
                              ),
                            ),
                          ),
                        ),
                ),
                _buildTextField(style, strut, pad),
              ],
            );
            return LayoutBuilder(
              builder: (context, box) {
                final showMinimap = settings.showMinimap && box.maxWidth >= 420;
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (showGutter)
                      ValueListenableBuilder<LineChanges>(
                        valueListenable: _editor.changes,
                        builder: (context, changes, _) => _LineNumberGutter(
                          key: const Key('editor_line_numbers'),
                          lineCount: lines,
                          showNumbers: showNumbers,
                          changes: showMarkers ? changes : null,
                          colors: colors,
                          lineHeight: lineHeight,
                          currentLine: highlightLine,
                          currentLineColor: onSurface.withValues(
                            alpha: dark ? 0.06 : 0.045,
                          ),
                          currentNumberColor: theme.textTheme.bodyMedium?.color,
                          style: gutterStyle,
                          strut: strut,
                          padding: pad,
                          scrollController: _vScroll,
                          onPointerScroll: _scrollFromGutter,
                          onTapChange: _onGutterTap,
                          onTapLine: _goToLineIndex,
                        ),
                      ),
                    Expanded(
                      child: wrap
                          ? field
                          : LayoutBuilder(
                              builder: (context, c) => Scrollbar(
                                controller: _hScroll,
                                child: SingleChildScrollView(
                                  controller: _hScroll,
                                  scrollDirection: Axis.horizontal,
                                  child: SizedBox(
                                    width: (longest * charWidth + 48).clamp(
                                      c.maxWidth,
                                      double.infinity,
                                    ),
                                    child: field,
                                  ),
                                ),
                              ),
                            ),
                    ),
                    EditorOverviewScrollbar(
                      key: const Key('editor_scrollbar'),
                      text: _editor.text,
                      lineIndex: () => _lines,
                      matches: () => _editor.text.matches,
                      changes: _editor.changes,
                      showChanges: settings.showChangeMarkers,
                      scroll: _vScroll,
                      textLineHeight: lineHeight,
                    ),
                    if (showMinimap)
                      EditorMinimap(
                        text: _editor.text,
                        lineIndex: () => _lines,
                        matches: () => _editor.text.matches,
                        changes: _editor.changes,
                        showChanges: settings.showChangeMarkers,
                        scroll: _vScroll,
                        textLineHeight: lineHeight,
                        textTopPadding: 0,
                        onLineTap: _goToLineIndex,
                        showRuler: false, // the scrollbar has the marks
                      ),
                  ],
                );
              },
            );
          },
        ),
      ),
    );
  }

  /// Top of the caret line's band in the text viewport, or null when it
  /// cannot be placed. Without wrapping each line is one row; with
  /// wrapping the caret's own row is used.
  ///
  /// Read from the laid-out text itself (where the text field actually
  /// put the line), so the band sits exactly behind it.
  double? _currentLineTop(int line, double lineHeight, bool wrap) {
    final editable = _focus.context
        ?.findAncestorStateOfType<EditableTextState>()
        ?.renderEditable;
    final band = _bandKey.currentContext?.findRenderObject();
    if (editable == null ||
        !editable.hasSize ||
        !editable.attached ||
        band is! RenderBox ||
        !band.attached) {
      return null;
    }
    final sel = _editor.text.selection;
    if (!sel.isValid) return null;
    final lines = _lines;
    final position = wrap
        ? sel.extent
        : TextPosition(
            offset: lines.starts[line.clamp(0, lines.lineCount - 1)],
          );
    final caret = editable.getLocalRectForCaret(position);
    final centre = band.globalToLocal(editable.localToGlobal(caret.centerLeft));
    return centre.dy - lineHeight / 2;
  }

  /// The current-line band's painter (its coordinate space).
  final GlobalKey _bandKey = GlobalKey(debugLabel: 'editor_current_line');

  /// Height of one text line, from the last build.
  double _lineHeight = EditorSettings.defaultFontSize * 1.45;

  /// The app's own context menu instead of Flutter's text toolbar. Flutter
  /// still decides when to open it and places the caret first; its toolbar
  /// is replaced by the shared menu right after the frame it appears in.
  Widget _buildContextMenu(BuildContext _, EditableTextState field) {
    final host = ContextMenuHost.maybeOf(context);
    if (host == null) {
      return AdaptiveTextSelectionToolbar.editableText(
        editableTextState: field,
      );
    }
    final position = field.contextMenuAnchors.primaryAnchor;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !field.mounted) return;
      field.hideToolbar();
      final selection = _editor.text.selection;
      final hasSelection = selection.isValid && !selection.isCollapsed;
      // The text keeps the focus, and so its visible selection, while the
      // menu is open.
      Widget item(EditorCommand c, {bool enabled = true}) =>
          TextFieldTapRegion(
            child: ContextMenuItem(
              label: c.label,
              icon: c.icon,
              onPressed: enabled ? () => _run(c) : null,
              requestFocusOnHover: false,
            ),
          );
      host.show(position, keepFocus: _focus, [
        item(EditorCommand.cut, enabled: hasSelection),
        item(EditorCommand.copy, enabled: hasSelection),
        item(EditorCommand.paste),
        const MenuSeparator(),
        item(EditorCommand.selectAll),
      ]);
    });
    return const SizedBox.shrink();
  }

  Widget _buildTextField(TextStyle style, StrutStyle strut, EdgeInsets pad) {
    final field = TextField(
      key: const Key('file_editor_text_field'),
      controller: _editor.text,
      focusNode: _focus,
      undoController: _editor.undo,
      autofocus: true,
      scrollController: _vScroll,
      contextMenuBuilder: _buildContextMenu,
      expands: true,
      maxLines: null,
      minLines: null,
      style: style,
      strutStyle: strut,
      cursorWidth: 1.5,
      keyboardType: TextInputType.multiline,
      autocorrect: false,
      enableSuggestions: false,
      smartDashesType: SmartDashesType.disabled,
      smartQuotesType: SmartQuotesType.disabled,
      decoration: InputDecoration(
        border: InputBorder.none,
        enabledBorder: InputBorder.none,
        focusedBorder: InputBorder.none,
        filled: false,
        isCollapsed: true,
        // Desktop platforms default to compact density, which takes 4px
        // off the top padding: the text then sat above its line numbers
        // (and the current-line band), which use [pad] as given.
        visualDensity: VisualDensity.standard,
        contentPadding: pad.copyWith(left: 6, right: 24),
      ),
    );
    return ScrollConfiguration(
      behavior: const _NoAutoScrollbar(),
      child: field,
    );
  }

  /// Line count and longest line (in columns, tabs counted as 8) of [text].
  String? _measuredText;
  (int, int) _measured = (1, 0);

  (int, int) _measure(String text) {
    if (identical(text, _measuredText)) return _measured;
    var lines = 1;
    var longest = 0;
    var col = 0;
    for (var i = 0; i < text.length; i++) {
      final c = text.codeUnitAt(i);
      if (c == 0x0A) {
        lines++;
        if (col > longest) longest = col;
        col = 0;
      } else {
        col += c == 0x09 ? 8 : 1;
      }
    }
    if (col > longest) longest = col;
    _measuredText = text;
    return _measured = (lines, longest);
  }
}

/// The editor's status items (caret position, indentation, encoding, line
/// endings), shown in the window's status bar while an editor tab is
/// selected.
class EditorStatusItems extends StatelessWidget {
  const EditorStatusItems({
    super.key,
    required this.editor,
    this.settings = const EditorSettings(),
  });

  final FileEditorState editor;
  final EditorSettings settings;

  @override
  Widget build(BuildContext context) {
    if (editor.loading || editor.loadError != null) {
      return const SizedBox.shrink();
    }
    final theme = Theme.of(context);
    final style = TextStyle(
      fontSize: 11,
      color: theme.textTheme.bodySmall?.color?.withValues(alpha: 0.75),
    );
    final unit = editor.indentUnitFor(settings);
    final indent = unit == '\t' ? 'Tabs' : 'Spaces: ${unit.length}';
    return ValueListenableBuilder<TextEditingValue>(
      valueListenable: editor.text,
      builder: (context, value, _) {
        final offset = value.selection.isValid
            ? value.selection.extentOffset.clamp(0, value.text.length)
            : 0;
        final before = value.text.substring(0, offset);
        final line = '\n'.allMatches(before).length + 1;
        final col = offset - (before.lastIndexOf('\n') + 1) + 1;
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'Ln $line, Col $col',
              key: const Key('editor_cursor_position'),
              style: style,
            ),
            for (final item in [
              if (settings.autoSave) 'Autosave',
              indent,
              'UTF-8',
              editor.usesCrlf ? 'CRLF' : 'LF',
            ]) ...[const SizedBox(width: 14), Text(item, style: style)],
          ],
        );
      },
    );
  }
}

/// Leaves out the scrollbar Flutter adds inside multi-line text fields on
/// desktop: the editor has its own ([EditorOverviewScrollbar]). Turning it off with
/// `copyWith(scrollbars: false)` has no effect, as the text field turns it
/// back on.
class _NoAutoScrollbar extends MaterialScrollBehavior {
  const _NoAutoScrollbar();

  @override
  Widget buildScrollbar(
    BuildContext context,
    Widget child,
    ScrollableDetails details,
  ) => child;
}

class _MenuRow extends StatelessWidget {
  const _MenuRow(this.icon, this.label);

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Icon(icon, size: 16),
      const SizedBox(width: 10),
      Flexible(
        child: Text(
          label,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 13),
        ),
      ),
    ],
  );
}

/// Line numbers, change candles and the current-line band, beside the
/// text and scrolled with it.
class _LineNumberGutter extends StatelessWidget {
  const _LineNumberGutter({
    super.key,
    required this.lineCount,
    required this.showNumbers,
    required this.changes,
    required this.colors,
    required this.lineHeight,
    required this.currentLine,
    required this.currentLineColor,
    required this.currentNumberColor,
    required this.style,
    required this.strut,
    required this.padding,
    required this.scrollController,
    required this.onPointerScroll,
    required this.onTapChange,
    required this.onTapLine,
  });

  final int lineCount;
  final bool showNumbers;

  /// Changes to mark; null hides the candles.
  final LineChanges? changes;
  final EditorChangeColors colors;
  final double lineHeight;

  /// Caret line to highlight, or -1.
  final int currentLine;
  final Color currentLineColor;
  final Color? currentNumberColor;
  final TextStyle style;
  final StrutStyle strut;
  final EdgeInsets padding;

  /// The text's vertical scroll, which the gutter's content follows.
  final ScrollController scrollController;
  final ValueChanged<PointerScrollEvent> onPointerScroll;

  /// A click on the candle column at [line].
  final void Function(int line, Offset globalPosition) onTapChange;

  /// A click on the line numbers at [line].
  final ValueChanged<int> onTapLine;

  /// Width of the candle column left of the numbers.
  static const double candleColumn = 11;

  Widget _numbers() {
    final digits = '$lineCount'.length.clamp(3, 9);
    String n(int i) => '${i + 1}'.padLeft(digits);
    if (currentLine < 0 || currentLine >= lineCount) {
      return Text(
        List.generate(lineCount, n).join('\n'),
        style: style,
        strutStyle: strut,
        textAlign: TextAlign.right,
        softWrap: false,
      );
    }
    final before = List.generate(currentLine, n).join('\n');
    final after = List.generate(
      lineCount - currentLine - 1,
      (i) => n(currentLine + 1 + i),
    ).join('\n');
    return Text.rich(
      TextSpan(
        children: [
          if (currentLine > 0) TextSpan(text: '$before\n'),
          TextSpan(
            text: n(currentLine),
            style: TextStyle(color: currentNumberColor),
          ),
          if (currentLine < lineCount - 1) TextSpan(text: '\n$after'),
        ],
      ),
      style: style,
      strutStyle: strut,
      textAlign: TextAlign.right,
      softWrap: false,
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final markers = changes != null;
    final content = CustomPaint(
      painter: ChangeGutterPainter(
        changes: changes,
        colors: colors,
        lineHeight: lineHeight,
        candleX: 4,
        currentLine: currentLine,
        currentLineColor: currentLineColor,
      ),
      child: Padding(
        padding: EdgeInsets.only(left: markers ? candleColumn : 8, right: 8),
        child: showNumbers
            ? _numbers()
            : SizedBox(width: 0, height: lineCount * lineHeight),
      ),
    );
    return Container(
      padding: padding.copyWith(left: 0, right: 0),
      decoration: BoxDecoration(
        color: theme.colorScheme.onSurface.withValues(alpha: 0.03),
        border: Border(
          right: BorderSide(color: theme.dividerColor.withValues(alpha: 0.6)),
        ),
      ),
      child: Listener(
        onPointerSignal: (e) {
          if (e is PointerScrollEvent) onPointerScroll(e);
        },
        child: ScrollConfiguration(
          behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
          child: _FollowScroll(
            controller: scrollController,
            child: ExcludeSemantics(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapUp: (d) {
                  final line = (d.localPosition.dy / lineHeight).floor();
                  if (line < 0 || line >= lineCount) return;
                  if (markers && d.localPosition.dx <= candleColumn + 2) {
                    onTapChange(line, d.globalPosition);
                  } else {
                    onTapLine(line);
                  }
                },
                child: content,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Shows its child scrolled by [controller]'s offset, clipped to its own
/// box, without a scroll position of its own: the line numbers read the
/// text's offset when they paint, so they cannot drift from the text
/// (a separate, synced scroll view lagged behind or clamped short).
class _FollowScroll extends SingleChildRenderObjectWidget {
  const _FollowScroll({required this.controller, super.child});

  final ScrollController controller;

  @override
  _RenderFollowScroll createRenderObject(BuildContext context) =>
      _RenderFollowScroll(controller);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderFollowScroll renderObject,
  ) => renderObject.controller = controller;
}

class _RenderFollowScroll extends RenderProxyBox {
  _RenderFollowScroll(this._controller);

  ScrollController _controller;
  set controller(ScrollController value) {
    if (identical(value, _controller)) return;
    if (attached) {
      _controller.removeListener(markNeedsPaint);
      value.addListener(markNeedsPaint);
    }
    _controller = value;
    markNeedsPaint();
  }

  double get _scrollOffset {
    final positions = _controller.positions;
    if (positions.length != 1) return 0;
    final p = positions.single;
    return p.hasPixels ? p.pixels : 0;
  }

  final LayerHandle<ClipRectLayer> _clip = LayerHandle<ClipRectLayer>();

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _controller.addListener(markNeedsPaint);
  }

  @override
  void detach() {
    _controller.removeListener(markNeedsPaint);
    super.detach();
  }

  @override
  void dispose() {
    _clip.layer = null;
    super.dispose();
  }

  BoxConstraints _childConstraints(BoxConstraints c) =>
      c.copyWith(minHeight: 0, maxHeight: double.infinity);

  Size _sizeFor(BoxConstraints c, Size child) => c.constrain(
    Size(child.width, c.hasBoundedHeight ? c.maxHeight : child.height),
  );

  @override
  Size computeDryLayout(covariant BoxConstraints constraints) {
    final c = child;
    if (c == null) return constraints.smallest;
    return _sizeFor(
      constraints,
      c.getDryLayout(_childConstraints(constraints)),
    );
  }

  @override
  void performLayout() {
    final c = child;
    if (c == null) {
      size = constraints.smallest;
      return;
    }
    c.layout(_childConstraints(constraints), parentUsesSize: true);
    size = _sizeFor(constraints, c.size);
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final c = child;
    if (c == null) return;
    _clip.layer = context.pushClipRect(
      needsCompositing,
      offset,
      Offset.zero & size,
      (context, offset) =>
          context.paintChild(c, offset + Offset(0, -_scrollOffset)),
      oldLayer: _clip.layer,
    );
  }

  @override
  void applyPaintTransform(RenderBox child, Matrix4 transform) {
    transform.multiply(Matrix4.translationValues(0, -_scrollOffset, 0));
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) {
    final c = child;
    if (c == null) return false;
    return result.addWithPaintOffset(
      offset: Offset(0, -_scrollOffset),
      position: position,
      hitTest: (result, local) => c.hitTest(result, position: local),
    );
  }

  @override
  Rect? describeApproximatePaintClip(RenderObject child) => Offset.zero & size;
}
