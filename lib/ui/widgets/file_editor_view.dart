import 'package:material_ui/material_ui.dart';
import 'package:smart_vcs_kit/smart_vcs_kit.dart';

import '../../state/git_controller.dart';
import '../dialogs/conflict_resolver_dialog.dart';

/// The kit's text editor for one repository file, shown in its own workspace
/// tab (see [GitController.openFileEditor]).
class FileEditorView extends StatelessWidget {
  const FileEditorView({
    super.key,
    required this.controller,
    required this.editor,
  });

  final GitController controller;
  final FileEditorState editor;

  /// The repository tab this file belongs to, when the file is conflicted
  /// there.
  RepoTabState? _conflictTab() {
    for (final repo in controller.tabs) {
      if (repo.repoRoot == editor.workingCopyRoot &&
          (repo.entryFor(editor.relPath)?.isConflicted ?? false)) {
        return repo;
      }
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final repo = _conflictTab();
    return TextEditorView(
      editor: editor,
      settings: controller.editorSettings,
      onSave: () => controller.saveEditor(editor),
      onReload: () => controller.reloadEditor(editor),
      conflict: repo == null
          ? null
          : EditorConflictActions(
              onOpenResolver: () => showConflictResolver(
                context,
                controller: controller,
                tab: repo,
                paths: [editor.relPath],
                focusPath: editor.relPath,
              ),
              onMarkResolved: () => controller.stageFiles(repo, [
                editor.relPath,
              ]),
            ),
    );
  }
}
