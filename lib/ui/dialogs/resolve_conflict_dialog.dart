import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:smart_vcs_kit/smart_vcs_kit.dart';

import '../../models/conflict_models.dart';
import '../../models/git_models.dart';

/// What the quick resolve dialog decided.
typedef ResolveDialogResult = ({GitConflictAccept? accept, bool openResolver});

/// Marks one or many Git-conflicted items resolved with a single choice.
/// Warns when files marked resolved as-is still contain conflict markers.
class ResolveConflictDialog extends StatefulWidget {
  const ResolveConflictDialog({
    super.key,
    required this.repoRoot,
    required this.entries,
    this.info = const {},
  });

  final String repoRoot;
  final List<GitFileStatus> entries;
  final Map<String, GitConflictInfo> info;

  static Future<ResolveDialogResult?> show(
    BuildContext context, {
    required String repoRoot,
    required List<GitFileStatus> entries,
    Map<String, GitConflictInfo> info = const {},
  }) {
    return showDialog<ResolveDialogResult>(
      context: context,
      builder: (_) => ResolveConflictDialog(
        repoRoot: repoRoot,
        entries: entries,
        info: info,
      ),
    );
  }

  @override
  State<ResolveConflictDialog> createState() => _ResolveConflictDialogState();
}

class _ResolveConflictDialogState extends State<ResolveConflictDialog> {
  late final List<({GitConflictKind kind, bool hasBase})> _items = [
    for (final e in widget.entries)
      (
        kind: widget.info[e.path]?.kind ?? conflictKindOf(e),
        hasBase: widget.info[e.path]?.hasBase ?? !conflictKindOf(e).isStructural,
      ),
  ];
  late final List<GitConflictAccept> _applicable =
      applicableGitAccepts(_items);

  late final List<String> _withMarkers = [
    for (final e in widget.entries)
      if (!conflictKindOf(e).isStructural &&
          _hasMarkers(p.join(widget.repoRoot, e.path)))
        e.path,
  ];

  late GitConflictAccept _accept = GitConflictAccept.working;

  static bool _hasMarkers(String fullPath) {
    try {
      final f = File(fullPath);
      if (!f.existsSync() || f.lengthSync() > 4 * 1024 * 1024) return false;
      return ConflictDocument.hasMarkers(
        decodeConflictText(f.readAsBytesSync()).$1,
      );
    } on FileSystemException {
      return false;
    }
  }

  String? _whyNot(GitConflictAccept a) {
    for (final i in _items) {
      if (!a.appliesTo(i.kind, hasBase: i.hasBase)) {
        if (a == GitConflictAccept.base) {
          return 'Not available when no common ancestor exists';
        }
        return 'Not available for both-deleted conflicts';
      }
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final n = widget.entries.length;
    final summary = GitConflictSummary.fromFiles(widget.entries);
    final breakdown = [
      if (summary.content > 0) '${summary.content} content',
      if (summary.structural > 0) '${summary.structural} add/delete',
    ].join(', ');

    return AppDialog(
      title: n == 1 ? 'Mark Conflict Resolved' : 'Mark $n Conflicts Resolved',
      subtitle: n == 1
          ? '${widget.entries.single.path} ($breakdown)'
          : 'Conflicts: $breakdown',
      icon: Icons.call_merge,
      width: 600,
      footerLeading: TextButton.icon(
        icon: const Icon(Icons.handyman_outlined, size: 16),
        label: const Text('Open Resolver…'),
        onPressed: () => Navigator.pop<ResolveDialogResult>(context, (
          accept: null,
          openResolver: true,
        )),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        _accept.discardsChanges
            ? AppDestructiveButton(
                label: 'Resolve',
                onPressed: () => Navigator.pop<ResolveDialogResult>(context, (
                  accept: _accept,
                  openResolver: false,
                )),
              )
            : FilledButton(
                onPressed: () => Navigator.pop<ResolveDialogResult>(context, (
                  accept: _accept,
                  openResolver: false,
                )),
                child: const Text('Resolve'),
              ),
      ],
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppSettingsGroup(
            children: [
              for (final a in GitConflictAccept.values)
                AppRadioRow(
                  title: _items.length == 1
                      ? a.labelFor(_items.single.kind)
                      : a.label,
                  subtitle: _applicable.contains(a)
                      ? (_items.length == 1
                            ? a.descriptionFor(_items.single.kind)
                            : a.description)
                      : '${_items.length == 1 ? a.descriptionFor(_items.single.kind) : a.description} — ${_whyNot(a)}',
                  selected: _accept == a,
                  onSelected: _applicable.contains(a)
                      ? () => setState(() => _accept = a)
                      : null,
                ),
            ],
          ),
          if (_accept == GitConflictAccept.working &&
              _withMarkers.isNotEmpty) ...[
            const SizedBox(height: 10),
            AppInlineMessage(
              '${_withMarkers.length == 1 ? '"${_withMarkers.single}" still contains' : '${_withMarkers.length} files still contain'} '
              'conflict markers (<<<<<<< ======= >>>>>>>). Marking them '
              'resolved keeps those markers in the file.',
              kind: AppMessageKind.warning,
            ),
          ],
          if (_accept.discardsChanges) ...[
            const SizedBox(height: 10),
            AppInlineMessage(
              _accept == GitConflictAccept.ours
                  ? 'Incoming changes in these files will be discarded.'
                  : _accept == GitConflictAccept.theirs
                  ? 'Your local changes in these files will be discarded.'
                  : 'Both local and incoming changes will be replaced by the '
                        'common ancestor.',
              kind: AppMessageKind.warning,
            ),
          ],
        ],
      ),
    );
  }
}
