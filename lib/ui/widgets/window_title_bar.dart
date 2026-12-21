import 'package:material_ui/material_ui.dart';
import 'package:smart_vcs_kit/smart_vcs_kit.dart';

import '../../state/git_controller.dart';

class WindowTitleBar extends StatelessWidget {
  const WindowTitleBar({
    super.key,
    required this.controller,
    this.onToggleTheme,
  });

  final GitController controller;
  final VoidCallback? onToggleTheme;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tab = controller.activeTab;
    final branch = tab?.branchStatus;

    return Container(
      height: 40,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        border: Border(bottom: BorderSide(color: theme.dividerColor)),
      ),
      child: Row(
        children: [
          const AppLogoMark(size: 20),
          const SizedBox(width: 8),
          const Text(
            'Smart Git Client',
            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
          ),
          if (branch != null) ...[
            const SizedBox(width: 14),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: theme.colorScheme.primary.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(AppRadii.control),
                border: Border.all(
                  color: theme.colorScheme.primary.withValues(alpha: 0.35),
                ),
              ),
              child: Text(
                '⎇ ${branch.displayBranch}'
                '${branch.ahead > 0 ? ' ↑${branch.ahead}' : ''}'
                '${branch.behind > 0 ? ' ↓${branch.behind}' : ''}',
                style: AppTheme.monoStyle(
                  fontSize: 11.5,
                  color: theme.colorScheme.primary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
          const Spacer(),
          IconButton(
            tooltip: 'Toggle left pane',
            icon: Icon(
              controller.leftPaneVisible
                  ? Icons.view_sidebar
                  : Icons.view_sidebar_outlined,
              size: 16,
            ),
            onPressed: controller.toggleLeftPane,
          ),
          IconButton(
            tooltip: 'Toggle inspector',
            icon: Icon(
              controller.inspectorPaneVisible
                  ? Icons.view_column
                  : Icons.view_column_outlined,
              size: 16,
            ),
            onPressed: controller.toggleInspectorPane,
          ),
          IconButton(
            tooltip: 'Toggle light / dark theme',
            icon: Icon(
              theme.brightness == Brightness.dark
                  ? Icons.light_mode_outlined
                  : Icons.dark_mode_outlined,
              size: 16,
            ),
            onPressed: onToggleTheme,
          ),
        ],
      ),
    );
  }
}
