import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:smart_vcs_kit/smart_vcs_kit.dart';

import '../../state/git_controller.dart';

class WorkspaceTabBar extends StatelessWidget {
  const WorkspaceTabBar({
    super.key,
    required this.controller,
    required this.onNewTab,
  });

  final GitController controller;
  final VoidCallback onNewTab;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tabs = controller.tabs;

    return Container(
      height: 36,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        border: Border(bottom: BorderSide(color: theme.dividerColor)),
      ),
      child: Row(
        children: [
          Expanded(
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: tabs.length,
              separatorBuilder: (_, _) => const SizedBox(width: 4),
              itemBuilder: (context, i) {
                final tab = tabs[i];
                final selected = i == controller.activeIndex;
                return _TabPill(
                  label: tab.name,
                  branch: tab.branchStatus.displayBranch,
                  selected: selected,
                  onTap: () => controller.setActiveTab(i),
                  onClose: () => controller.closeTab(i),
                );
              },
            ),
          ),
          IconButton(
            tooltip: 'New Tab',
            icon: const Icon(Icons.add, size: 17),
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints.tightFor(width: 28, height: 28),
            onPressed: onNewTab,
          ),
        ],
      ),
    );
  }
}

class _TabPill extends StatelessWidget {
  const _TabPill({
    required this.label,
    required this.branch,
    required this.selected,
    required this.onTap,
    required this.onClose,
  });

  final String label;
  final String branch;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final primary = theme.colorScheme.primary;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Listener(
        onPointerDown: (event) {
          if (event.buttons == kMiddleMouseButton) onClose();
        },
        child: HoverSurface(
          onTap: onTap,
          borderRadius: BorderRadius.circular(AppRadii.control),
          color: selected ? primary.withValues(alpha: 0.14) : Colors.transparent,
          child: Container(
            padding: const EdgeInsets.only(left: 10, right: 4),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(AppRadii.control),
              border: Border.all(
                color: selected
                    ? primary.withValues(alpha: 0.45)
                    : Colors.transparent,
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.folder_outlined,
                  size: 14,
                  color: selected ? primary : null,
                ),
                const SizedBox(width: 6),
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: selected ? FontWeight.w600 : FontWeight.normal,
                    color: selected ? primary : null,
                  ),
                ),
                const SizedBox(width: 6),
                IconButton(
                  tooltip: 'Close tab',
                  icon: const Icon(Icons.close, size: 13),
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints.tightFor(
                    width: 20,
                    height: 20,
                  ),
                  onPressed: onClose,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
