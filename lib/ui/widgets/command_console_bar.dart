import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:smart_vcs_kit/smart_vcs_kit.dart';

import '../../state/git_controller.dart';
import 'file_editor_view.dart';

class CommandConsoleBar extends StatelessWidget {
  const CommandConsoleBar({super.key, required this.controller});

  final GitController controller;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tab = controller.activeTab;
    final editor = controller.activeEditor;
    final logs = controller.commandLogs;
    final expanded = controller.consoleExpanded;

    final dirtyCount = tab == null
        ? 0
        : tab.files.where((f) => !f.isIgnored).length;
    final conflictCount = tab == null
        ? 0
        : tab.files.where((f) => f.isConflicted).length;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (expanded)
          Container(
            height: 185,
            decoration: BoxDecoration(
              color: theme.cardColor,
              border: Border(top: BorderSide(color: theme.dividerColor)),
            ),
            child: Column(
              children: [
                Container(
                  height: 28,
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  decoration: BoxDecoration(
                    border: Border(
                      bottom: BorderSide(color: theme.dividerColor),
                    ),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.terminal, size: 14),
                      const SizedBox(width: 6),
                      const Text(
                        'Git Command Console',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const Spacer(),
                      TextButton(
                        onPressed: logs.isEmpty
                            ? null
                            : () => Clipboard.setData(
                                ClipboardData(
                                  text: logs
                                      .map(
                                        (l) =>
                                            '${l.commandLine} [${l.exitCode}, ${l.duration.inMilliseconds}ms]'
                                            '${l.stderr.trim().isEmpty ? '' : '\n${l.stderr.trim()}'}',
                                      )
                                      .join('\n'),
                                ),
                              ),
                        child: const Text(
                          'Copy',
                          style: TextStyle(fontSize: 11),
                        ),
                      ),
                      TextButton(
                        onPressed: logs.isEmpty
                            ? null
                            : controller.clearCommandLogs,
                        child: const Text(
                          'Clear',
                          style: TextStyle(fontSize: 11),
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.keyboard_arrow_down, size: 16),
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints.tightFor(
                          width: 24,
                          height: 24,
                        ),
                        onPressed: () => controller.setConsoleExpanded(false),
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
                                      Text(
                                        '${log.duration.inMilliseconds}ms (exit ${log.exitCode})',
                                        style: AppTheme.monoStyle(
                                          fontSize: 10.5,
                                          color: theme
                                              .textTheme
                                              .bodySmall
                                              ?.color
                                              ?.withValues(alpha: 0.7),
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
            ),
          ),
        Container(
          height: 28,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          decoration: BoxDecoration(
            color: theme.cardColor,
            border: Border(top: BorderSide(color: theme.dividerColor)),
          ),
          child: Row(
            children: [
              Expanded(
                child: ClipRect(
                  child: Row(
                    children: [
                      if (tab != null && tab.isBusy) ...[
                        const SizedBox(
                          width: 12,
                          height: 12,
                          child: CircularProgressIndicator(strokeWidth: 1.8),
                        ),
                        const SizedBox(width: 8),
                        const Flexible(
                          child: Text(
                            'Running Git command…',
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 11.5),
                          ),
                        ),
                      ] else if (tab != null) ...[
                        Icon(
                          Icons.alt_route_outlined,
                          size: 13,
                          color: theme.colorScheme.primary,
                        ),
                        const SizedBox(width: 5),
                        Text(
                          tab.branchStatus.displayBranch,
                          style: AppTheme.monoStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: theme.colorScheme.primary,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Flexible(
                          child: Text(
                            tab.repoRoot,
                            overflow: TextOverflow.ellipsis,
                            style: AppTheme.monoStyle(
                              fontSize: 11,
                              color: theme.textTheme.bodySmall?.color
                                  ?.withValues(alpha: 0.7),
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Flexible(
                          child: Text(
                            '$dirtyCount changed${conflictCount > 0 ? ' • $conflictCount conflict(s)' : ''}',
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11,
                              color: conflictCount > 0
                                  ? const Color(0xFFD29922)
                                  : null,
                            ),
                          ),
                        ),
                      ] else ...[
                        Flexible(
                          child: Text(
                            controller.gitVersion != null
                                ? 'git ${controller.gitVersion!.raw} ready'
                                : 'Git Command Console ready',
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11,
                              color: theme.textTheme.bodySmall?.color
                                  ?.withValues(alpha: 0.75),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              if (editor != null) ...[
                const SizedBox(width: 12),
                EditorStatusItems(
                  key: ObjectKey(editor),
                  editor: editor,
                  settings: controller.editorSettings,
                ),
                const SizedBox(width: 6),
              ],
              const SizedBox(width: 8),
              InkWell(
                key: const Key('console_toggle_button'),
                onTap: () => controller.setConsoleExpanded(!expanded),
                borderRadius: BorderRadius.circular(9),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 2,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.terminal, size: 13),
                      const SizedBox(width: 4),
                      Text(
                        'Console (${logs.length})',
                        style: const TextStyle(fontSize: 11),
                      ),
                      Icon(
                        expanded
                            ? Icons.keyboard_arrow_down
                            : Icons.keyboard_arrow_up,
                        size: 15,
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
