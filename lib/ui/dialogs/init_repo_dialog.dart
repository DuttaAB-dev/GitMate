import 'package:file_selector/file_selector.dart';
import 'package:material_ui/material_ui.dart';
import 'package:smart_vcs_kit/smart_vcs_kit.dart';

import '../../state/git_controller.dart';

/// Dialog for initializing a new Git repository with a chosen initial branch.
class InitRepoDialog extends StatefulWidget {
  const InitRepoDialog({
    super.key,
    required this.controller,
    this.initialDirectory,
  });

  final GitController controller;
  final String? initialDirectory;

  static Future<bool> show(
    BuildContext context, {
    required GitController controller,
    String? initialDirectory,
  }) async {
    final res = await showDialog<bool>(
      context: context,
      builder: (_) => InitRepoDialog(
        controller: controller,
        initialDirectory: initialDirectory,
      ),
    );
    return res ?? false;
  }

  @override
  State<InitRepoDialog> createState() => _InitRepoDialogState();
}

class _InitRepoDialogState extends State<InitRepoDialog> {
  late final TextEditingController _dirCtrl = TextEditingController(
    text: widget.initialDirectory ?? '',
  );
  final TextEditingController _branchCtrl = TextEditingController(text: 'main');
  bool _running = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    widget.controller.gitService.defaultBranchName().then((name) {
      if (mounted && _branchCtrl.text == 'main') {
        setState(() => _branchCtrl.text = name);
      }
    });
  }

  @override
  void dispose() {
    _dirCtrl.dispose();
    _branchCtrl.dispose();
    super.dispose();
  }

  Future<void> _browse() async {
    final selected = await getDirectoryPath(
      confirmButtonText: 'Select Folder',
    );
    if (selected != null) setState(() => _dirCtrl.text = selected);
  }

  Future<void> _init() async {
    final dir = _dirCtrl.text.trim();
    final branch = _branchCtrl.text.trim();
    if (dir.isEmpty) {
      setState(() => _error = 'Please choose a folder to initialize.');
      return;
    }
    setState(() {
      _running = true;
      _error = null;
    });
    try {
      await widget.controller.initRepository(
        dir,
        initialBranch: branch.isEmpty ? 'main' : branch,
      );
      if (mounted) {
        Navigator.pop(context, true);
        DesktopUtils.showToast(context, 'Initialized repository at $dir');
      }
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _running = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AppDialog(
      title: 'Initialize Repository',
      subtitle: 'Create a new empty Git repository in a local directory.',
      icon: Icons.create_new_folder_outlined,
      width: 520,
      busy: _running,
      dismissible: !_running,
      actions: [
        TextButton(
          onPressed: _running ? null : () => Navigator.pop(context, false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _running ? null : _init,
          child: const Text('Initialize'),
        ),
      ],
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _dirCtrl,
                  autofocus: true,
                  enabled: !_running,
                  style: AppTheme.monoStyle(fontSize: 12.5),
                  decoration: const InputDecoration(
                    labelText: 'Directory',
                  ),
                ),
              ),
              const SizedBox(width: 8),
              OutlinedButton.icon(
                icon: const Icon(Icons.folder_open, size: 16),
                label: const Text('Browse'),
                onPressed: _running ? null : _browse,
              ),
            ],
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _branchCtrl,
            enabled: !_running,
            style: AppTheme.monoStyle(fontSize: 12.5),
            decoration: const InputDecoration(
              labelText: 'Initial branch name',
              hintText: 'main',
            ),
            onSubmitted: (_) => _init(),
          ),
          if (_error != null) ...[
            const SizedBox(height: 12),
            AppInlineMessage(_error!),
          ],
        ],
      ),
    );
  }
}
