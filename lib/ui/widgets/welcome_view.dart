import 'package:material_ui/material_ui.dart';
import 'package:smart_vcs_kit/smart_vcs_kit.dart';

import '../../state/git_controller.dart';

class WelcomeView extends StatelessWidget {
  const WelcomeView({
    super.key,
    required this.controller,
    required this.onOpenRepository,
    required this.onCloneRepository,
    required this.onInitRepository,
  });

  final GitController controller;
  final VoidCallback onOpenRepository;
  final VoidCallback onCloneRepository;
  final VoidCallback onInitRepository;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurface.withValues(alpha: 0.62);
    final recents = controller.recentRepositories;
    final pending = controller.pendingSession;

    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(32),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 620),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const AppLogoMark(size: 44),
                  const SizedBox(width: 14),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Smart Git Client',
                        style: TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      Text(
                        'Fast, native desktop Git client',
                        style: TextStyle(fontSize: 13, color: muted),
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 28),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  FilledButton.icon(
                    onPressed: onOpenRepository,
                    icon: const Icon(Icons.folder_open_outlined, size: 17),
                    label: const Text('Open Repository'),
                  ),
                  OutlinedButton.icon(
                    onPressed: onCloneRepository,
                    icon: const Icon(Icons.download_outlined, size: 17),
                    label: const Text('Clone'),
                  ),
                  OutlinedButton.icon(
                    onPressed: onInitRepository,
                    icon: const Icon(Icons.add_circle_outline, size: 17),
                    label: const Text('Init'),
                  ),
                  if (pending != null && pending.tabs.isNotEmpty)
                    OutlinedButton.icon(
                      onPressed: () => controller.restoreSession(),
                      icon: const Icon(Icons.restore_outlined, size: 17),
                      label: Text(
                        'Restore previous session (${pending.repositoryCount})',
                      ),
                    ),
                ],
              ),
              if (recents.isNotEmpty) ...[
                const SizedBox(height: 28),
                AppSettingsGroup(
                  title: 'Recent repositories',
                  children: [
                    for (final repo in recents)
                      AppSettingsRow(
                        title: repo.name,
                        subtitle: repo.path,
                        leading: Icon(
                          Icons.folder_outlined,
                          size: 18,
                          color: theme.colorScheme.primary,
                        ),
                        onTap: () => controller.openRepository(repo.path),
                        trailing: IconButton(
                          tooltip: 'Remove from recent',
                          icon: const Icon(Icons.close, size: 15),
                          onPressed: () =>
                              controller.removeRecentRepository(repo.path),
                        ),
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
