import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:smart_vcs_kit/smart_vcs_kit.dart';

import '../../state/git_controller.dart';

/// Copies every command in [tab]'s console log, with its result.
void copyConsoleLog(RepoTabState tab) {
  Clipboard.setData(
    ClipboardData(
      text: tab.commandLog
          .map(
            (l) =>
                '${l.commandLine} [${l.exitCode}, ${l.duration.inMilliseconds}ms]'
                '${l.stderr.trim().isEmpty ? '' : '\n${l.stderr.trim()}'}',
          )
          .join('\n'),
    ),
  );
}

/// Dock pane listing the commands run in [tab]'s repository.
class ConsolePane extends StatelessWidget {
  const ConsolePane({super.key, required this.controller, required this.tab});

  final GitController controller;
  final RepoTabState tab;

  static final ButtonStyle _compactButton = TextButton.styleFrom(
    minimumSize: Size.zero,
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
  );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ListenableBuilder(
      listenable: controller.logChanges,
      builder: (context, _) {
        final logs = tab.commandLog;
        return Column(
          children: [
            Container(
              height: 28,
              padding: const EdgeInsets.symmetric(horizontal: 10),
              decoration: BoxDecoration(
                border: Border(bottom: BorderSide(color: theme.dividerColor)),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '${logs.length} command${logs.length == 1 ? '' : 's'}',
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 11.5),
                    ),
                  ),
                  TextButton(
                    style: _compactButton,
                    onPressed: logs.isEmpty ? null : () => copyConsoleLog(tab),
                    child: const Text('Copy', style: TextStyle(fontSize: 11)),
                  ),
                  TextButton(
                    style: _compactButton,
                    onPressed: logs.isEmpty
                        ? null
                        : () => controller.clearCommandLog(tab),
                    child: const Text('Clear', style: TextStyle(fontSize: 11)),
                  ),
                ],
              ),
            ),
            Expanded(
              child: logs.isEmpty
                  ? const Center(
                      child: Text(
                        'No Git commands executed yet.',
                        style: TextStyle(fontSize: 12),
                      ),
                    )
                  : ListView.builder(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      itemCount: logs.length,
                      itemBuilder: (context, i) {
                        final log = logs[i];
                        return Padding(
                          padding: const EdgeInsets.symmetric(vertical: 2),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Icon(
                                    log.isSuccess
                                        ? Icons.check_circle_outline
                                        : Icons.error_outline,
                                    size: 13,
                                    color: log.isSuccess
                                        ? const Color(0xFF3FB950)
                                        : const Color(0xFFF85149),
                                  ),
                                  const SizedBox(width: 6),
                                  Expanded(
                                    child: SelectableText(
                                      log.commandLine,
                                      style: AppTheme.monoStyle(
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  ConstrainedBox(
                                    constraints: const BoxConstraints(
                                      maxWidth: 110,
                                    ),
                                    child: Text(
                                      overflow: TextOverflow.ellipsis,
                                      '${log.duration.inMilliseconds}ms (exit ${log.exitCode})',
                                      style: AppTheme.monoStyle(
                                        fontSize: 10.5,
                                        color: theme.textTheme.bodySmall?.color
                                            ?.withValues(alpha: 0.7),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              if (!log.isSuccess &&
                                  log.stderr.trim().isNotEmpty)
                                Padding(
                                  padding: const EdgeInsets.only(
                                    left: 19,
                                    top: 2,
                                  ),
                                  child: SelectableText(
                                    log.stderr.trim(),
                                    style: AppTheme.monoStyle(
                                      fontSize: 11,
                                      color: theme.colorScheme.error,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        );
                      },
                    ),
            ),
          ],
        );
      },
    );
  }
}
