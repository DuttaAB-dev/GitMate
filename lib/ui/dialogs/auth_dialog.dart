import 'package:material_ui/material_ui.dart';
import 'package:smart_vcs_kit/smart_vcs_kit.dart';

import '../../services/git_credentials.dart';

/// Prompts for HTTPS username/password (or personal access token) for a remote.
class AuthDialog extends StatefulWidget {
  const AuthDialog({
    super.key,
    required this.errorMessage,
    this.remoteHost,
  });

  final String errorMessage;
  final String? remoteHost;

  static Future<GitAuthCredential?> show(
    BuildContext context, {
    required String errorMessage,
    String? remoteHost,
  }) {
    return showDialog<GitAuthCredential>(
      context: context,
      barrierDismissible: false,
      builder: (_) => AuthDialog(
        errorMessage: errorMessage,
        remoteHost: remoteHost,
      ),
    );
  }

  @override
  State<AuthDialog> createState() => _AuthDialogState();
}

class _AuthDialogState extends State<AuthDialog> {
  final _userCtrl = TextEditingController();
  final _passCtrl = TextEditingController();
  bool _remember = true;
  bool _obscure = true;

  @override
  void dispose() {
    _userCtrl.dispose();
    _passCtrl.dispose();
    super.dispose();
  }

  void _submit() {
    Navigator.pop(
      context,
      GitAuthCredential(
        username: _userCtrl.text.trim(),
        password: _passCtrl.text,
        remember: _remember,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AppDialog(
      title: 'Git Authentication Required',
      subtitle: widget.remoteHost,
      icon: Icons.lock_outline,
      width: 460,
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _submit,
          child: const Text('Authenticate'),
        ),
      ],
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppInlineMessage(
            widget.errorMessage.trim(),
            kind: AppMessageKind.error,
          ),
          const SizedBox(height: 14),
          TextField(
            controller: _userCtrl,
            autofocus: true,
            style: const TextStyle(fontSize: 13),
            decoration: const InputDecoration(
              labelText: 'Username',
              prefixIcon: Icon(Icons.person_outline, size: 16),
            ),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _passCtrl,
            obscureText: _obscure,
            style: const TextStyle(fontSize: 13),
            decoration: InputDecoration(
              labelText: 'Password or Personal Access Token',
              prefixIcon: const Icon(Icons.key_outlined, size: 16),
              suffixIcon: IconButton(
                tooltip: _obscure ? 'Show password' : 'Hide password',
                icon: Icon(
                  _obscure ? Icons.visibility_off : Icons.visibility,
                  size: 16,
                ),
                onPressed: () => setState(() => _obscure = !_obscure),
              ),
            ),
            onSubmitted: (_) => _submit(),
          ),
          const SizedBox(height: 14),
          AppSettingsGroup(
            children: [
              AppCheckRow(
                title: 'Remember in Git credential helper',
                subtitle: 'Stores this login using `git credential approve`.',
                value: _remember,
                onChanged: (v) => setState(() => _remember = v),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Prompts for an SSH private key passphrase during `SSH_ASKPASS` retry.
class SshPassphraseDialog extends StatefulWidget {
  const SshPassphraseDialog({
    super.key,
    required this.errorMessage,
    this.remoteHost,
  });

  final String errorMessage;
  final String? remoteHost;

  static Future<GitAuthCredential?> show(
    BuildContext context, {
    required String errorMessage,
    String? remoteHost,
  }) {
    return showDialog<GitAuthCredential>(
      context: context,
      barrierDismissible: false,
      builder: (_) => SshPassphraseDialog(
        errorMessage: errorMessage,
        remoteHost: remoteHost,
      ),
    );
  }

  @override
  State<SshPassphraseDialog> createState() => _SshPassphraseDialogState();
}

class _SshPassphraseDialogState extends State<SshPassphraseDialog> {
  final _passCtrl = TextEditingController();
  bool _obscure = true;
  bool _rememberSession = true;

  @override
  void dispose() {
    _passCtrl.dispose();
    super.dispose();
  }

  void _submit() {
    Navigator.pop(
      context,
      GitAuthCredential(
        username: '',
        password: _passCtrl.text,
        remember: _rememberSession,
        isPassphrase: true,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AppDialog(
      title: 'SSH Key Passphrase Required',
      subtitle: widget.remoteHost,
      icon: Icons.vpn_key_outlined,
      width: 460,
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _submit,
          child: const Text('Unlock & Retry'),
        ),
      ],
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppInlineMessage(
            widget.errorMessage.trim(),
            kind: AppMessageKind.warning,
          ),
          const SizedBox(height: 14),
          TextField(
            controller: _passCtrl,
            autofocus: true,
            obscureText: _obscure,
            style: const TextStyle(fontSize: 13),
            decoration: InputDecoration(
              labelText: 'SSH key passphrase',
              prefixIcon: const Icon(Icons.key_outlined, size: 16),
              suffixIcon: IconButton(
                tooltip: _obscure ? 'Show passphrase' : 'Hide passphrase',
                icon: Icon(
                  _obscure ? Icons.visibility_off : Icons.visibility,
                  size: 16,
                ),
                onPressed: () => setState(() => _obscure = !_obscure),
              ),
            ),
            onSubmitted: (_) => _submit(),
          ),
          const SizedBox(height: 12),
          AppSettingsGroup(
            children: [
              AppCheckRow(
                title: 'Keep unlocked for this session',
                subtitle: 'Cleared automatically when the app exits.',
                value: _rememberSession,
                onChanged: (v) => setState(() => _rememberSession = v),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Asks the user to verify and trust an unknown SSH host key.
class HostKeyDialog extends StatelessWidget {
  const HostKeyDialog({
    super.key,
    required this.host,
    this.knownHostsLines,
    required this.errorMessage,
  });

  final String host;
  final String? knownHostsLines;
  final String errorMessage;

  static Future<bool> show(
    BuildContext context, {
    required String host,
    String? knownHostsLines,
    required String errorMessage,
  }) async {
    final result = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => HostKeyDialog(
        host: host,
        knownHostsLines: knownHostsLines,
        errorMessage: errorMessage,
      ),
    );
    return result ?? false;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final hasKey = knownHostsLines != null && knownHostsLines!.trim().isNotEmpty;

    return AppDialog(
      title: 'Unknown SSH Host Key',
      subtitle: host,
      icon: Icons.verified_user_outlined,
      width: 560,
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: hasKey ? () => Navigator.pop(context, true) : null,
          child: const Text('Trust Host & Retry'),
        ),
      ],
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppInlineMessage(
            hasKey
                ? 'The authenticity of host "$host" could not be established. '
                      'Only trust this key if you recognize the server.'
                : 'Could not retrieve the SSH host key for "$host" via '
                      'ssh-keyscan. Verify connectivity or add it to '
                      '~/.ssh/known_hosts manually.',
            kind: AppMessageKind.warning,
          ),
          const SizedBox(height: 12),
          if (hasKey) ...[
            Text(
              'Keys returned by ssh-keyscan (will be appended to ~/.ssh/known_hosts):',
              style: TextStyle(
                fontSize: 12,
                color: theme.textTheme.bodySmall?.color,
              ),
            ),
            const SizedBox(height: 6),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: theme.colorScheme.surfaceContainerHighest.withValues(
                  alpha: 0.45,
                ),
                borderRadius: BorderRadius.circular(AppRadii.control),
                border: Border.all(color: theme.dividerColor),
              ),
              child: SelectableText(
                knownHostsLines!.trim(),
                style: AppTheme.monoStyle(fontSize: 11),
              ),
            ),
          ] else
            SelectableText(
              errorMessage.trim(),
              style: AppTheme.monoStyle(fontSize: 11.5),
            ),
        ],
      ),
    );
  }
}
