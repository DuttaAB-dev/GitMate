import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:smart_vcs_kit/smart_vcs_kit.dart';

import '../../models/conflict_models.dart';
import '../../models/git_models.dart';
import '../../state/git_controller.dart';

/// Strip above the file status table while a Git operation (merge, rebase,
/// cherry-pick, revert, am, bisect) is in progress or conflicts remain.
class OperationBanner extends StatefulWidget {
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
    this.bisectHint,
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
  final String? bisectHint;

  @override
  State<OperationBanner> createState() => _OperationBannerState();
}

class _OperationBannerState extends State<OperationBanner> {
  String? _rebaseOnto;
  String? _lastRebaseKey;

  @override
  void initState() {
    super.initState();
    _maybeLoadRebaseOnto();
  }

  @override
  void didUpdateWidget(covariant OperationBanner oldWidget) {
    super.didUpdateWidget(oldWidget);
    _maybeLoadRebaseOnto();
  }

  Future<void> _maybeLoadRebaseOnto() async {
    final op = widget.tab.operationState;
    if (op.kind != RepoOperationKind.rebasing) {
      if (_rebaseOnto != null || _lastRebaseKey != null) {
        _lastRebaseKey = null;
        _rebaseOnto = null;
      }
      return;
    }
    final key = '${widget.tab.repoRoot}:${op.currentStep}:${op.totalSteps}';
    if (key == _lastRebaseKey) return;
    _lastRebaseKey = key;

    final root = widget.tab.repoRoot;
    String? rawOnto;
    for (final dir in const ['rebase-merge', 'rebase-apply']) {
      final f = File('$root/.git/$dir/onto');
      if (await f.exists()) {
        final content = (await f.readAsString()).trim();
        if (content.isNotEmpty) {
          rawOnto = content;
          break;
        }
      }
    }
    if (rawOnto == null || !mounted) return;

    String resolved = rawOnto.length >= 7 ? rawOnto.substring(0, 7) : rawOnto;
    try {
      final res = await widget.controller.gitService.runner.run(
        ['name-rev', '--name-only', rawOnto],
        workingDirectory: root,
        readOnly: true,
        allowedExitCodes: const {0, 1, 128},
      );
      if (res.exitCode == 0) {
        final name = res.stdout.trim();
        if (name.isNotEmpty && name != 'undefined') {
          resolved = name.replaceFirst(RegExp(r'~.*$'), '');
        }
      }
    } catch (_) {
      // Keep short SHA fallback.
    }
    if (mounted && _lastRebaseKey == key) {
      setState(() => _rebaseOnto = resolved);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tab = widget.tab;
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
    final baseHeadline = op.isInProgress
        ? op.label
        : '${conflicted.length} unresolved conflict${conflicted.length == 1 ? '' : 's'}';
    final headline = op.kind == RepoOperationKind.rebasing && _rebaseOnto != null
        ? '$baseHeadline onto $_rebaseOnto'
        : baseHeadline;

    final details = <String>[
      if (isBisect && widget.bisectHint != null && widget.bisectHint!.isNotEmpty)
        widget.bisectHint!,
      if (op.isInProgress && conflicted.isNotEmpty)
        '${conflicted.length} conflict${conflicted.length == 1 ? '' : 's'}',
      if (summary.content > 0 && summary.structural > 0)
        '${summary.content} content · ${summary.structural} add/delete',
      if (conflicted.isNotEmpty) 'resolve before continuing',
    ];

    final showingConflicts = tab.filter == GitStatusFilter.conflicted;
    final canSkip = op.kind == RepoOperationKind.rebasing ||
        op.kind == RepoOperationKind.cherryPicking ||
        op.kind == RepoOperationKind.reverting ||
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
            if (widget.onBisectGood != null)
              TextButton(
                onPressed: tab.isBusy ? null : widget.onBisectGood,
                child: const Text('Good'),
              ),
            if (widget.onBisectBad != null)
              TextButton(
                onPressed: tab.isBusy ? null : widget.onBisectBad,
                child: const Text('Bad'),
              ),
            if (widget.onBisectSkip != null)
              TextButton(
                onPressed: tab.isBusy ? null : widget.onBisectSkip,
                child: const Text('Skip'),
              ),
            if (widget.onBisectReset != null)
              OutlinedButton(
                onPressed: tab.isBusy ? null : widget.onBisectReset,
                child: const Text('Reset Bisect'),
              ),
          ] else ...[
            if (conflicted.isNotEmpty) ...[
              TextButton(
                key: const Key('operation_banner_filter'),
                onPressed: tab.isBusy
                    ? null
                    : () => widget.controller.setFilter(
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
                onPressed: tab.isBusy ? null : widget.onResolveAll,
              ),
            ],
            if (op.isInProgress) ...[
              const SizedBox(width: 4),
              OutlinedButton(
                onPressed: tab.isBusy ? null : widget.onContinue,
                child: const Text('Continue'),
              ),
              if (canSkip) ...[
                const SizedBox(width: 4),
                TextButton(
                  onPressed: tab.isBusy ? null : widget.onSkip,
                  child: const Text('Skip'),
                ),
              ],
              const SizedBox(width: 4),
              TextButton(
                onPressed: tab.isBusy ? null : widget.onAbort,
                child: const Text('Abort'),
              ),
            ],
          ],
        ],
      ),
    );
  }
}
