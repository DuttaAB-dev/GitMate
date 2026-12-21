import 'package:material_ui/material_ui.dart';
import 'package:smart_vcs_kit/smart_vcs_kit.dart';

import '../../state/git_controller.dart';
import '../dialogs/hosting_dialogs.dart';

/// Compact title-bar chip showing the repository's detected hosting provider
/// and authentication status; clicking opens [HostingAccountDialog].
class HostingStatusChip extends StatelessWidget {
  const HostingStatusChip({
    super.key,
    required this.controller,
    required this.tab,
  });

  final GitController controller;
  final RepoTabState tab;

  @override
  Widget build(BuildContext context) {
    final provider = tab.hostingProvider;
    final remote = tab.remoteUrl;
    if (provider == null || remote == null) return const SizedBox.shrink();

    final theme = Theme.of(context);
    final installed = tab.hostingCli?.installed ?? false;
    final auth = tab.hostingAuthStatus;
    final loggedIn = installed && (auth?.authenticated ?? false);
    final label = !installed
        ? '${provider.cliName} missing'
        : (loggedIn
              ? (auth?.username ?? provider.displayName)
              : 'Sign in (${provider.displayName})');
    final color = loggedIn
        ? theme.colorScheme.primary
        : theme.colorScheme.onSurface.withValues(alpha: 0.7);

    return HoverSurface(
      onTap: () => HostingAccountDialog.show(
        context,
        controller: controller,
        provider: provider,
        host: remote.host,
        tab: tab,
      ),
      borderRadius: BorderRadius.circular(AppRadii.control),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(AppRadii.control),
          border: Border.all(color: color.withValues(alpha: 0.3)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              loggedIn ? Icons.hub_outlined : Icons.hub,
              size: 12,
              color: color,
            ),
            const SizedBox(width: 4),
            Text(
              label,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w500,
                color: color,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
