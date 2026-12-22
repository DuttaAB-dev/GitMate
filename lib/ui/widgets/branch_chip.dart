import 'package:material_ui/material_ui.dart';
import 'package:smart_vcs_kit/smart_vcs_kit.dart';

import '../../hosting/hosting_provider.dart';
import '../../state/git_controller.dart';
import '../dialogs/branch_dialogs.dart';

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
    await BranchQuickSwitcherDialog.show(
      context,
      controller: controller,
      tab: tab,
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
