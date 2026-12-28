import 'package:material_ui/material_ui.dart';
import 'package:smart_vcs_kit/smart_vcs_kit.dart';

import '../../models/git_models.dart';
import '../../state/git_controller.dart';
import 'stage_lines_dialog.dart';

// Prompts for actions on files in the changes list. Shared by the file
// table's context menu and Search Actions.

/// Asks for a new path for [file], then renames it.
Future<void> promptRenameFile(
  BuildContext context, {
  required GitController controller,
  required RepoTabState tab,
  required GitFileStatus file,
}) async {
  final ctrl = TextEditingController(text: file.path);
  final newPath = await showDialog<String>(
    context: context,
    builder: (ctx) => AppDialog(
      title: 'Rename / Move',
      icon: Icons.drive_file_rename_outline,
      width: 440,
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(ctx).pop(ctrl.text.trim()),
          child: const Text('Rename'),
        ),
      ],
      child: TextField(
        controller: ctrl,
        autofocus: true,
        style: AppTheme.monoStyle(fontSize: 12.5),
        decoration: const InputDecoration(labelText: 'New path'),
        onSubmitted: (v) => Navigator.of(ctx).pop(v.trim()),
      ),
    ),
  );
  ctrl.dispose();
  if (newPath != null && newPath.isNotEmpty && newPath != file.path) {
    await controller.renameFile(tab, file.path, newPath);
  }
}

/// Discards the changes in [files] after a confirmation, which says so when
/// that deletes untracked files.
Future<void> confirmDiscardFiles(
  BuildContext context, {
  required GitController controller,
  required RepoTabState tab,
  required List<GitFileStatus> files,
}) async {
  final preview = files.take(8).map((f) => '• ${f.path}').join('\n');
  final extra = files.length > 8 ? '\n…and ${files.length - 8} more.' : '';
  final untracked = files.where((f) => f.isUntracked).length;
  final deleted = untracked == 0
      ? ''
      : '\n\n$untracked untracked file${untracked == 1 ? '' : 's'} '
            'will be deleted from disk.';
  final ok = await showAppConfirmDialog(
    context,
    title: 'Discard changes?',
    message:
        'Permanently discard local changes in '
        '${files.length} file${files.length == 1 ? '' : 's'}:\n\n'
        '$preview$extra$deleted',
    confirmLabel: 'Discard',
    destructive: true,
  );
  if (ok) await controller.discardFiles(tab, files);
}

/// Deletes [files] from disk after a confirmation.
Future<void> confirmDeleteFiles(
  BuildContext context, {
  required GitController controller,
  required RepoTabState tab,
  required List<GitFileStatus> files,
}) async {
  final ok = await showAppConfirmDialog(
    context,
    title: 'Delete files?',
    message:
        'Delete ${files.length} file${files.length == 1 ? '' : 's'} from disk?\n\n'
        '${files.take(8).map((f) => '• ${f.path}').join('\n')}',
    confirmLabel: 'Delete',
    destructive: true,
  );
  if (ok) {
    await controller.deleteFiles(tab, files.map((f) => f.path).toList());
  }
}

/// Opens the dialog that stages single hunks or lines of [file].
Future<void> showStageLines(
  BuildContext context, {
  required GitController controller,
  required RepoTabState tab,
  required GitFileStatus file,
}) async {
  final diff = await controller.gitService.diffWorktree(
    tab.repoRoot,
    path: file.path,
  );
  if (context.mounted && diff.files.isNotEmpty) {
    await StageLinesDialog.show(
      context,
      controller: controller,
      tab: tab,
      diffFile: diff.files.first,
      staged: false,
    );
  }
}
