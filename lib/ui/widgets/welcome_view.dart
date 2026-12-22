import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:smart_vcs_kit/smart_vcs_kit.dart';

import '../../state/git_controller.dart';

class WelcomeView extends StatelessWidget {
  const WelcomeView({
    super.key,
    required this.controller,
    required this.onOpenRepository,
    required this.onCloneRepository,
    required this.onInitRepository,
    this.onRestoreSession,
  });

  final GitController controller;
  final VoidCallback onOpenRepository;
  final VoidCallback onCloneRepository;
  final VoidCallback onInitRepository;
  final VoidCallback? onRestoreSession;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final recents = controller.recentRepositories;
    final ver = controller.gitVersion;

    return Center(
      child: SingleChildScrollView(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 780),
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    const AppLogoMark(size: 44),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Smart Git Client',
                            style: TextStyle(
                              fontSize: 22,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          Text(
                            ver != null
                                ? 'Cross-platform Git desktop client • git $ver'
                                      '${ver.isSupported ? '' : ' (2.30+ recommended)'}'
                                : 'Cross-platform Git desktop client (git binary not detected)',
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12.5,
                              color: theme.textTheme.bodySmall?.color
                                  ?.withValues(alpha: 0.75),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 24),
                if (ver == null) ...[
                  const AppInlineMessage(
                    'Git (2.30 or newer) was not found on your PATH.\n'
                    '• Fedora: sudo dnf install git\n'
                    '• Ubuntu / Debian: sudo apt install git\n'
                    '• macOS: xcode-select --install  (or brew install git)\n'
                    '• Windows: winget install --id Git.Git -e\n'
                    'Or set a custom executable path in Settings → General.',
                    kind: AppMessageKind.warning,
                  ),
                  const SizedBox(height: 12),
                ] else if (!ver.isSupported) ...[
                  AppInlineMessage(
                    'Detected git $ver, which is older than 2.30. '
                    'Upgrade git for full switch/restore/sparse-checkout support.',
                    kind: AppMessageKind.warning,
                  ),
                  const SizedBox(height: 12),
                ],
                if (controller.restorableSession case final session?) ...[
                  _RestoreSessionCard(
                    session: session,
                    onRestore:
                        onRestoreSession ?? () => controller.restoreSession(),
                    onDismiss: controller.dismissRestorableSession,
                  ),
                  const SizedBox(height: 12),
                ],
                IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(
                        child: _ActionCard(
                          icon: Icons.folder_open_outlined,
                          title: 'Open Repository',
                          subtitle:
                              'Open one or more local Git repositories.',
                          onTap: onOpenRepository,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: _ActionCard(
                          icon: Icons.cloud_download_outlined,
                          title: 'Clone Repository',
                          subtitle:
                              'Clone a remote Git URL into a local folder.',
                          onTap: onCloneRepository,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: _ActionCard(
                          icon: Icons.create_new_folder_outlined,
                          title: 'Init Repository',
                          subtitle: 'Initialize a new local Git repository.',
                          onTap: onInitRepository,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 24),
                const Text(
                  'Recent Repositories',
                  style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 8),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 240),
                  child: Material(
                    color: theme.cardColor,
                    clipBehavior: Clip.antiAlias,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                      side: BorderSide(color: theme.dividerColor),
                    ),
                    child: recents.isEmpty
                        ? const Padding(
                            padding: EdgeInsets.all(24),
                            child: Center(
                              child: Text(
                                'No recent repositories yet. Open, clone, or initialize a repository to get started.',
                                style: TextStyle(fontSize: 12.5),
                              ),
                            ),
                          )
                        : ListView.separated(
                            shrinkWrap: true,
                            itemCount: recents.length,
                            separatorBuilder: (_, _) =>
                                Divider(height: 1, color: theme.dividerColor),
                            itemBuilder: (context, i) {
                              final repo = recents[i];
                              return ListTile(
                                dense: true,
                                leading: const Icon(
                                  Icons.folder_special_outlined,
                                  size: 18,
                                ),
                                title: Text(
                                  repo.name,
                                  style: const TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                subtitle: Text(
                                  repo.path,
                                  style: AppTheme.monoStyle(fontSize: 11.5),
                                  overflow: TextOverflow.ellipsis,
                                ),
                                trailing: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      DesktopUtils.formatDate(repo.lastOpened),
                                      style: const TextStyle(fontSize: 11),
                                    ),
                                    const SizedBox(width: 4),
                                    IconButton(
                                      icon: const Icon(
                                        Icons.folder_open_outlined,
                                        size: 15,
                                      ),
                                      tooltip: 'Reveal in File Manager',
                                      onPressed: () =>
                                          DesktopUtils.revealInFileManager(
                                            repo.path,
                                          ),
                                    ),
                                    IconButton(
                                      icon: const Icon(Icons.close, size: 15),
                                      tooltip: 'Remove from recents',
                                      onPressed: () => controller
                                          .removeRecentRepository(repo.path),
                                    ),
                                  ],
                                ),
                                onTap: () =>
                                    controller.openRepository(repo.path),
                              );
                            },
                          ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _RestoreSessionCard extends StatelessWidget {
  const _RestoreSessionCard({
    required this.session,
    required this.onRestore,
    required this.onDismiss,
  });

  final SessionSnapshot session;
  final VoidCallback onRestore;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final primary = theme.colorScheme.primary;
    final dim = theme.textTheme.bodySmall?.color?.withValues(alpha: 0.75);

    String plural(int n, String word) => '$n $word${n == 1 ? '' : 's'}';
    final counts = [
      if (session.repositoryCount > 0)
        plural(session.repositoryCount, 'repository tab'),
      if (session.editorCount > 0) plural(session.editorCount, 'editor tab'),
    ].join(' and ');
    final unsaved = session.unsavedEditorCount;
    final unsavedNote = unsaved == 0
        ? ''
        : ' (${plural(unsaved, 'file')} with unsaved changes)';
    final names = [
      for (final t in session.tabs)
        t.isEditor ? p.basename(t.relPath!) : p.basename(t.path),
    ];
    const shown = 4;
    final nameList = names.length > shown
        ? '${names.take(shown).join(', ')} +${names.length - shown} more'
        : names.join(', ');

    return Material(
      key: const Key('restore_session_card'),
      color: Color.alphaBlend(primary.withValues(alpha: 0.07), theme.cardColor),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: primary.withValues(alpha: 0.35)),
      ),
      child: InkWell(
        onTap: onRestore,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
          child: Row(
            children: [
              Icon(Icons.restore, size: 24, color: primary),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Restore Previous Session',
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '$counts$unsavedNote, with panes and layout'
                      ' • ${DesktopUtils.formatDate(session.savedAt)}',
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12, color: dim),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      nameList,
                      overflow: TextOverflow.ellipsis,
                      style: AppTheme.monoStyle(fontSize: 11.5, color: dim),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              FilledButton.icon(
                key: const Key('restore_session_button'),
                icon: const Icon(Icons.restore, size: 16),
                label: const Text('Restore'),
                onPressed: onRestore,
              ),
              const SizedBox(width: 4),
              IconButton(
                tooltip: 'Dismiss',
                icon: const Icon(Icons.close, size: 16),
                onPressed: onDismiss,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ActionCard extends StatelessWidget {
  const _ActionCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: theme.cardColor,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: theme.dividerColor),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, size: 22, color: theme.colorScheme.primary),
            const SizedBox(height: 10),
            Text(
              title,
              style: const TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              subtitle,
              style: TextStyle(
                fontSize: 12,
                color: theme.textTheme.bodySmall?.color?.withValues(
                  alpha: 0.75,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
