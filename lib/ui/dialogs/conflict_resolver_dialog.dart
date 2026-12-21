import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:smart_vcs_kit/smart_vcs_kit.dart';

import '../../models/conflict_models.dart';
import '../../models/git_models.dart';
import '../../services/git_exception.dart';
import '../../services/git_service_advanced.dart';
import '../../state/git_controller.dart';
import 'merge_tool_dialog.dart';

/// Opens the 3-way Git conflict resolver for [paths] (all conflicted items in
/// [tab] when null), initially focusing [focusPath].
Future<void> showConflictResolver(
  BuildContext context, {
  required GitController controller,
  required RepoTabState tab,
  List<String>? paths,
  String? focusPath,
}) {
  return showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => ConflictResolverDialog(
      controller: controller,
      tab: tab,
      paths: paths,
      focusPath: focusPath,
    ),
  );
}

/// Works through Git conflicts one item at a time:
/// - content conflicts (`UU`, `AA`) are merged block by block
///   (ours / theirs / both / base / hand-edited), saved, and staged;
/// - binary files choose a complete stage (`--ours`, `--theirs`, `:1:`);
/// - add/delete structural conflicts explain the clash and offer keeping or
///   removing the file.
class ConflictResolverDialog extends StatefulWidget {
  const ConflictResolverDialog({
    super.key,
    required this.controller,
    required this.tab,
    this.paths,
    this.focusPath,
  });

  final GitController controller;
  final RepoTabState tab;
  final List<String>? paths;
  final String? focusPath;

  @override
  State<ConflictResolverDialog> createState() => _ConflictResolverState();
}

/// Block-by-block merge state for one conflicted text file.
class _TextMerge {
  _TextMerge._({
    required this.original,
    required this.encoding,
    required this.doc,
    required this.stamp,
  }) : resolutions = List.filled(
         doc?.hunks.length ?? 0,
         HunkResolution.unresolved,
       ),
       keys = List.generate(doc?.hunks.length ?? 0, (_) => GlobalKey());

  static _TextMerge? load(String path) {
    final file = File(path);
    if (!file.existsSync()) return null;
    final stat = file.statSync();
    if (stat.size > 8 * 1024 * 1024) return null;
    final bytes = file.readAsBytesSync();
    final probe = bytes.length > 8000 ? 8000 : bytes.length;
    for (var i = 0; i < probe; i++) {
      if (bytes[i] == 0) return null;
    }
    final (text, encoding) = decodeConflictText(bytes);
    return _TextMerge._(
      original: text,
      encoding: encoding,
      doc: ConflictDocument.parse(text),
      stamp: (stat.modified, stat.size),
    );
  }

  final String original;
  final Encoding encoding;
  final ConflictDocument? doc;
  final (DateTime, int) stamp;
  final List<HunkResolution> resolutions;
  final List<GlobalKey> keys;

  int current = 0;
  int? editing;
  final Set<int> expandedSegments = {};

  bool get malformed => doc == null && ConflictDocument.hasMarkers(original);
  bool get hasBlocks => (doc?.hunks.length ?? 0) > 0;
  int get resolvedCount => resolutions.where((r) => r.isResolved).length;
  bool get allResolved => resolvedCount == resolutions.length;
  bool get changed => resolvedCount > 0;

  String render() => doc?.render(resolutions) ?? original;

  bool changedOnDisk(String path) {
    try {
      final s = File(path).statSync();
      return s.modified != stamp.$1 || s.size != stamp.$2;
    } on FileSystemException {
      return true;
    }
  }
}

class _ConflictResolverState extends State<ConflictResolverDialog> {
  GitController get _controller => widget.controller;
  RepoTabState get _tab => widget.tab;

  late final List<String> _paths;
  Map<String, GitConflictInfo> _info = const {};
  bool _infoLoading = true;
  String? _infoError;
  String? _selected;
  final Map<String, _TextMerge?> _merges = {};
  bool _working = false;
  String? _error;
  final _focusNode = FocusNode(debugLabel: 'conflict-resolver');
  final _editCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _paths = List.of(
      widget.paths ??
          (_tab.files.where((f) => f.isConflicted).map((f) => f.path).toList()
            ..sort()),
    );
    _selected = widget.focusPath != null && _paths.contains(widget.focusPath)
        ? widget.focusPath
        : _paths.firstOrNull;
    _controller.addListener(_onControllerChanged);
    _loadInfo();
  }

  @override
  void dispose() {
    _controller.removeListener(_onControllerChanged);
    _focusNode.dispose();
    _editCtrl.dispose();
    super.dispose();
  }

  void _onControllerChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _loadInfo() async {
    final open = _paths.where(_isConflicted).toList();
    final loaded = <String, GitConflictInfo>{};
    try {
      for (final path in open) {
        final entry = _entry(path);
        final kind = entry == null
            ? GitConflictKind.unknown
            : conflictKindOf(entry);
        final full = _fullPath(path);
        final versions = await _controller.gitService.conflictVersions(
          _tab.repoRoot,
          path,
        );
        var isBinary = false;
        final file = File(full);
        if (file.existsSync()) {
          try {
            final bytes = file.readAsBytesSync();
            final probe = bytes.length > 8000 ? 8000 : bytes.length;
            for (var i = 0; i < probe; i++) {
              if (bytes[i] == 0) {
                isBinary = true;
                break;
              }
            }
          } catch (_) {}
        }
        loaded[path] = GitConflictInfo(
          relPath: path,
          fullPath: full,
          kind: kind,
          base: versions.base,
          ours: versions.ours,
          theirs: versions.theirs,
          isBinary: isBinary,
        );
      }
      if (!mounted) return;
      setState(() {
        _info = {..._info, ...loaded};
        _infoLoading = false;
        _infoError = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _infoLoading = false;
        _infoError = e is GitException ? e.message : '$e';
      });
    }
  }

  bool _isConflicted(String path) => _tab.entryFor(path)?.isConflicted ?? false;

  GitFileStatus? _entry(String path) => _tab.entryFor(path);

  String _fullPath(String path) => p.join(_tab.repoRoot, path);

  GitConflictKind _kind(String path) {
    final info = _info[path];
    if (info != null) return info.kind;
    final e = _entry(path);
    return e == null ? GitConflictKind.unknown : conflictKindOf(e);
  }

  _TextMerge? _mergeFor(String path) =>
      _merges.putIfAbsent(path, () => _TextMerge.load(_fullPath(path)));

  List<String> get _remaining => _paths.where(_isConflicted).toList();

  // ---------------------------------------------------------------------
  // Actions
  // ---------------------------------------------------------------------

  Future<void> _run(String path, Future<void> Function() action) async {
    setState(() {
      _working = true;
      _error = null;
    });
    try {
      await action();
    } on GitException catch (e) {
      _error = e.message;
    } on MergeToolException catch (e) {
      _error = e.message;
    } catch (e) {
      _error = '$e';
    }
    if (!mounted) return;
    setState(() {
      _working = false;
      if (!_isConflicted(path)) {
        _merges.remove(path);
        final next = _remaining.firstOrNull;
        if (next != null) _selected = next;
      }
    });
    _focusNode.requestFocus();
  }

  Future<bool> _confirm(
    String title,
    String message, {
    String confirmLabel = 'Continue',
    bool destructive = true,
  }) async {
    return showAppConfirmDialog(
      context,
      title: title,
      message: message,
      confirmLabel: confirmLabel,
      icon: destructive ? Icons.warning_amber_rounded : Icons.help_outline,
      destructive: destructive,
    );
  }

  Future<bool> _checkEditors(String path) async {
    final full = p.normalize(_fullPath(path));
    final dirty = _controller.unsavedEditors
        .where((e) => p.normalize(e.fullPath) == full)
        .toList();
    if (dirty.isEmpty) return true;
    return _confirm(
      'Unsaved Editor Changes',
      '"$path" is open in an editor tab with unsaved changes. Resolving '
          'rewrites the file on disk; saving the editor later would overwrite '
          'the resolution.',
      confirmLabel: 'Resolve Anyway',
    );
  }

  Future<void> _accept(String path, GitConflictAccept accept) async {
    if (accept.discardsChanges &&
        !await _confirm(
          accept.label,
          '${accept.description}\n\nApply to "$path"?',
          confirmLabel: 'Resolve',
        )) {
      return;
    }
    if (!await _checkEditors(path)) return;
    await _run(path, () async {
      await _controller.resolveConflictPaths(_tab, [path], accept);
    });
  }

  Future<void> _markResolvedAsIs(String path, {bool hasMarkers = false}) async {
    if (hasMarkers &&
        !await _confirm(
          'Conflict Markers Remain',
          '"$path" still contains conflict markers (<<<<<<< ======= '
              '>>>>>>>). Marking it resolved stages them as-is.',
          confirmLabel: 'Mark Resolved',
        )) {
      return;
    }
    await _run(
      path,
      () => _controller.resolveConflictPaths(
        _tab,
        [path],
        GitConflictAccept.working,
      ),
    );
  }

  Future<void> _saveMerge(String path, {required bool markResolved}) async {
    final merge = _merges[path];
    if (merge == null) return;
    final full = _fullPath(path);
    if (merge.changedOnDisk(full)) {
      final reload = await showDialog<bool>(
        context: context,
        builder: (ctx) => AppDialog(
          title: 'File Changed on Disk',
          icon: Icons.sync_problem,
          accentColor: AppInlineMessage.colorFor(
            AppMessageKind.warning,
            Theme.of(ctx),
          ),
          width: 440,
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            OutlinedButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Reload File'),
            ),
            AppDestructiveButton(
              label: 'Overwrite',
              onPressed: () => Navigator.pop(ctx, false),
            ),
          ],
          child: Text(
            '"$path" was changed by another program after the resolver '
            'opened it. Reload it (your choices here are lost) or overwrite '
            'it with the merge?',
          ),
        ),
      );
      if (reload == null) return;
      if (reload) {
        setState(() => _merges.remove(path));
        return;
      }
    }
    if (!await _checkEditors(path)) return;
    final text = merge.render();
    await _run(path, () async {
      await _controller.saveMergedFile(
        _tab,
        path,
        text,
        encoding: merge.encoding,
        markResolved: markResolved,
      );
      if (!markResolved) _merges.remove(path);
    });
  }

  void _openInEditor(String path) {
    Navigator.pop(context);
    _controller.openFileEditor(_tab, path);
  }

  Future<void> _runExternalTool(String path) async {
    var command = _controller.mergeToolCommand;
    if (command == null || command.trim().isEmpty) {
      command = await showMergeToolDialog(context, _controller);
      if (command == null || command.trim().isEmpty) return;
    }
    final info = _info[path];
    if (info == null || (!info.hasOurs && !info.hasTheirs)) {
      setState(
        () => _error =
            'Git did not record stage versions for "$path", so an external '
            'merge tool cannot be launched.',
      );
      return;
    }
    if (!await _checkEditors(path)) return;

    final full = _fullPath(path);
    final tool = command;
    await _run(path, () async {
      final tempDir = await Directory.systemTemp.createTemp('smart_git_merge_');
      try {
        final baseFile = File(p.join(tempDir.path, 'base_${p.basename(path)}'));
        final mineFile = File(p.join(tempDir.path, 'ours_${p.basename(path)}'));
        final theirsFile = File(
          p.join(tempDir.path, 'theirs_${p.basename(path)}'),
        );
        await baseFile.writeAsString(info.base ?? '');
        await mineFile.writeAsString(info.ours ?? '');
        await theirsFile.writeAsString(info.theirs ?? '');

        final code = await runMergeTool(
          tool,
          base: baseFile.path,
          mine: mineFile.path,
          theirs: theirsFile.path,
          merged: full,
          workingDirectory: _tab.repoRoot,
        );
        _merges.remove(path);
        final merge = _mergeFor(path);
        final markersLeft =
            merge == null || ConflictDocument.hasMarkers(merge.original);
        if (!mounted) return;
        if (code != 0 || markersLeft) {
          _error = code != 0
              ? 'The merge tool exited with code $code; the file was left '
                    'conflicted.'
              : 'The merge tool closed but conflict markers remain in the file.';
          return;
        }
        if (await _confirm(
          'Merge Tool Finished',
          'No conflict markers remain in "$path". Stage it as resolved?',
          confirmLabel: 'Mark Resolved',
          destructive: false,
        )) {
          await _controller.resolveConflictPaths(
            _tab,
            [path],
            GitConflictAccept.working,
          );
        }
      } finally {
        await tempDir.delete(recursive: true);
      }
    });
  }

  // ---------------------------------------------------------------------
  // Block navigation and choices
  // ---------------------------------------------------------------------

  _TextMerge? get _currentMerge {
    final s = _selected;
    if (s == null || !_merges.containsKey(s)) return null;
    final m = _merges[s];
    return m != null && m.hasBlocks ? m : null;
  }

  void _goToBlock(_TextMerge merge, int index) {
    if (index < 0 || index >= merge.resolutions.length) return;
    setState(() => merge.current = index);
    final ctx = merge.keys[index].currentContext;
    if (ctx != null) {
      Scrollable.ensureVisible(
        ctx,
        alignment: 0.15,
        duration: const Duration(milliseconds: 180),
      );
    } else {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final c = merge.keys[index].currentContext;
        if (c != null) Scrollable.ensureVisible(c, alignment: 0.15);
      });
    }
  }

  void _step(int delta) {
    final m = _currentMerge;
    if (m == null) return;
    final n = m.resolutions.length;
    for (var i = 1; i <= n; i++) {
      final idx = m.current + delta * i;
      if (idx < 0 || idx >= n) break;
      if (!m.resolutions[idx].isResolved) return _goToBlock(m, idx);
    }
    _goToBlock(m, (m.current + delta).clamp(0, n - 1));
  }

  void _choose(_TextMerge merge, int index, HunkResolution r) {
    setState(() {
      merge.resolutions[index] = r;
      merge.current = index;
      if (merge.editing == index) merge.editing = null;
    });
    if (r.isResolved) {
      final next = merge.resolutions.indexWhere((x) => !x.isResolved);
      if (next != -1) _goToBlock(merge, next);
    }
  }

  void _chooseAll(_TextMerge merge, HunkChoice choice) {
    setState(() {
      for (var i = 0; i < merge.resolutions.length; i++) {
        if (!merge.resolutions[i].isResolved) {
          merge.resolutions[i] = HunkResolution(choice);
        }
      }
      merge.editing = null;
    });
  }

  void _startEdit(_TextMerge merge, int index) {
    final hunk = merge.doc!.hunks[index];
    final r = merge.resolutions[index];
    final lines = r.isResolved
        ? hunk.linesFor(r, cr: '')
        : [...hunk.mine, ...hunk.theirs];
    _editCtrl.text = displayLines(lines).join('\n');
    setState(() {
      merge.editing = index;
      merge.current = index;
    });
  }

  void _chooseCurrent(HunkChoice choice) {
    final m = _currentMerge;
    if (m == null || m.editing != null) return;
    _choose(m, m.current, HunkResolution(choice));
  }

  // ---------------------------------------------------------------------
  // Build
  // ---------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final remaining = _remaining;
    final done = _paths.length - remaining.length;
    final selected = _selected;

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.arrowDown, alt: true): () =>
            _step(1),
        const SingleActivator(LogicalKeyboardKey.arrowUp, alt: true): () =>
            _step(-1),
        const SingleActivator(LogicalKeyboardKey.keyM, alt: true): () =>
            _chooseCurrent(HunkChoice.mine),
        const SingleActivator(LogicalKeyboardKey.keyT, alt: true): () =>
            _chooseCurrent(HunkChoice.theirs),
        const SingleActivator(LogicalKeyboardKey.keyB, alt: true): () =>
            _chooseCurrent(HunkChoice.mineThenTheirs),
        const SingleActivator(LogicalKeyboardKey.keyS, control: true): () {
          final s = _selected;
          final m = _currentMerge;
          if (s != null && m != null && m.allResolved && !_working) {
            _saveMerge(s, markResolved: true);
          }
        },
      },
      child: Focus(
        focusNode: _focusNode,
        autofocus: true,
        child: AppDialog(
          title: 'Resolve Conflicts',
          subtitle: _tab.repoRoot,
          icon: Icons.call_merge,
          accentColor: AppInlineMessage.colorFor(
            AppMessageKind.warning,
            Theme.of(context),
          ),
          width: (size.width - 48).clamp(640.0, 1500.0),
          height: (size.height - 48).clamp(420.0, 1100.0),
          insetPadding: const EdgeInsets.all(24),
          busy: _working || _infoLoading,
          dismissible: !_working,
          headerDivider: true,
          bodyPadding: EdgeInsets.zero,
          scrollable: false,
          footerLeading: Text(
            remaining.isEmpty
                ? 'All ${_paths.length} item(s) resolved'
                : '$done of ${_paths.length} resolved · Alt+↑/↓ block · '
                      'Alt+M/T/B ours/theirs/both · Ctrl+S save & stage',
            style: TextStyle(
              fontSize: 11.5,
              color: Theme.of(context).colorScheme.onSurface
                  .withValues(alpha: 0.65),
            ),
          ),
          actions: [
            FilledButton(
              onPressed: _working ? null : () => Navigator.pop(context),
              child: Text(remaining.isEmpty ? 'Done' : 'Close'),
            ),
          ],
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(width: 250, child: _buildItemList(context)),
              const VerticalDivider(width: 1),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (_error != null)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(14, 10, 14, 0),
                        child: AppInlineMessage(_error!),
                      ),
                    if (_infoError != null)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(14, 10, 14, 0),
                        child: AppInlineMessage(
                          'Could not read conflict details: $_infoError',
                          kind: AppMessageKind.warning,
                        ),
                      ),
                    Expanded(
                      child: remaining.isEmpty
                          ? _buildAllDone(context)
                          : selected == null
                          ? const SizedBox.shrink()
                          : KeyedSubtree(
                              key: ValueKey(selected),
                              child: _buildDetail(context, selected),
                            ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildItemList(BuildContext context) {
    final theme = Theme.of(context);
    final warn = AppInlineMessage.colorFor(AppMessageKind.warning, theme);
    final ok = AppInlineMessage.colorFor(AppMessageKind.success, theme);
    return ListView.builder(
      padding: const EdgeInsets.symmetric(vertical: 6),
      itemCount: _paths.length,
      itemBuilder: (context, i) {
        final path = _paths[i];
        final open = _isConflicted(path);
        final kind = _kind(path);
        final merge = _merges[path];
        final progress = open && merge != null && merge.hasBlocks
            ? ' · ${merge.resolvedCount}/${merge.resolutions.length}'
            : '';
        final isSelected = path == _selected;
        return Material(
          color: isSelected
              ? theme.colorScheme.primary.withValues(alpha: 0.14)
              : Colors.transparent,
          child: InkWell(
            key: ValueKey('conflict_item_$path'),
            onTap: () => setState(() {
              _selected = path;
              _error = null;
            }),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
              child: Row(
                children: [
                  Icon(
                    open
                        ? (kind.isStructural
                              ? Icons.account_tree_outlined
                              : Icons.warning_amber_rounded)
                        : Icons.check_circle,
                    size: 16,
                    color: open ? warn : ok,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          p.basename(path),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w500,
                            decoration: open
                                ? null
                                : TextDecoration.lineThrough,
                          ),
                        ),
                        Text(
                          open
                              ? '${kind.label}'
                                    '${_info[path]?.isBinary == true ? ' (binary)' : ''}'
                                    '$progress'
                              : 'Resolved',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11,
                            color: theme.colorScheme.onSurface.withValues(
                              alpha: 0.6,
                            ),
                          ),
                        ),
                        if (p.dirname(path) != '.')
                          Text(
                            p.dirname(path),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 10.5,
                              color: theme.colorScheme.onSurface.withValues(
                                alpha: 0.45,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildAllDone(BuildContext context) {
    final ok = AppInlineMessage.colorFor(
      AppMessageKind.success,
      Theme.of(context),
    );
    final op = _tab.operationState;
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.check_circle_outline, size: 44, color: ok),
          const SizedBox(height: 12),
          const Text(
            'All conflicts resolved',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 6),
          Text(
            op.isInProgress
                ? 'Use Continue in the banner (or Commit for a merge) to finish ${op.label}.'
                : 'Review the staged changes, then commit them.',
            style: const TextStyle(fontSize: 12.5),
          ),
        ],
      ),
    );
  }

  Widget _buildDetail(BuildContext context, String path) {
    if (!_isConflicted(path)) {
      return const Center(
        child: Text('Resolved.', style: TextStyle(fontSize: 13)),
      );
    }
    if (_infoLoading) {
      return const Center(child: CircularProgressIndicator());
    }
    final kind = _kind(path);
    final info = _info[path];
    if (kind.isStructural) {
      return _buildStructural(context, path, info, kind);
    }
    final merge = info?.isBinary == true ? null : _mergeFor(path);
    if (merge == null) return _buildBinary(context, path, info);
    return _buildText(context, path, info, merge);
  }

  // ---------------------------------------------------------------------
  // Shared widgets
  // ---------------------------------------------------------------------

  Widget _header(
    BuildContext context,
    String path,
    GitConflictInfo? info, {
    List<Widget> trailing = const [],
  }) {
    final theme = Theme.of(context);
    final op = _tab.operationState;
    final subtitle = <String>[
      _kind(path).label,
      if (op.isInProgress) op.label,
      if (info?.hasBase == true) 'base available (:1:)',
    ].join(' · ');
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 10, 10, 8),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SelectableText(
                  path,
                  style: AppTheme.monoStyle(fontSize: 13),
                  maxLines: 1,
                ),
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11.5,
                    color: theme.colorScheme.onSurface.withValues(alpha: 0.6),
                  ),
                ),
              ],
            ),
          ),
          ...trailing,
        ],
      ),
    );
  }

  Widget _wholeFileMenu(String path, GitConflictInfo? info) {
    final kind = info?.kind ?? _kind(path);
    final hasBase = info?.hasBase ?? false;
    final options = applicableGitAccepts([(kind: kind, hasBase: hasBase)])
        .where((a) => a != GitConflictAccept.working)
        .toList();
    return MenuAnchor(
      menuChildren: [
        for (final a in options)
          MenuItemButton(
            onPressed: _working ? null : () => _accept(path, a),
            child: Tooltip(
              message: a.description,
              waitDuration: const Duration(milliseconds: 400),
              child: Text(a.label),
            ),
          ),
      ],
      builder: (context, ctrl, _) => OutlinedButton.icon(
        icon: const Icon(Icons.description_outlined, size: 15),
        label: const Text('Whole File'),
        onPressed: _working || options.isEmpty
            ? null
            : () => ctrl.isOpen ? ctrl.close() : ctrl.open(),
      ),
    );
  }

  Widget _monoBox(
    BuildContext context,
    List<String> lines, {
    Color? background,
    String empty = '(no lines)',
    int? maxLines,
  }) {
    final theme = Theme.of(context);
    final shown = maxLines != null && lines.length > maxLines
        ? [...lines.take(maxLines), '… ${lines.length - maxLines} more lines']
        : lines;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
      color: background,
      child: lines.isEmpty
          ? Text(
              empty,
              style: TextStyle(
                fontSize: 11.5,
                fontStyle: FontStyle.italic,
                color: theme.colorScheme.onSurface.withValues(alpha: 0.5),
              ),
            )
          : SelectableText(
              shown.join('\n'),
              style: AppTheme.monoStyle(
                fontSize: 12,
                color: theme.colorScheme.onSurface,
              ),
            ),
    );
  }

  // ---------------------------------------------------------------------
  // Text conflicts
  // ---------------------------------------------------------------------

  Widget _buildText(
    BuildContext context,
    String path,
    GitConflictInfo? info,
    _TextMerge merge,
  ) {
    final theme = Theme.of(context);
    final toolbar = Wrap(
      spacing: 6,
      runSpacing: 6,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (merge.hasBlocks) ...[
          IconButton(
            tooltip: 'Previous block (Alt+↑)',
            icon: const Icon(Icons.keyboard_arrow_up, size: 18),
            visualDensity: VisualDensity.compact,
            onPressed: () => _step(-1),
          ),
          Text(
            'Block ${merge.current + 1} of ${merge.resolutions.length} · '
            '${merge.resolutions.length - merge.resolvedCount} unresolved',
            style: const TextStyle(fontSize: 12),
          ),
          IconButton(
            tooltip: 'Next block (Alt+↓)',
            icon: const Icon(Icons.keyboard_arrow_down, size: 18),
            visualDensity: VisualDensity.compact,
            onPressed: () => _step(1),
          ),
          const SizedBox(width: 6),
          OutlinedButton(
            onPressed: merge.allResolved
                ? null
                : () => _chooseAll(merge, HunkChoice.mine),
            child: const Text('Rest: Ours'),
          ),
          OutlinedButton(
            onPressed: merge.allResolved
                ? null
                : () => _chooseAll(merge, HunkChoice.theirs),
            child: const Text('Rest: Theirs'),
          ),
          TextButton(
            onPressed: merge.changed
                ? () => setState(() {
                    merge.resolutions.fillRange(
                      0,
                      merge.resolutions.length,
                      HunkResolution.unresolved,
                    );
                    merge.editing = null;
                  })
                : null,
            child: const Text('Reset'),
          ),
        ],
      ],
    );

    Widget body;
    if (merge.malformed) {
      body = _centeredNote(
        context,
        AppMessageKind.warning,
        'The conflict markers in this file are incomplete or out of order, '
        'so it cannot be merged block by block. Fix it in the editor or an '
        'external merge tool, or choose a whole version.',
      );
    } else if (!merge.hasBlocks) {
      body = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(14, 4, 14, 8),
            child: AppInlineMessage(
              'No conflict markers remain in this file — it looks merged. '
              'Review the content below, then mark it as resolved.',
              kind: AppMessageKind.success,
            ),
          ),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: AppInsetBox(
                padding: EdgeInsets.zero,
                child: _monoBox(
                  context,
                  merge.original.split('\n'),
                  maxLines: 400,
                  empty: '(empty file)',
                ),
              ),
            ),
          ),
        ],
      );
    } else {
      body = _buildBlocks(context, merge);
    }

    final unresolved = merge.resolutions.length - merge.resolvedCount;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _header(
          context,
          path,
          info,
          trailing: [
            _wholeFileMenu(path, info),
            const SizedBox(width: 6),
            OutlinedButton.icon(
              icon: const Icon(Icons.open_in_new, size: 15),
              label: const Text('External Tool'),
              onPressed: _working ? null : () => _runExternalTool(path),
            ),
            IconButton(
              tooltip: 'Configure external merge tool',
              icon: const Icon(Icons.tune, size: 16),
              onPressed: () => showMergeToolDialog(context, _controller),
            ),
            IconButton(
              tooltip: 'Edit in a new tab (closes the resolver)',
              icon: const Icon(Icons.edit_note, size: 18),
              onPressed: () => _openInEditor(path),
            ),
          ],
        ),
        if (merge.hasBlocks)
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 0, 14, 6),
            child: toolbar,
          ),
        const Divider(height: 1),
        Expanded(child: body),
        const Divider(height: 1),
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 8, 14, 8),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  merge.hasBlocks
                      ? (unresolved == 0
                            ? 'All blocks decided — save & stage to mark resolved.'
                            : '$unresolved block${unresolved == 1 ? '' : 's'} '
                                  'left. Unresolved blocks keep their markers '
                                  'if you only save.')
                      : '',
                  style: TextStyle(
                    fontSize: 11.5,
                    color: theme.colorScheme.onSurface.withValues(alpha: 0.65),
                  ),
                ),
              ),
              if (merge.hasBlocks)
                OutlinedButton(
                  onPressed: _working || !merge.changed
                      ? null
                      : () => _saveMerge(path, markResolved: false),
                  child: const Text('Save Without Staging'),
                ),
              const SizedBox(width: 8),
              if (merge.hasBlocks)
                Tooltip(
                  message: merge.allResolved
                      ? 'Write the merged file and run git add (Ctrl+S)'
                      : 'Decide every block first',
                  child: FilledButton.icon(
                    key: const Key('conflict_save_resolve'),
                    icon: const Icon(Icons.check, size: 16),
                    label: const Text('Save & Mark Resolved'),
                    onPressed: _working || !merge.allResolved
                        ? null
                        : () => _saveMerge(path, markResolved: true),
                  ),
                )
              else
                FilledButton.icon(
                  key: const Key('conflict_mark_resolved'),
                  icon: const Icon(Icons.check, size: 16),
                  label: const Text('Mark as Resolved'),
                  onPressed: _working
                      ? null
                      : () =>
                            _markResolvedAsIs(path, hasMarkers: merge.malformed),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _centeredNote(
    BuildContext context,
    AppMessageKind kind,
    String message,
  ) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560),
        child: AppInlineMessage(message, kind: kind),
      ),
    ),
  );

  Widget _buildBlocks(BuildContext context, _TextMerge merge) {
    final doc = merge.doc!;
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 24),
      itemCount: doc.segments.length,
      itemBuilder: (context, i) {
        final s = doc.segments[i];
        if (s is CommonSegment) {
          return _buildCommon(context, merge, i, s);
        }
        final hunk = s as ConflictHunk;
        return Padding(
          key: merge.keys[hunk.index],
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: _buildHunk(context, merge, hunk),
        );
      },
    );
  }

  Widget _buildCommon(
    BuildContext context,
    _TextMerge merge,
    int segmentIndex,
    CommonSegment s,
  ) {
    final theme = Theme.of(context);
    final lines = displayLines(s.lines);
    const keep = 3;
    final collapsible =
        lines.length > keep * 2 + 2 &&
        !merge.expandedSegments.contains(segmentIndex);
    final style = AppTheme.monoStyle(
      fontSize: 12,
      color: theme.colorScheme.onSurface.withValues(alpha: 0.6),
    );
    if (!collapsible) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 9),
        child: Text(lines.join('\n'), style: style),
      );
    }
    final first = segmentIndex == 0;
    final last = segmentIndex == merge.doc!.segments.length - 1;
    final head = first ? const <String>[] : lines.take(keep).toList();
    final tail = last ? const <String>[] : lines.skip(lines.length - keep);
    final hidden = lines.length - head.length - tail.length;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 9),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (head.isNotEmpty) Text(head.join('\n'), style: style),
          InkWell(
            onTap: () =>
                setState(() => merge.expandedSegments.add(segmentIndex)),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Text(
                '⋯ $hidden unchanged line${hidden == 1 ? '' : 's'} (click to '
                'show)',
                style: TextStyle(
                  fontSize: 11.5,
                  color: theme.colorScheme.primary,
                ),
              ),
            ),
          ),
          if (tail.isNotEmpty) Text(tail.join('\n'), style: style),
        ],
      ),
    );
  }

  Widget _buildHunk(
    BuildContext context,
    _TextMerge merge,
    ConflictHunk hunk,
  ) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final r = merge.resolutions[hunk.index];
    final isCurrent = merge.current == hunk.index;
    final warn = AppInlineMessage.colorFor(AppMessageKind.warning, theme);
    final ok = AppInlineMessage.colorFor(AppMessageKind.success, theme);
    final accent = r.isResolved ? ok : warn;
    // Semantic diff tint: ours = modified blue (per D1), theirs = purple.
    final oursColor = dark ? const Color(0x2658A6FF) : const Color(0x1F0969DA);
    final theirsColor = dark
        ? const Color(0x26BC8CFF)
        : const Color(0x1F8250DF);
    final baseColor = theme.colorScheme.onSurface.withValues(alpha: 0.05);

    String? hint;
    if (!r.isResolved) {
      if (hunk.sidesIdentical) {
        hint = 'Both sides made the same change';
      } else if (hunk.onlyTheirsChanged) {
        hint = 'Only the incoming side changed this block';
      } else if (hunk.onlyMineChanged) {
        hint = 'Only your side changed this block';
      }
    }

    final title = Row(
      children: [
        Icon(
          r.isResolved ? Icons.check_circle : Icons.error_outline,
          size: 15,
          color: accent,
        ),
        const SizedBox(width: 6),
        Text(
          'Conflict ${hunk.index + 1}',
          style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
        ),
        if (r.isResolved) ...[
          const SizedBox(width: 8),
          Text(
            '— ${r.choice == HunkChoice.mine ? 'Ours' : r.choice.label}',
            style: TextStyle(fontSize: 12, color: ok),
          ),
        ],
        if (hint != null) ...[
          const SizedBox(width: 10),
          Flexible(
            child: Text(
              hint,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11.5,
                fontStyle: FontStyle.italic,
                color: theme.colorScheme.onSurface.withValues(alpha: 0.65),
              ),
            ),
          ),
        ],
        const Spacer(),
        if (r.isResolved && merge.editing != hunk.index) ...[
          TextButton(
            onPressed: () => _startEdit(merge, hunk.index),
            child: const Text('Edit'),
          ),
          TextButton(
            onPressed: () =>
                _choose(merge, hunk.index, HunkResolution.unresolved),
            child: const Text('Undo'),
          ),
        ],
      ],
    );

    Widget content;
    if (merge.editing == hunk.index) {
      content = Padding(
        padding: const EdgeInsets.all(8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              controller: _editCtrl,
              autofocus: true,
              maxLines: null,
              minLines: 3,
              style: AppTheme.monoStyle(fontSize: 12),
              decoration: const InputDecoration(
                isDense: true,
                hintText: 'Merged text for this block',
              ),
            ),
            const SizedBox(height: 6),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(
                  onPressed: () => setState(() => merge.editing = null),
                  child: const Text('Cancel'),
                ),
                const SizedBox(width: 6),
                FilledButton(
                  onPressed: () {
                    final text = _editCtrl.text;
                    _choose(
                      merge,
                      hunk.index,
                      HunkResolution(
                        HunkChoice.custom,
                        customLines: text.isEmpty ? const [] : text.split('\n'),
                      ),
                    );
                  },
                  child: const Text('Use This Text'),
                ),
              ],
            ),
          ],
        ),
      );
    } else if (r.isResolved) {
      content = _monoBox(
        context,
        displayLines(hunk.linesFor(r, cr: '')),
        background: ok.withValues(alpha: 0.08),
        empty: '(block removed)',
      );
    } else {
      Widget side(
        String label,
        String btnLabel,
        List<String> raw,
        Color bg,
        HunkChoice c,
      ) => Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              color: bg,
              padding: const EdgeInsets.fromLTRB(8, 4, 4, 4),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      label,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: () =>
                        _choose(merge, hunk.index, HunkResolution(c)),
                    child: Text(btnLabel),
                  ),
                ],
              ),
            ),
            _monoBox(context, displayLines(raw), background: bg),
          ],
        ),
      );
      content = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                side(
                  hunk.mineLabel.isEmpty ? 'Ours (HEAD)' : 'Ours (${hunk.mineLabel})',
                  'Use Ours',
                  hunk.mine,
                  oursColor,
                  HunkChoice.mine,
                ),
                VerticalDivider(width: 1, color: theme.dividerColor),
                side(
                  hunk.theirsLabel.isEmpty
                      ? 'Theirs (incoming)'
                      : 'Theirs (${hunk.theirsLabel})',
                  'Use Theirs',
                  hunk.theirs,
                  theirsColor,
                  HunkChoice.theirs,
                ),
              ],
            ),
          ),
          if (hunk.base != null)
            ExpansionTile(
              dense: true,
              tilePadding: const EdgeInsets.symmetric(horizontal: 8),
              childrenPadding: EdgeInsets.zero,
              title: const Text(
                'Base (common ancestor)',
                style: TextStyle(fontSize: 11.5),
              ),
              children: [
                _monoBox(
                  context,
                  displayLines(hunk.base!),
                  background: baseColor,
                ),
              ],
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 4, 8, 6),
            child: Wrap(
              spacing: 6,
              runSpacing: 4,
              children: [
                OutlinedButton(
                  onPressed: () => _choose(
                    merge,
                    hunk.index,
                    const HunkResolution(HunkChoice.mineThenTheirs),
                  ),
                  child: const Text('Ours, then theirs'),
                ),
                OutlinedButton(
                  onPressed: () => _choose(
                    merge,
                    hunk.index,
                    const HunkResolution(HunkChoice.theirsThenMine),
                  ),
                  child: const Text('Theirs, then ours'),
                ),
                if (hunk.base != null)
                  OutlinedButton(
                    onPressed: () => _choose(
                      merge,
                      hunk.index,
                      const HunkResolution(HunkChoice.base),
                    ),
                    child: const Text('Base'),
                  ),
                OutlinedButton(
                  onPressed: () => _choose(
                    merge,
                    hunk.index,
                    const HunkResolution(HunkChoice.none),
                  ),
                  child: const Text('Neither'),
                ),
                OutlinedButton.icon(
                  icon: const Icon(Icons.edit, size: 14),
                  label: const Text('Edit…'),
                  onPressed: () => _startEdit(merge, hunk.index),
                ),
              ],
            ),
          ),
        ],
      );
    }

    return GestureDetector(
      onTap: () => setState(() => merge.current = hunk.index),
      child: Container(
        decoration: BoxDecoration(
          border: Border.all(
            color: accent.withValues(alpha: isCurrent ? 0.9 : 0.4),
            width: isCurrent ? 1.6 : 1,
          ),
          borderRadius: BorderRadius.circular(AppRadii.control),
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              color: accent.withValues(alpha: 0.08),
              padding: const EdgeInsets.fromLTRB(10, 2, 4, 2),
              child: title,
            ),
            content,
          ],
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------
  // Binary conflicts
  // ---------------------------------------------------------------------

  Widget _buildBinary(
    BuildContext context,
    String path,
    GitConflictInfo? info,
  ) {
    final full = _fullPath(path);
    final cards = [
      (
        'Ours (current branch)',
        info?.hasOurs == true ? 'Stage :2: available' : 'Missing in :2:',
        GitConflictAccept.ours,
        'Use Ours',
      ),
      (
        'Theirs (incoming)',
        info?.hasTheirs == true ? 'Stage :3: available' : 'Missing in :3:',
        GitConflictAccept.theirs,
        'Use Theirs',
      ),
      if (info?.hasBase == true)
        (
          'Base (common ancestor)',
          'Stage :1: available',
          GitConflictAccept.base,
          'Use Base',
        ),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _header(
          context,
          path,
          info,
          trailing: [
            OutlinedButton.icon(
              icon: const Icon(Icons.folder_open, size: 15),
              label: const Text('Show in Folder'),
              onPressed: () => DesktopUtils.revealInFileManager(full),
            ),
          ],
        ),
        const Divider(height: 1),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.all(14),
            children: [
              const AppInlineMessage(
                'This file cannot be merged line by line (binary or too large). '
                'Choose which complete version to keep.',
                kind: AppMessageKind.info,
              ),
              const SizedBox(height: 12),
              for (final (label, detail, accept, button) in cards)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: AppSettingsRow(
                    title: label,
                    subtitle: detail,
                    trailing: OutlinedButton(
                      onPressed: _working ? null : () => _accept(path, accept),
                      child: Text(button),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  // ---------------------------------------------------------------------
  // Structural (add/delete) conflicts
  // ---------------------------------------------------------------------

  Widget _buildStructural(
    BuildContext context,
    String path,
    GitConflictInfo? info,
    GitConflictKind kind,
  ) {
    final exists = File(_fullPath(path)).existsSync();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _header(context, path, info),
        const Divider(height: 1),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.all(14),
            children: [
              AppInlineMessage(
                '${kind.label}: ${kind.description}',
                kind: AppMessageKind.warning,
              ),
              const SizedBox(height: 12),
              AppInsetBox(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      'On disk: ${exists ? 'present' : 'absent'}',
                      style: const TextStyle(fontSize: 12),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Stages: base=${info?.hasBase == true ? 'yes' : 'no'}, '
                      'ours=${info?.hasOurs == true ? 'yes' : 'no'}, '
                      'theirs=${info?.hasTheirs == true ? 'yes' : 'no'}',
                      style: AppTheme.monoStyle(fontSize: 11.5),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              AppSettingsGroup(
                title: 'Choose an outcome',
                children: [
                  if (kind != GitConflictKind.bothDeleted) ...[
                    AppSettingsRow(
                      title: kind.oursLabel,
                      subtitle: 'Resolves using our branch state (`--ours`).',
                      trailing: FilledButton(
                        key: const Key('conflict_keep_ours'),
                        onPressed: _working
                            ? null
                            : () => _accept(path, GitConflictAccept.ours),
                        child: Text(kind.oursLabel),
                      ),
                    ),
                    AppSettingsRow(
                      title: kind.theirsLabel,
                      subtitle: 'Resolves using the incoming state (`--theirs`).',
                      trailing: AppDestructiveButton(
                        label: kind.theirsLabel,
                        onPressed: _working
                            ? null
                            : () => _accept(path, GitConflictAccept.theirs),
                      ),
                    ),
                  ],
                  AppSettingsRow(
                    title: 'Mark resolved as currently on disk',
                    subtitle: exists
                        ? 'Stages the file as-is (`git add`).'
                        : 'Stages the deletion (`git rm`).',
                    trailing: OutlinedButton(
                      key: const Key('conflict_mark_resolved'),
                      onPressed: _working ? null : () => _markResolvedAsIs(path),
                      child: const Text('Mark Resolved'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}
