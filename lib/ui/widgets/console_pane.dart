import 'package:material_ui/material_ui.dart';
import 'package:smart_vcs_kit/smart_vcs_kit.dart';

import '../../state/git_controller.dart';

/// Dock pane listing the commands run in [tab]'s repository.
class ConsolePane extends StatelessWidget {
  const ConsolePane({super.key, required this.controller, required this.tab});

  final GitController controller;
  final RepoTabState tab;

  @override
  Widget build(BuildContext context) => CommandConsole(
    logs: tab.commandLog,
    changes: controller.logChanges,
    onClear: () => controller.clearCommandLog(tab),
    emptyText: 'No Git commands executed yet.',
  );
}
