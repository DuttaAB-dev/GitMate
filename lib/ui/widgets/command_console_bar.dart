import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:smart_vcs_kit/smart_vcs_kit.dart';

import '../../state/git_controller.dart';

class CommandConsoleBar extends StatelessWidget {
  const CommandConsoleBar({super.key, required this.controller});

  final GitController controller;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final entries = controller.commandLog;
    final last = entries.isNotEmpty ? entries.last : null;
    final expanded = controller.consoleExpanded;

    return Container(
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        border: Border(top: BorderSide(color: theme.dividerColor)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          InkWell(
            onTap: controller.toggleConsole,
            child: SizedBox(
              height: 28,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10),
                child: Row(
                  children: [
                    Icon(
                      expanded
                          ? Icons.keyboard_arrow_down
                          : Icons.keyboard_arrow_up,
                      size: 16,
                    ),
                    const SizedBox(width: 6),
                    const Text(
                      'Git Command Console',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        last != null
                            ? '${last.commandLine} (${last.duration.inMilliseconds}ms, exit ${last.exitCode})'
                            : 'No commands run yet',
                        overflow: TextOverflow.ellipsis,
                        style: AppTheme.monoStyle(
                          fontSize: 11,
                          color: last != null && !last.isSuccess
                              ? theme.colorScheme.error
                              : theme.colorScheme.onSurface.withValues(
                                  alpha: 0.6,
                                ),
                        ),
                      ),
                    ),
                    if (expanded && entries.isNotEmpty) ...[
                      IconButton(
                        tooltip: 'Copy log',
                        icon: const Icon(Icons.copy, size: 14),
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints.tightFor(
                          width: 24,
                          height: 24,
                        ),
                        onPressed: () {
                          final text = entries
                              .map(
                                (e) =>
                                    '\$ ${e.commandLine} [${e.duration.inMilliseconds}ms, exit ${e.exitCode}]',
                              )
                              .join('\n');
                          Clipboard.setData(ClipboardData(text: text));
                        },
                      ),
                      IconButton(
                        tooltip: 'Clear console',
                        icon: const Icon(Icons.delete_outline, size: 14),
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints.tightFor(
                          width: 24,
                          height: 24,
                        ),
                        onPressed: controller.clearCommandLog,
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
          if (expanded)
            SizedBox(
              height: 150,
              child: ListView.builder(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                itemCount: entries.length,
                itemBuilder: (context, index) {
                  final e = entries[entries.length - 1 - index];
                  return Padding(
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    child: Text(
                      '\$ ${e.commandLine}  (${e.duration.inMilliseconds}ms · exit ${e.exitCode})',
                      style: AppTheme.monoStyle(
                        fontSize: 11,
                        color: e.isSuccess
                            ? theme.colorScheme.onSurface
                            : theme.colorScheme.error,
                      ),
                    ),
                  );
                },
              ),
            ),
        ],
      ),
    );
  }
}
