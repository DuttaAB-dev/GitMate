import 'package:material_ui/material_ui.dart';
import 'package:smart_vcs_kit/smart_vcs_kit.dart';

import '../../models/git_models.dart';
import '../../services/git_service_advanced.dart';
import '../../state/git_controller.dart';

/// Wizard to start `git bisect` or inspect bisect progress/log.
class BisectDialog extends StatefulWidget {
  const BisectDialog({
    super.key,
    required this.controller,
    required this.tab,
    this.initialGoodSha,
  });

  final GitController controller;
  final RepoTabState tab;
  final String? initialGoodSha;

  static Future<void> show(
    BuildContext context, {
    required GitController controller,
    required RepoTabState tab,
    String? initialGoodSha,
  }) {
    return showDialog<void>(
      context: context,
      builder: (_) => BisectDialog(
        controller: controller,
        tab: tab,
        initialGoodSha: initialGoodSha,
      ),
    );
  }

  @override
  State<BisectDialog> createState() => _BisectDialogState();
}

class _BisectDialogState extends State<BisectDialog> {
  final _badCtrl = TextEditingController(text: 'HEAD');
  late final _goodCtrl = TextEditingController(
    text: widget.initialGoodSha ?? '',
  );
  List<GitCommit> _recent = const [];
  String _bisectLog = '';
  bool _running = false;
  String? _error;

  bool get _active =>
      widget.tab.operationState.kind == RepoOperationKind.bisecting;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _badCtrl.dispose();
    _goodCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final commits = await widget.controller.gitService.log(
        widget.tab.repoRoot,
        maxCount: 50,
      );
      String logText = '';
      if (_active) {
        logText = await widget.controller.gitService.bisectLog(
          widget.tab.repoRoot,
        );
      }
      if (mounted) {
        setState(() {
          _recent = commits;
          _bisectLog = logText;
        });
      }
    } catch (_) {}
  }

  Future<void> _start() async {
    final bad = _badCtrl.text.trim();
    final good = _goodCtrl.text.trim();
    if (bad.isEmpty || good.isEmpty) {
      setState(() => _error = 'Both bad and good commits/refs are required.');
      return;
    }
    setState(() {
      _running = true;
      _error = null;
    });
    try {
      final res = await widget.controller.gitService.bisectStart(
        widget.tab.repoRoot,
        bad,
        good,
      );
      await widget.controller.refreshTab(widget.tab);
      if (mounted) {
        Navigator.pop(context);
        DesktopUtils.showToast(
          context,
          res.stdout.trim().isNotEmpty
              ? res.stdout.trim().split('\n').first
              : 'Bisect started.',
        );
      }
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _running = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AppDialog(
      title: 'Git Bisect',
      subtitle: _active
          ? 'Bisect in progress'
          : 'Binary-search commit history to find when a bug appeared.',
      icon: Icons.biotech_outlined,
      width: 580,
      height: 500,
      scrollable: false,
      busy: _running,
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Close'),
        ),
        if (!_active)
          FilledButton(
            onPressed: _running ? null : _start,
            child: const Text('Start Bisect'),
          ),
      ],
      child: _active
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const AppInlineMessage(
                  'Use Good / Bad / Skip in the banner above the file table '
                  'as you test each checked-out commit.',
                  kind: AppMessageKind.info,
                ),
                const SizedBox(height: 10),
                Expanded(
                  child: Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      border: Border.all(color: theme.dividerColor),
                      borderRadius: BorderRadius.circular(AppRadii.control),
                    ),
                    child: SingleChildScrollView(
                      child: SelectableText(
                        _bisectLog.isEmpty ? '(no bisect log yet)' : _bisectLog,
                        style: AppTheme.monoStyle(fontSize: 11.5),
                      ),
                    ),
                  ),
                ),
              ],
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _badCtrl,
                        style: AppTheme.monoStyle(fontSize: 12.5),
                        decoration: const InputDecoration(
                          labelText: 'Bad commit / ref',
                          isDense: true,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextField(
                        controller: _goodCtrl,
                        autofocus: true,
                        style: AppTheme.monoStyle(fontSize: 12.5),
                        decoration: const InputDecoration(
                          labelText: 'Good commit / ref',
                          isDense: true,
                        ),
                      ),
                    ),
                  ],
                ),
                if (_error != null) ...[
                  const SizedBox(height: 8),
                  AppInlineMessage(_error!),
                ],
                const SizedBox(height: 10),
                const Text(
                  'Pick a known-good commit:',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 4),
                Expanded(
                  child: Container(
                    decoration: BoxDecoration(
                      border: Border.all(color: theme.dividerColor),
                      borderRadius: BorderRadius.circular(AppRadii.control),
                    ),
                    child: ListView.builder(
                      itemCount: _recent.length,
                      itemBuilder: (context, i) {
                        final c = _recent[i];
                        return ListTile(
                          dense: true,
                          leading: Text(
                            c.shortSha,
                            style: AppTheme.monoStyle(
                              fontSize: 11.5,
                              color: theme.colorScheme.primary,
                            ),
                          ),
                          title: Text(
                            c.subject,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 12),
                          ),
                          onTap: () => setState(() => _goodCtrl.text = c.sha),
                        );
                      },
                    ),
                  ),
                ),
              ],
            ),
    );
  }
}
