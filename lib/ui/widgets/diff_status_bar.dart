import 'package:material_ui/material_ui.dart';
import 'package:smart_vcs_kit/smart_vcs_kit.dart';

import '../layout/dock_layout.dart';

/// Status bar of a full-size diff (expanded diff or diff tab): what is being
/// compared on the left, its size and position on the right.
class DiffStatusBar extends StatelessWidget {
  const DiffStatusBar({
    super.key,
    required this.subject,
    required this.files,
    this.source,
    this.newFileText,
    this.fileIndex,
    this.fileCount,
    this.loading = false,
  });

  /// File path, or a description of the diffed revision.
  final String subject;
  final List<DiffFile> files;

  /// Which sides are compared, e.g. "Staged".
  final String? source;

  /// Content of an untracked file, which has no hunks of its own.
  final String? newFileText;

  /// 1-based position of the file in the list being stepped through.
  final int? fileIndex;
  final int? fileCount;
  final bool loading;

  static String _count(int n, String noun) => '$n $noun${n == 1 ? '' : 's'}';

  String _summary() {
    if (loading) return 'Loading…';
    if (files.isEmpty) {
      return newFileText == null ? 'No text changes' : 'New file';
    }
    final s = SbsLayout.stats(files);
    final hunks = files.fold<int>(0, (n, f) => n + f.hunks.length);
    return [
      if (files.length > 1) _count(files.length, 'file'),
      if (hunks == 0 && files.any((f) => f.isBinary))
        'Binary'
      else
        _count(hunks, 'hunk'),
      '${s.added} added, ${s.removed} removed, ${s.modified} modified',
    ].join('  ·  ');
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final style = TextStyle(
      fontSize: 11,
      color: theme.textTheme.bodySmall?.color?.withValues(alpha: 0.75),
    );
    return DockStatusBar(
      key: const Key('diff_status_bar'),
      info: Row(
        children: [
          Icon(
            Icons.difference_outlined,
            size: 13,
            color: theme.colorScheme.primary,
          ),
          const SizedBox(width: 5),
          // The path gives way first; the summary keeps the right edge.
          Expanded(
            child: Row(
              children: [
                Flexible(
                  child: Text(
                    subject,
                    overflow: TextOverflow.ellipsis,
                    style: AppTheme.monoStyle(fontSize: 11),
                  ),
                ),
                if (source != null) ...[
                  const SizedBox(width: 12),
                  Text(source!, style: style),
                ],
              ],
            ),
          ),
          const SizedBox(width: 12),
          Text(_summary(), style: style),
          if (fileIndex != null && fileCount != null) ...[
            const SizedBox(width: 14),
            Text('File $fileIndex of $fileCount', style: style),
          ],
        ],
      ),
    );
  }
}
