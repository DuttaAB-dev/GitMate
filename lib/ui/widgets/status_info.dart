import 'package:material_ui/material_ui.dart';
import 'package:smart_vcs_kit/smart_vcs_kit.dart';

import '../../state/git_controller.dart';
import 'file_editor_view.dart';

/// Status bar text for the active workspace tab: branch, path and change count
/// for repositories, cursor and encoding for editors.
class StatusInfo extends StatelessWidget {
  const StatusInfo({super.key, required this.controller});

  final GitController controller;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([
      controller.chromeChanges,
      controller.fileChanges,
    ]),
    builder: _build,
  );

  Widget _build(BuildContext context, Widget? _) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall?.color?.withValues(alpha: 0.75);
    final tab = controller.activeTab;
    final editor = controller.activeEditor;

    if (tab == null) {
      return Row(
        children: [
          Expanded(
            child: Text(
              controller.gitVersion != null
                  ? 'git ${controller.gitVersion!} ready'
                  : 'Ready',
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 11, color: muted),
            ),
          ),
          if (editor != null) ...[
            const SizedBox(width: 12),
            EditorStatusItems(
              key: ObjectKey(editor),
              editor: editor,
              settings: controller.editorSettings,
            ),
          ],
        ],
      );
    }

    final dirtyCount = tab.files.where((f) => !f.isIgnored).length;
    final conflictCount = tab.files.where((f) => f.isConflicted).length;
    return Row(
      children: [
        if (tab.isBusy)
          const SizedBox(
            width: 12,
            height: 12,
            child: CircularProgressIndicator(strokeWidth: 1.8),
          )
        else
          Icon(
            Icons.alt_route_outlined,
            size: 13,
            color: theme.colorScheme.primary,
          ),
        const SizedBox(width: 5),
        Flexible(
          child: Text(
            tab.branchStatus.displayBranch,
            overflow: TextOverflow.ellipsis,
            style: AppTheme.monoStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: theme.colorScheme.primary,
            ),
          ),
        ),
        const SizedBox(width: 10),
        Flexible(
          child: Text(
            tab.repoRoot,
            overflow: TextOverflow.ellipsis,
            style: AppTheme.monoStyle(fontSize: 11, color: muted),
          ),
        ),
        const SizedBox(width: 12),
        Flexible(
          child: Text(
            '$dirtyCount changed${conflictCount > 0 ? ' • $conflictCount conflict(s)' : ''}',
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 11,
              color: conflictCount > 0 ? const Color(0xFFD29922) : null,
            ),
          ),
        ),
        if (tab.isBusy) ...[
          const SizedBox(width: 12),
          const Flexible(
            child: Text(
              'Running Git command…',
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 11),
            ),
          ),
        ],
      ],
    );
  }
}
