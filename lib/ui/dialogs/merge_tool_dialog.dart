import 'package:material_ui/material_ui.dart';
import 'package:smart_vcs_kit/smart_vcs_kit.dart';

import '../../state/git_controller.dart';

/// Lets the user pick or enter the external merge tool command. Returns the
/// saved command, or null when cancelled or cleared.
Future<String?> showMergeToolDialog(
  BuildContext context,
  GitController controller,
) {
  return showDialog<String>(
    context: context,
    builder: (_) => _MergeToolDialog(controller: controller),
  );
}

class _MergeToolDialog extends StatefulWidget {
  const _MergeToolDialog({required this.controller});
  final GitController controller;

  @override
  State<_MergeToolDialog> createState() => _MergeToolDialogState();
}

class _MergeToolDialogState extends State<_MergeToolDialog> {
  late final TextEditingController _ctrl = TextEditingController(
    text: widget.controller.mergeToolCommand ?? '',
  );

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  String? get _problem {
    final t = _ctrl.text.trim();
    if (t.isEmpty) return null;
    if (!t.contains('{merged}') && !t.contains('%merged')) {
      return 'The command must contain {merged}: the file the tool writes '
          'the result to.';
    }
    return null;
  }

  Future<void> _save() async {
    final t = _ctrl.text.trim();
    widget.controller.setMergeToolCommand(t.isEmpty ? null : t);
    if (mounted) Navigator.pop(context, t.isEmpty ? null : t);
  }

  @override
  Widget build(BuildContext context) {
    final problem = _problem;
    return AppDialog(
      title: 'External Merge Tool',
      subtitle: 'Used by "External Tool" in the conflict resolver',
      icon: Icons.tune,
      width: 560,
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: problem == null ? _save : null,
          child: const Text('Save'),
        ),
      ],
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final preset in MergeToolPreset.all)
                ActionChip(
                  label: Text(preset.name),
                  onPressed: () => setState(() => _ctrl.text = preset.command),
                ),
            ],
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _ctrl,
            style: AppTheme.monoStyle(fontSize: 12.5),
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(
              labelText: 'Command line',
              hintText: 'meld {mine} {base} {theirs} --output {merged}',
            ),
          ),
          const SizedBox(height: 8),
          if (problem != null) ...[
            AppInlineMessage(problem),
            const SizedBox(height: 8),
          ],
          const AppInlineMessage(
            'Placeholders: {base} common ancestor, {mine} our version (:2:), '
            '{theirs} incoming version (:3:), {merged} the conflicted file '
            'to write. Quote nothing: paths with spaces are passed safely. '
            'The tool must stay open until you finish (e.g. "code --wait").',
            kind: AppMessageKind.info,
          ),
        ],
      ),
    );
  }
}
