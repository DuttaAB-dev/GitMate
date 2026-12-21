import 'package:material_ui/material_ui.dart';
import 'package:smart_vcs_kit/smart_vcs_kit.dart';

import '../../hosting/hosting_provider.dart';
import '../../models/git_models.dart';
import '../../state/git_controller.dart';

/// Clickable branch chip showing the current branch and ahead/behind counts.
/// Opens a searchable quick switcher dialog with "Create new branch…".
class BranchChip extends StatelessWidget {
  const BranchChip({
    super.key,
    required this.controller,
    required this.tab,
  });

  final GitController controller;
  final RepoTabState tab;

  Future<void> _openQuickSwitcher(BuildContext context) async {
    await showDialog<void>(
      context: context,
      builder: (_) => _BranchQuickSwitcherDialog(
        controller: controller,
        tab: tab,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final branch = tab.branchStatus;
    final hasWarning = tab.autoFetchFailed || tab.offlineNotice != null;
    final warningTooltip = tab.offlineNotice ??
        'Last background fetch failed. Click Fetch to retry.';
    final label = '⎇ ${branch.displayBranch}'
        '${branch.ahead > 0 ? ' ↑${branch.ahead}' : ''}'
        '${branch.behind > 0 ? ' ↓${branch.behind}' : ''}';

    return HoverSurface(
      onTap: () => _openQuickSwitcher(context),
      borderRadius: BorderRadius.circular(AppRadii.control),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: theme.colorScheme.primary.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(AppRadii.control),
          border: Border.all(
            color: theme.colorScheme.primary.withValues(alpha: 0.35),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              label,
              style: AppTheme.monoStyle(
                fontSize: 11.5,
                color: theme.colorScheme.primary,
                fontWeight: FontWeight.w600,
              ),
            ),
            if (controller.hostingShowCiOnBranchChip &&
                tab.headCiState != CiCheckState.unknown) ...[
              const SizedBox(width: 5),
              Tooltip(
                message: 'CI: ${tab.headCiState.name}',
                child: Container(
                  width: 7,
                  height: 7,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: switch (tab.headCiState) {
                      CiCheckState.pass => const Color(0xFF3FB950),
                      CiCheckState.fail => const Color(0xFFF85149),
                      CiCheckState.pending => const Color(0xFFD29922),
                      _ => theme.disabledColor,
                    },
                  ),
                ),
              ),
            ],
            if (hasWarning) ...[
              const SizedBox(width: 4),
              Tooltip(
                message: warningTooltip,
                child: const Icon(
                  Icons.warning_amber_rounded,
                  size: 13,
                  color: Color(0xFFD29922),
                ),
              ),
            ],
            const SizedBox(width: 2),
            Icon(
              Icons.arrow_drop_down,
              size: 14,
              color: theme.colorScheme.primary,
            ),
          ],
        ),
      ),
    );
  }
}

class _BranchQuickSwitcherDialog extends StatefulWidget {
  const _BranchQuickSwitcherDialog({
    required this.controller,
    required this.tab,
  });

  final GitController controller;
  final RepoTabState tab;

  @override
  State<_BranchQuickSwitcherDialog> createState() =>
      _BranchQuickSwitcherDialogState();
}

class _BranchQuickSwitcherDialogState
    extends State<_BranchQuickSwitcherDialog> {
  final TextEditingController _query = TextEditingController();

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  Future<void> _createBranch() async {
    final nameCtrl = TextEditingController(text: _query.text.trim());
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AppDialog(
        title: 'Create new branch',
        icon: Icons.add_road_outlined,
        width: 400,
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(nameCtrl.text.trim()),
            child: const Text('Create & Switch'),
          ),
        ],
        child: TextField(
          controller: nameCtrl,
          autofocus: true,
          style: AppTheme.monoStyle(fontSize: 12.5),
          decoration: const InputDecoration(labelText: 'Branch name'),
          onSubmitted: (v) => Navigator.of(ctx).pop(v.trim()),
        ),
      ),
    );
    nameCtrl.dispose();
    if (name == null || name.isEmpty) return;
    await widget.controller.runCommand(
      widget.tab,
      () => widget.controller.gitService.createBranch(
        widget.tab.repoRoot,
        name,
        checkout: true,
      ),
    );
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final q = _query.text.trim().toLowerCase();
    final branches = widget.tab.refs
        .where(
          (r) =>
              (r.kind == GitRefKind.localBranch ||
                  r.kind == GitRefKind.remoteBranch) &&
              (q.isEmpty || r.shortName.toLowerCase().contains(q)),
        )
        .toList();

    return AppDialog(
      title: 'Switch branch',
      icon: Icons.alt_route_outlined,
      width: 440,
      height: 400,
      scrollable: false,
      actions: [
        TextButton.icon(
          icon: const Icon(Icons.add, size: 15),
          label: const Text('Create new branch…'),
          onPressed: _createBranch,
        ),
        const Spacer(),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Close'),
        ),
      ],
      child: Column(
        children: [
          TextField(
            controller: _query,
            autofocus: true,
            style: const TextStyle(fontSize: 12.5),
            decoration: const InputDecoration(
              hintText: 'Search branches…',
              prefixIcon: Icon(Icons.search, size: 16),
              isDense: true,
            ),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 8),
          Expanded(
            child: ListView.builder(
              itemCount: branches.length,
              itemBuilder: (context, i) {
                final r = branches[i];
                return ListTile(
                  dense: true,
                  leading: Icon(
                    r.kind == GitRefKind.localBranch
                        ? Icons.alt_route_outlined
                        : Icons.cloud_outlined,
                    size: 15,
                    color: r.isHead ? theme.colorScheme.primary : null,
                  ),
                  title: Text(
                    r.shortName,
                    style: AppTheme.monoStyle(
                      fontSize: 12,
                      fontWeight:
                          r.isHead ? FontWeight.w700 : FontWeight.normal,
                      color: r.isHead ? theme.colorScheme.primary : null,
                    ),
                  ),
                  onTap: () async {
                    if (!r.isHead) {
                      await widget.controller.runCommand(
                        widget.tab,
                        () => widget.controller.gitService.checkout(
                          widget.tab.repoRoot,
                          r.shortName,
                        ),
                      );
                    }
                    if (context.mounted) Navigator.of(context).pop();
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
