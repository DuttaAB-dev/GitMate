import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:smart_vcs_kit/smart_vcs_kit.dart';

import '../../state/git_controller.dart';
import 'file_action_dialogs.dart';

/// What can be done with the folder at [dirPath], relative to the repository
/// ('' is the repository itself). Used by the project tree's context menu and
/// Search Actions; a command without `onPressed` doesn't apply right now.
///
/// Conflicted files are left alone: staging one would mark it as resolved.
List<AppMenuCommand> folderCommands(
  BuildContext context, {
  required GitController controller,
  required RepoTabState tab,
  required String dirPath,
}) {
  final isRoot = dirPath.isEmpty;
  final files = [
    for (final f in tab.files)
      if ((isRoot || f.path.replaceAll('\\', '/').startsWith('$dirPath/')) &&
          (f.isStaged || f.isUnstaged))
        f,
  ];
  final unstaged = [
    for (final f in files)
      if (f.isUnstaged) f.path,
  ];
  final staged = [
    for (final f in files)
      if (f.isStaged) f.path,
  ];
  // An untracked file has nothing to be compared with.
  final comparable = [
    for (final f in files)
      if (f.isUnstaged && !f.isUntracked) f.path,
  ];

  String count(List<Object> of) => of.isEmpty ? '' : ' (${of.length})';
  VoidCallback? when(bool enabled, VoidCallback run) => enabled && !tab.isBusy
      ? () {
          if (context.mounted) run();
        }
      : null;

  final fullPath = isRoot
      ? tab.repoRoot
      : p.joinAll([tab.repoRoot, ...dirPath.split('/')]);
  final copied = isRoot ? fullPath : dirPath;

  return [
    AppMenuCommand(
      label: 'Stage Folder${count(unstaged)}',
      icon: Icons.add_box_outlined,
      description: 'Stage every change in the folder and the folders below it.',
      onPressed: when(
        unstaged.isNotEmpty,
        () => controller.stageFiles(tab, unstaged),
      ),
    ),
    AppMenuCommand(
      label: 'Unstage Folder${count(staged)}',
      icon: Icons.indeterminate_check_box_outlined,
      description:
          'Unstage every change in the folder and the folders below it.',
      onPressed: when(
        staged.isNotEmpty,
        () => controller.unstageFiles(tab, staged),
      ),
    ),
    AppMenuCommand(
      label: 'Discard Folder Changes${count(files)}…',
      icon: Icons.undo,
      description: 'Undo every change in the folder and the folders below it.',
      onPressed: when(
        files.isNotEmpty,
        () => confirmDiscardFiles(
          context,
          controller: controller,
          tab: tab,
          files: files,
        ),
      ),
    ),
    AppMenuCommand(
      label: 'Show Folder Diff${count(comparable)}',
      icon: Icons.difference_outlined,
      description: 'Open the unstaged changes in the folder in a new tab.',
      onPressed: when(
        comparable.isNotEmpty,
        () => comparable.length == 1
            ? controller.openWorkingCopyDiffTab(tab, comparable.single)
            : controller.openCombinedDiffTab(tab, comparable),
      ),
    ),
    AppMenuCommand(
      label: isRoot
          ? 'Ignore Folder (.gitignore)'
          : 'Ignore Folder $dirPath/ (.gitignore)',
      icon: Icons.visibility_off_outlined,
      description: 'Ignore the untracked files in the folder.',
      onPressed: when(
        !isRoot && files.any((f) => f.isUntracked),
        () => controller.addToGitignore(tab, '$dirPath/'),
      ),
    ),
    AppMenuCommand(
      label: 'Reveal Folder in File Manager',
      icon: Icons.folder_open_outlined,
      description: 'Open the folder in your file manager.',
      onPressed: () => DesktopUtils.revealInFileManager(fullPath),
    ),
    AppMenuCommand(
      label: 'Copy Folder Path',
      icon: Icons.copy,
      description: 'Copy the path of the folder within the repository.',
      onPressed: () async {
        await Clipboard.setData(ClipboardData(text: copied));
        if (context.mounted) {
          DesktopUtils.showToast(context, 'Copied: $copied');
        }
      },
    ),
  ];
}
