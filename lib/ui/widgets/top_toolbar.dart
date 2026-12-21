import 'package:material_ui/material_ui.dart';
import 'package:smart_vcs_kit/smart_vcs_kit.dart';

import '../../models/toolbar_models.dart';
import '../../state/git_controller.dart';

class TopToolbar extends StatelessWidget {
  const TopToolbar({
    super.key,
    required this.controller,
    required this.onItemPressed,
  });

  final GitController controller;
  final void Function(ToolbarItem item) onItemPressed;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final showLabels = controller.toolbarStyle == ToolbarStyle.iconAndLabel;
    final hasRepo = controller.activeTab != null;

    Widget button(ToolbarItem item) {
      final enabled =
          item == ToolbarItem.openRepository ||
          item == ToolbarItem.clone ||
          hasRepo;
      return HoverSurface(
        onTap: enabled ? () => onItemPressed(item) : null,
        borderRadius: BorderRadius.circular(AppRadii.control),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          child: Opacity(
            opacity: enabled ? 1.0 : 0.4,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(item.icon, size: 16),
                if (showLabels) ...[
                  const SizedBox(width: 5),
                  Text(item.label, style: const TextStyle(fontSize: 12)),
                ],
              ],
            ),
          ),
        ),
      );
    }

    int? lastGroup;
    final children = <Widget>[];
    for (final item in ToolbarItem.values) {
      if (lastGroup != null && lastGroup != item.group) {
        children.add(
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 6),
            child: SizedBox(height: 18, child: VerticalDivider(width: 1)),
          ),
        );
      }
      children.add(button(item));
      lastGroup = item.group;
    }

    return Container(
      height: 36,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        border: Border(bottom: BorderSide(color: theme.dividerColor)),
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(children: children),
      ),
    );
  }
}
