import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:smart_vcs_kit/smart_vcs_kit.dart';

import '../../services/git_runner.dart';

/// Runs a long-running remote Git command behind a cancellable progress dialog.
Future<({T? value, Object? error, bool cancelled})> runWithProgressDialog<T>(
  BuildContext context, {
  required String title,
  String? subtitle,
  IconData icon = Icons.sync_outlined,
  required Future<T> Function(
    void Function(GitProgress progress) onProgress,
    CommandCancelToken cancelToken,
  )
  task,
}) async {
  final cancelToken = CommandCancelToken();
  final progressNotifier = ValueNotifier<GitProgress?>(null);
  T? resultValue;
  Object? caughtError;
  var done = false;

  Future<void>? dialogFuture;
  if (context.mounted) {
    dialogFuture = showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialogCtx) {
        return _GitProgressDialog(
          title: title,
          subtitle: subtitle,
          icon: icon,
          progressListenable: progressNotifier,
          onCancel: () {
            cancelToken.cancel();
          },
        );
      },
    );
  }

  try {
    resultValue = await task(
      (progress) {
        if (!done) progressNotifier.value = progress;
      },
      cancelToken,
    );
  } catch (e) {
    caughtError = e;
  } finally {
    done = true;
    if (context.mounted && dialogFuture != null) {
      Navigator.of(context, rootNavigator: true).pop();
      await dialogFuture;
    }
    progressNotifier.dispose();
  }

  return (
    value: resultValue,
    error: caughtError,
    cancelled: cancelToken.isCancelled,
  );
}

class _GitProgressDialog extends StatelessWidget {
  const _GitProgressDialog({
    required this.title,
    this.subtitle,
    required this.icon,
    required this.progressListenable,
    required this.onCancel,
  });

  final String title;
  final String? subtitle;
  final IconData icon;
  final ValueNotifier<GitProgress?> progressListenable;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return PopScope(
      canPop: false,
      child: AppDialog(
        title: title,
        subtitle: subtitle,
        icon: icon,
        width: 460,
        dismissible: false,
        showCloseButton: false,
        actions: [
          TextButton(
            onPressed: onCancel,
            child: const Text('Cancel'),
          ),
        ],
        child: ValueListenableBuilder<GitProgress?>(
          valueListenable: progressListenable,
          builder: (context, progress, _) {
            final percent = progress?.percent;
            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                LinearProgressIndicator(
                  value: percent != null
                      ? (percent / 100.0).clamp(0.0, 1.0)
                      : null,
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        progress?.phase ?? 'Running Git command…',
                        style: const TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    if (percent != null)
                      Text(
                        '$percent%',
                        style: AppTheme.monoStyle(
                          fontSize: 12,
                          color: theme.colorScheme.primary,
                        ),
                      ),
                  ],
                ),
                if (progress != null) ...[
                  const SizedBox(height: 4),
                  Text(
                    progress.rawLine,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: AppTheme.monoStyle(
                      fontSize: 11,
                      color: theme.textTheme.bodySmall?.color,
                    ),
                  ),
                ],
              ],
            );
          },
        ),
      ),
    );
  }
}
