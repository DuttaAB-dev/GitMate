import 'package:material_ui/material_ui.dart';
import 'package:smart_vcs_kit/smart_vcs_kit.dart';

import '../../state/git_controller.dart';
import 'diff_status_bar.dart';

/// Body of a diff tab: the diff full size, with a refresh button when it
/// comes from a live working tree.
class DiffTabView extends StatelessWidget {
  const DiffTabView({super.key, required this.controller, required this.diff});

  final GitController controller;
  final DiffTabState diff;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final content = diff.content;
    final error = content.error;
    final onRefresh = diff.reload == null
        ? null
        : () => controller.reloadDiffTab(diff);

    return Container(
      key: const Key('diff_tab_view'),
      color: theme.cardColor,
      child: Column(
        children: [
          Expanded(
            child: Stack(
              children: [
                Positioned.fill(
                  child: SvnDiffViewer(
                    diffFiles: content.files,
                    viewMode: controller.diffViewMode,
                    unversionedPreview: content.unversionedPreview,
                    newFileText: content.newFileText,
                    onToggleViewMode: controller.setDiffViewMode,
                    onRefresh: onRefresh,
                    onEdit: diff.onEdit,
                    title: diff.description,
                    emptyMessage: error ?? 'No changes.',
                  ),
                ),
                if (diff.loading)
                  const Positioned(
                    top: 0,
                    left: 0,
                    right: 0,
                    child: LinearProgressIndicator(minHeight: 2),
                  ),
              ],
            ),
          ),
          DiffStatusBar(
            subject: diff.description,
            files: content.files,
            newFileText: content.newFileText ?? content.unversionedPreview,
            loading: diff.loading,
          ),
        ],
      ),
    );
  }
}
