import 'package:material_ui/material_ui.dart';
import 'package:smart_vcs_kit/smart_vcs_kit.dart';

import '../../models/conflict_models.dart';
import '../../models/git_models.dart';
import '../../state/git_controller.dart';

/// Strip above the file status table while a Git operation (merge, rebase,
/// cherry-pick, revert, am, bisect) is in progress or conflicts remain.
class OperationBanner extends StatelessWidget {
  const OperationBanner({
    super.key,
    required this.controller,
    required this.tab,
    required this.onResolveAll,
    required this.onContinue,
    required this.onSkip,
    required this.onAbort,
    this.onBisectGood,
    this.onBisectBad,
    this.onBisectSkip,
    this.onBisectReset,
  });

  final GitController controller;
  final RepoTabState tab;
  final VoidCallback onResolveAll;
  final VoidCallback onContinue;
  final VoidCallback onSkip;
  final VoidCallback onAbort;
  final VoidCallback? onBisectGood;
  final VoidCallback? onBisectBad;
  final VoidCallback? onBisectSkip;
  final VoidCallback? onBisectReset;

  @override
  Widget build(BuildContext context) {
    final op = tab.operationState;
    final conflicted = tab.files.where((f) => f.isConflicted).toList();
    if (!op.isInProgress && conflicted.isEmpty) {
      return const SizedBox.shrink();
    }

    final theme = Theme.of(context);
    final isBisect = op.kind == RepoOperationKind.bisecting;
    final accent = isBisect
        ? theme.colorScheme.primary
        : AppInlineMessage.colorFor(AppMessageKind.warning, theme);

    final summary = GitConflictSummary.fromFiles(conflicted);
    final headline = op.isInProgress
        ? op.label
        : '${conflicted.length} unresolved conflict${conflicted.length == 1 ? '' : 's'}';

    final details = <String>[
      if (op.isInProgress && conflicted.isNotEmpty)
        '${conflicted.length} conflict${conflicted.length == 1 ? '' : 's'}',
      if (summary.content > 0 && summary.structural > 0)
        '${summary.content} content · ${summary.structural} add/delete',
      if (conflicted.isNotEmpty) 'resolve before continuing',
    ];

    final showingConflicts = tab.filter == GitStatusFilter.conflicted;
    final canSkip = op.kind == RepoOperationKind.rebasing ||
        op.kind == RepoOperationKind.cherryPicking ||
        op.kind == RepoOperationKind.applyingMailbox;

    return Container(
      key: const Key('operation_banner'),
      padding: const EdgeInsets.fromLTRB(10, 5, 8, 5),
      decoration: BoxDecoration(
        color: accent.withValues(alpha: 0.12),
        border: Border(
          bottom: BorderSide(color: accent.withValues(alpha: 0.35)),
        ),
      ),
      child: Row(
        children: [
          Icon(
            isBisect ? Icons.biotech_outlined : Icons.call_merge,
            size: 16,
            color: accent,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: headline,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  if (details.isNotEmpty)
                    TextSpan(
                      text: '  —  ${details.join(' · ')}',
                      style: TextStyle(
                        color: theme.colorScheme.onSurface.withValues(
                          alpha: 0.75,
                        ),
                      ),
                    ),
                ],
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 12),
            ),
          ),
          if (isBisect) ...[
            if (onBisectGood != null)
              TextButton(
                onPressed: tab.isBusy ? null : onBisectGood,
                child: const Text('Good'),
              ),
            if (onBisectBad != null)
              TextButton(
                onPressed: tab.isBusy ? null : onBisectBad,
                child: const Text('Bad'),
              ),
            if (onBisectSkip != null)
              TextButton(
                onPressed: tab.isBusy ? null : onBisectSkip,
                child: const Text('Skip'),
              ),
            if (onBisectReset != null)
              OutlinedButton(
                onPressed: tab.isBusy ? null : onBisectReset,
                child: const Text('Reset Bisect'),
              ),
          ] else ...[
            if (conflicted.isNotEmpty) ...[
              TextButton(
                key: const Key('operation_banner_filter'),
                onPressed: tab.isBusy
                    ? null
                    : () => controller.setFilter(
                        tab,
                        showingConflicts
                            ? GitStatusFilter.changes
                            : GitStatusFilter.conflicted,
                      ),
                child: Text(showingConflicts ? 'Show All' : 'Show Only'),
              ),
              const SizedBox(width: 4),
              FilledButton.icon(
                key: const Key('operation_banner_resolve'),
                icon: const Icon(Icons.handyman_outlined, size: 14),
                label: const Text('Resolve…'),
                onPressed: tab.isBusy ? null : onResolveAll,
              ),
            ],
            if (op.isInProgress) ...[
              const SizedBox(width: 4),
              if (op.kind != RepoOperationKind.merging)
                OutlinedButton(
                  onPressed: tab.isBusy ? null : onContinue,
                  child: const Text('Continue'),
                ),
              if (canSkip) ...[
                const SizedBox(width: 4),
                TextButton(
                  onPressed: tab.isBusy ? null : onSkip,
                  child: const Text('Skip'),
                ),
              ],
              const SizedBox(width: 4),
              TextButton(
                onPressed: tab.isBusy ? null : onAbort,
                child: const Text('Abort'),
              ),
            ],
          ],
        ],
      ),
    );
  }
}
