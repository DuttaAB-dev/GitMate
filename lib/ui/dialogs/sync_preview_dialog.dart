import 'package:material_ui/material_ui.dart';
import 'package:smart_vcs_kit/smart_vcs_kit.dart';

import '../../services/git_service.dart';
import '../../services/git_service_advanced.dart';

/// User choice returned by [showPushPreviewDialog].
enum PushPreviewAction { cancel, push, pullFirst }

/// User choice returned by [showPullPreviewDialog].
enum PullPreviewAction { cancel, pull, stashAndPull }

/// Result returned by [showPushPreviewDialog] or [showPullPreviewDialog].
class SyncPreviewResult<A> {
  const SyncPreviewResult({
    required this.action,
    this.dontAskAgain = false,
  });

  final A action;
  final bool dontAskAgain;
}

/// Shows the push confirmation & preview dialog.
Future<SyncPreviewResult<PushPreviewAction>> showPushPreviewDialog(
  BuildContext context, {
  required PushPreview preview,
}) async {
  final res = await showDialog<SyncPreviewResult<PushPreviewAction>>(
    context: context,
    barrierDismissible: true,
    builder: (ctx) => _PushPreviewDialog(preview: preview),
  );
  return res ?? const SyncPreviewResult(action: PushPreviewAction.cancel);
}

/// Shows the pull confirmation & preview dialog.
Future<SyncPreviewResult<PullPreviewAction>> showPullPreviewDialog(
  BuildContext context, {
  required PullPreview preview,
}) async {
  final res = await showDialog<SyncPreviewResult<PullPreviewAction>>(
    context: context,
    barrierDismissible: true,
    builder: (ctx) => _PullPreviewDialog(preview: preview),
  );
  return res ?? const SyncPreviewResult(action: PullPreviewAction.cancel);
}

class _PushPreviewDialog extends StatefulWidget {
  const _PushPreviewDialog({required this.preview});

  final PushPreview preview;

  @override
  State<_PushPreviewDialog> createState() => _PushPreviewDialogState();
}

class _PushPreviewDialogState extends State<_PushPreviewDialog> {
  bool _dontAskAgain = false;

  @override
  Widget build(BuildContext context) {
    final p = widget.preview;
    final theme = Theme.of(context);
    final errorColor = theme.colorScheme.error;
    final warnColor = theme.colorScheme.tertiary;

    final title = p.forceWithLease
        ? 'Force Push Preview'
        : 'Push Preview';
    final subtitle = p.willSetUpstream
        ? '${p.localBranch} → ${p.remote}/${p.remoteBranch} (will set upstream)'
        : '${p.localBranch} → ${p.remote}/${p.remoteBranch}';

    return AppDialog(
      title: title,
      subtitle: subtitle,
      icon: Icons.upload_outlined,
      width: 560,
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(
            SyncPreviewResult(
              action: PushPreviewAction.cancel,
              dontAskAgain: _dontAskAgain,
            ),
          ),
          child: const Text('Cancel'),
        ),
        if (p.hasRemoteAhead && !p.forceWithLease)
          OutlinedButton(
            onPressed: () => Navigator.of(context).pop(
              SyncPreviewResult(
                action: PushPreviewAction.pullFirst,
                dontAskAgain: _dontAskAgain,
              ),
            ),
            child: const Text('Pull first'),
          ),
        FilledButton(
          style: p.forceWithLease
              ? FilledButton.styleFrom(backgroundColor: errorColor)
              : null,
          onPressed: p.isNothingToPush
              ? null
              : () => Navigator.of(context).pop(
                  SyncPreviewResult(
                    action: PushPreviewAction.push,
                    dontAskAgain: _dontAskAgain,
                  ),
                ),
          child: Text(p.forceWithLease ? 'Force Push with Lease' : 'Push'),
        ),
      ],
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (p.willSetUpstream)
            _Banner(
              color: theme.colorScheme.primary,
              icon: Icons.link_outlined,
              text:
                  'No upstream is configured. Pushing will set upstream to ${p.remote}/${p.remoteBranch}.',
            ),
          if (p.hasRemoteAhead && !p.forceWithLease) ...[
            if (p.willSetUpstream) const SizedBox(height: 8),
            _Banner(
              color: warnColor,
              icon: Icons.warning_amber_rounded,
              text:
                  'Remote has ${p.remoteAheadCommits.length} commit(s) you do not have. Push will be rejected — pull first.',
            ),
          ],
          if (p.hasRemoteAhead && p.forceWithLease) ...[
            if (p.willSetUpstream) const SizedBox(height: 8),
            _Banner(
              color: errorColor,
              icon: Icons.dangerous_outlined,
              text:
                  '${p.remoteAheadCommits.length} remote commit(s) will be OVERWRITTEN:',
            ),
            const SizedBox(height: 6),
            _CommitList(
              commits: p.remoteAheadCommits,
              highlightColor: errorColor,
            ),
            const SizedBox(height: 10),
          ],
          if (p.isNothingToPush)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 20),
              child: Text(
                'Nothing to push.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 13,
                  color: theme.textTheme.bodySmall?.color,
                ),
              ),
            )
          else ...[
            if (p.outgoingCommits.isNotEmpty) ...[
              const SizedBox(height: 8),
              _SectionTitle(
                'Outgoing commits (${p.outgoingCommits.length})',
              ),
              const SizedBox(height: 4),
              _CommitList(commits: p.outgoingCommits),
            ],
            if (p.outgoingFiles.isNotEmpty) ...[
              const SizedBox(height: 10),
              _SectionTitle('Files changed (${p.outgoingFiles.length})'),
              const SizedBox(height: 4),
              _FileList(files: p.outgoingFiles),
            ],
          ],
          const SizedBox(height: 10),
          _DontAskAgainRow(
            value: _dontAskAgain,
            onChanged: (v) => setState(() => _dontAskAgain = v),
          ),
        ],
      ),
    );
  }
}

class _PullPreviewDialog extends StatefulWidget {
  const _PullPreviewDialog({required this.preview});

  final PullPreview preview;

  @override
  State<_PullPreviewDialog> createState() => _PullPreviewDialogState();
}

class _PullPreviewDialogState extends State<_PullPreviewDialog> {
  bool _dontAskAgain = false;

  String _modeLabel(PullMode mode) => switch (mode) {
    PullMode.merge => 'Merge',
    PullMode.rebase => 'Rebase',
    PullMode.ffOnly => 'Fast-forward only',
  };

  @override
  Widget build(BuildContext context) {
    final p = widget.preview;
    final theme = Theme.of(context);
    final errorColor = theme.colorScheme.error;
    final warnColor = theme.colorScheme.tertiary;

    return AppDialog(
      title: 'Pull Preview',
      subtitle:
          '${p.remote}/${p.remoteBranch} → ${p.localBranch}  •  Mode: ${_modeLabel(p.pullMode)}',
      icon: Icons.download_outlined,
      width: 560,
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(
            SyncPreviewResult(
              action: PullPreviewAction.cancel,
              dontAskAgain: _dontAskAgain,
            ),
          ),
          child: const Text('Cancel'),
        ),
        if (p.hasOverlappingLocalChanges)
          OutlinedButton(
            onPressed: () => Navigator.of(context).pop(
              SyncPreviewResult(
                action: PullPreviewAction.stashAndPull,
                dontAskAgain: _dontAskAgain,
              ),
            ),
            child: const Text('Stash & Pull'),
          ),
        FilledButton(
          onPressed: p.isUpToDate
              ? null
              : () => Navigator.of(context).pop(
                  SyncPreviewResult(
                    action: PullPreviewAction.pull,
                    dontAskAgain: _dontAskAgain,
                  ),
                ),
          child: const Text('Pull'),
        ),
      ],
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (p.ffOnlyWillFail)
            _Banner(
              color: errorColor,
              icon: Icons.call_split,
              text:
                  'Branches have diverged. Fast-forward only pull will fail.',
            )
          else if (p.diverged)
            _Banner(
              color: warnColor,
              icon: Icons.call_split,
              text:
                  'Branches have diverged. Pull will ${_modeLabel(p.pullMode).toLowerCase()} incoming changes.',
            ),
          if (p.hasPredictedConflicts) ...[
            if (p.diverged) const SizedBox(height: 8),
            _Banner(
              color: errorColor,
              icon: Icons.warning_amber_rounded,
              text:
                  'Predicted conflicts (${p.predictedConflicts.length}): ${p.predictedConflicts.join(', ')}',
            ),
          ],
          if (p.hasOverlappingLocalChanges) ...[
            const SizedBox(height: 8),
            _Banner(
              color: warnColor,
              icon: Icons.edit_note,
              text:
                  'Uncommitted local changes overlap incoming files (${p.overlappingLocalChanges.join(', ')}). Pull would abort — use Stash & Pull.',
            ),
          ],
          if (p.isUpToDate)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 20),
              child: Text(
                'Already up to date.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 13,
                  color: theme.textTheme.bodySmall?.color,
                ),
              ),
            )
          else ...[
            const SizedBox(height: 8),
            _SectionTitle('Incoming commits (${p.incomingCommits.length})'),
            const SizedBox(height: 4),
            _CommitList(commits: p.incomingCommits),
            if (p.incomingFiles.isNotEmpty) ...[
              const SizedBox(height: 10),
              _SectionTitle('Incoming files (${p.incomingFiles.length})'),
              const SizedBox(height: 4),
              _FileList(files: p.incomingFiles),
            ],
          ],
          const SizedBox(height: 10),
          _DontAskAgainRow(
            value: _dontAskAgain,
            onChanged: (v) => setState(() => _dontAskAgain = v),
          ),
        ],
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
    );
  }
}

class _Banner extends StatelessWidget {
  const _Banner({
    required this.color,
    required this.icon,
    required this.text,
  });

  final Color color;
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: color.withValues(alpha: 0.45)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 16, color: color),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: TextStyle(fontSize: 12, color: color),
            ),
          ),
        ],
      ),
    );
  }
}

class _CommitList extends StatelessWidget {
  const _CommitList({
    required this.commits,
    this.highlightColor,
  });

  final List<SyncCommit> commits;
  final Color? highlightColor;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      constraints: const BoxConstraints(maxHeight: 140),
      decoration: BoxDecoration(
        border: Border.all(color: theme.dividerColor),
        borderRadius: BorderRadius.circular(6),
      ),
      child: ListView.builder(
        shrinkWrap: true,
        itemCount: commits.length,
        itemBuilder: (ctx, i) {
          final c = commits[i];
          return Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            child: Row(
              children: [
                Text(
                  c.shortHash,
                  style: AppTheme.monoStyle(
                    fontSize: 11,
                    color: highlightColor ?? theme.colorScheme.primary,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    c.subject,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      color: highlightColor,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  c.author,
                  style: TextStyle(
                    fontSize: 11,
                    color: theme.textTheme.bodySmall?.color,
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _FileList extends StatelessWidget {
  const _FileList({required this.files});
  final List<SyncFileChange> files;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      constraints: const BoxConstraints(maxHeight: 120),
      decoration: BoxDecoration(
        border: Border.all(color: theme.dividerColor),
        borderRadius: BorderRadius.circular(6),
      ),
      child: ListView.builder(
        shrinkWrap: true,
        itemCount: files.length,
        itemBuilder: (ctx, i) {
          final f = files[i];
          return Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            child: Row(
              children: [
                SizedBox(
                  width: 20,
                  child: Text(
                    f.status,
                    style: AppTheme.monoStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: theme.colorScheme.primary,
                    ),
                  ),
                ),
                Expanded(
                  child: Text(
                    f.path,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTheme.monoStyle(fontSize: 11.5),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _DontAskAgainRow extends StatelessWidget {
  const _DontAskAgainRow({
    required this.value,
    required this.onChanged,
  });

  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: () => onChanged(!value),
      borderRadius: BorderRadius.circular(4),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Checkbox(
            value: value,
            onChanged: (v) => onChanged(v ?? false),
            visualDensity: VisualDensity.compact,
          ),
          const Text("Don't ask again", style: TextStyle(fontSize: 12)),
        ],
      ),
    );
  }
}
