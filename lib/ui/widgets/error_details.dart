import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:smart_vcs_kit/smart_vcs_kit.dart';

import '../../services/git_exception.dart';

/// Displays a short error message with an optional expandable "Details"
/// section showing the command line, exit code, and stderr (PLAN D3).
class ErrorDetails extends StatefulWidget {
  const ErrorDetails({
    super.key,
    required this.message,
    this.exception,
    this.onDismiss,
    this.initiallyExpanded = false,
  });

  /// Builds an [ErrorDetails] widget directly from a [GitException].
  ErrorDetails.fromException({
    super.key,
    required GitException error,
    this.onDismiss,
    this.initiallyExpanded = false,
  }) : message = error.message,
       exception = error;

  final String message;
  final GitException? exception;
  final VoidCallback? onDismiss;
  final bool initiallyExpanded;

  @override
  State<ErrorDetails> createState() => _ErrorDetailsState();
}

class _ErrorDetailsState extends State<ErrorDetails> {
  late bool _expanded = widget.initiallyExpanded;

  bool get _hasDetails {
    final e = widget.exception;
    if (e == null) return false;
    return e.commandLine.isNotEmpty || e.stderr.trim().isNotEmpty;
  }

  String _formatDetailsText() {
    final e = widget.exception;
    if (e == null) return widget.message;
    final parts = <String>[
      widget.message,
      if (e.commandLine.isNotEmpty) 'Command: ${e.commandLine}',
      'Exit code: ${e.exitCode}',
      if (e.stderr.trim().isNotEmpty) 'Stderr:\n${e.stderr.trim()}',
    ];
    return parts.join('\n');
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final e = widget.exception;

    return Container(
      decoration: BoxDecoration(
        color: scheme.errorContainer.withValues(alpha: 0.35),
        border: Border.all(color: scheme.error.withValues(alpha: 0.5)),
        borderRadius: BorderRadius.circular(6),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.error_outline, size: 16, color: scheme.error),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  widget.message,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: scheme.onSurface,
                  ),
                ),
              ),
              if (_hasDetails)
                TextButton(
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    minimumSize: const Size(0, 24),
                  ),
                  onPressed: () => setState(() => _expanded = !_expanded),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Text('Details'),
                      const SizedBox(width: 2),
                      Icon(
                        _expanded
                            ? Icons.keyboard_arrow_up
                            : Icons.keyboard_arrow_down,
                        size: 16,
                      ),
                    ],
                  ),
                ),
              if (widget.onDismiss != null)
                IconButton(
                  tooltip: 'Dismiss',
                  iconSize: 16,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints.tightFor(
                    width: 24,
                    height: 24,
                  ),
                  icon: const Icon(Icons.close),
                  onPressed: widget.onDismiss,
                ),
            ],
          ),
          if (_expanded && e != null) ...[
            const SizedBox(height: 6),
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: scheme.surfaceContainerLowest,
                borderRadius: BorderRadius.circular(4),
                border: Border.all(color: scheme.outlineVariant),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (e.commandLine.isNotEmpty) ...[
                    Text(
                      'Command: ${e.commandLine}',
                      style: theme.textTheme.bodySmall?.copyWith(
                        fontFamily: 'monospace',
                        fontSize: 11,
                      ),
                    ),
                    const SizedBox(height: 4),
                  ],
                  Text(
                    'Exit code: ${e.exitCode}',
                    style: theme.textTheme.bodySmall?.copyWith(
                      fontFamily: 'monospace',
                      fontSize: 11,
                    ),
                  ),
                  if (e.stderr.trim().isNotEmpty) ...[
                    const SizedBox(height: 4),
                    SelectableText(
                      e.stderr.trim(),
                      style: theme.textTheme.bodySmall?.copyWith(
                        fontFamily: 'monospace',
                        fontSize: 11,
                        color: scheme.error,
                      ),
                    ),
                  ],
                  const SizedBox(height: 6),
                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton.icon(
                      style: TextButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        minimumSize: const Size(0, 24),
                      ),
                      icon: const Icon(Icons.copy, size: 14),
                      label: const Text('Copy Details'),
                      onPressed: () {
                        Clipboard.setData(
                          ClipboardData(text: _formatDetailsText()),
                        );
                        DesktopUtils.showToast(context, 'Details copied.');
                      },
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}
