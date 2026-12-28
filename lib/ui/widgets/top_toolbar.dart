import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:smart_vcs_kit/smart_vcs_kit.dart';

import '../../models/toolbar_models.dart';
import '../../services/git_service_advanced.dart';
import '../../state/git_controller.dart';
import '../dialogs/stash_dialog.dart';
import 'branch_chip.dart';

/// Callbacks behind the toolbar buttons, shared by the toolbar row
/// ([TopToolbar]) and the compact menu-bar variant ([MenuBarToolbarStrip]).
class ToolbarActions {
  const ToolbarActions({
    required this.onOpenRepository,
    required this.onClone,
    required this.onFetch,
    required this.onPull,
    required this.onPush,
    required this.onCommit,
    required this.onStageAll,
    required this.onUnstageAll,
    required this.onDiscard,
    required this.onBranch,
    required this.onMerge,
    required this.onRebase,
    required this.onStash,
    required this.onGraph,
    this.onFetchAll,
    this.onFetchPrune,
    this.onFetchOptions,
    this.onPullRebase,
    this.onPullFfOnly,
    this.onPullOptions,
    this.onPushForceWithLease,
    this.onPushTags,
    this.onPushOptions,
    this.onStashIncludeUntracked,
    this.onStashPopLatest,
    this.onStashApply,
    this.onShowStashes,
  });

  final VoidCallback onOpenRepository;
  final VoidCallback onClone;
  final VoidCallback onFetch;
  final VoidCallback onPull;
  final VoidCallback onPush;
  final VoidCallback onCommit;
  final VoidCallback onStageAll;
  final VoidCallback onUnstageAll;
  final VoidCallback onDiscard;
  final VoidCallback onBranch;
  final VoidCallback onMerge;
  final VoidCallback onRebase;
  final VoidCallback onStash;
  final VoidCallback onGraph;
  final VoidCallback? onFetchAll;
  final VoidCallback? onFetchPrune;
  final VoidCallback? onFetchOptions;
  final VoidCallback? onPullRebase;
  final VoidCallback? onPullFfOnly;
  final VoidCallback? onPullOptions;
  final VoidCallback? onPushForceWithLease;
  final VoidCallback? onPushTags;
  final VoidCallback? onPushOptions;
  final VoidCallback? onStashIncludeUntracked;
  final VoidCallback? onStashPopLatest;
  final VoidCallback? onStashApply;
  final VoidCallback? onShowStashes;
}

/// Whether the Stage All button currently offers the reverse, as the file
/// table's select-all tick does once everything is staged.
bool _offersUnstageAll(ToolbarItem item, GitController controller) =>
    item == ToolbarItem.stageAll &&
    (controller.activeTab?.allChangesStaged ?? false);

/// Caption, longer name and icon for a toolbar [item] in its current state.
(String, String, IconData) _toolbarItemFace(
  ToolbarItem item,
  GitController controller,
) => _offersUnstageAll(item, controller)
    ? (
        'Unstage All',
        'Unstage All',
        Icons.indeterminate_check_box_outlined,
      )
    : (item.label, item.menuLabel, item.icon);

/// The names of the files at [paths], one per line. A tooltip has no room for
/// a long list, so that ends with how many more there are.
String _fileNames(Set<String> paths) {
  const max = 10;
  return [
    ...paths.take(max).map(p.basename),
    if (paths.length > max) '… and ${paths.length - max} more',
  ].join('\n');
}

/// Tooltip and (possibly disabled) action for a toolbar [item].
(String, VoidCallback?) describeToolbarItem(
  ToolbarItem item,
  GitController controller,
  ToolbarActions a,
) {
  final tab = controller.activeTab;
  final ready = tab != null && !tab.isBusy;
  final hasSelection = tab != null && tab.selectedPaths.isNotEmpty;
  final hasDirty = tab != null && tab.files.any((f) => !f.isIgnored);
  return switch (item) {
    ToolbarItem.openRepository => (
      'Open one or more Git repositories',
      a.onOpenRepository,
    ),
    ToolbarItem.clone => ('Clone a remote Git repository', a.onClone),
    ToolbarItem.refresh => (
      'Refresh repository status',
      ready ? controller.refreshActive : null,
    ),
    ToolbarItem.fetch => ('Fetch from remote', ready ? a.onFetch : null),
    ToolbarItem.pull => ('Pull from remote', ready ? a.onPull : null),
    ToolbarItem.push => ('Push to remote', ready ? a.onPush : null),
    ToolbarItem.commit => ('Commit staged changes', ready ? a.onCommit : null),
    ToolbarItem.stageAll when _offersUnstageAll(item, controller) => (
      'All changes are staged. Click to unstage them',
      ready ? a.onUnstageAll : null,
    ),
    ToolbarItem.stageAll => (
      'Stage all changes',
      ready && hasDirty ? a.onStageAll : null,
    ),
    ToolbarItem.discard => (
      hasSelection
          ? 'Discard selected file changes:\n${_fileNames(tab.selectedPaths)}'
          : 'Discard selected file changes',
      ready && hasSelection ? a.onDiscard : null,
    ),
    ToolbarItem.branch => ('Switch or create branch', ready ? a.onBranch : null),
    ToolbarItem.merge => ('Merge a branch into HEAD', ready ? a.onMerge : null),
    ToolbarItem.rebase => (
      'Rebase current branch',
      ready ? a.onRebase : null,
    ),
    ToolbarItem.stash => ('Stash or pop changes', ready ? a.onStash : null),
    ToolbarItem.graph => (
      'Toggle commit log and graph view (Ctrl+G)',
      tab != null ? a.onGraph : null,
    ),
  };
}

Color? _accent(ToolbarItem item, ThemeData theme) => switch (item) {
  ToolbarItem.commit || ToolbarItem.push => theme.colorScheme.primary,
  _ => null,
};

List<Widget> _splitMenuItems(
  ToolbarItem item,
  ToolbarActions a,
  BuildContext context,
  GitController controller,
) {
  final tab = controller.activeTab;
  return switch (item) {
    ToolbarItem.fetch => [
      ContextMenuItem(
        label: 'Fetch Default',
        icon: Icons.sync_outlined,
        onPressed: a.onFetch,
      ),
      if (a.onFetchAll != null)
        ContextMenuItem(
          label: 'Fetch All Remotes',
          icon: Icons.cloud_sync_outlined,
          onPressed: a.onFetchAll,
        ),
      if (a.onFetchPrune != null)
        ContextMenuItem(
          label: 'Fetch & Prune',
          icon: Icons.cleaning_services_outlined,
          onPressed: a.onFetchPrune,
        ),
      if (a.onFetchOptions != null) ...[
        const MenuSeparator(),
        ContextMenuItem(
          label: 'Fetch Options…',
          icon: Icons.tune,
          onPressed: a.onFetchOptions,
        ),
      ],
    ],
    ToolbarItem.pull => [
      ContextMenuItem(
        label: 'Pull (Default)',
        icon: Icons.download_outlined,
        onPressed: a.onPull,
      ),
      if (a.onPullRebase != null)
        ContextMenuItem(
          label: 'Pull with Rebase',
          icon: Icons.linear_scale,
          onPressed: a.onPullRebase,
        ),
      if (a.onPullFfOnly != null)
        ContextMenuItem(
          label: 'Pull Fast-Forward Only',
          icon: Icons.fast_forward_outlined,
          onPressed: a.onPullFfOnly,
        ),
      if (a.onPullOptions != null) ...[
        const MenuSeparator(),
        ContextMenuItem(
          label: 'Pull Options…',
          icon: Icons.tune,
          onPressed: a.onPullOptions,
        ),
      ],
    ],
    ToolbarItem.push => [
      ContextMenuItem(
        label: 'Push (Default)',
        icon: Icons.upload_outlined,
        onPressed: a.onPush,
      ),
      if (a.onPushTags != null)
        ContextMenuItem(
          label: 'Push Tags',
          icon: Icons.local_offer_outlined,
          onPressed: a.onPushTags,
        ),
      if (a.onPushForceWithLease != null)
        ContextMenuItem(
          label: 'Force Push with Lease…',
          icon: Icons.warning_amber_rounded,
          onPressed: a.onPushForceWithLease,
        ),
      if (a.onPushOptions != null) ...[
        const MenuSeparator(),
        ContextMenuItem(
          label: 'Push Options…',
          icon: Icons.tune,
          onPressed: a.onPushOptions,
        ),
      ],
    ],
    ToolbarItem.stash => [
      ContextMenuItem(
        label: 'Stash',
        icon: Icons.inventory_2_outlined,
        onPressed: a.onStash,
      ),
      ContextMenuItem(
        label: 'Stash including untracked',
        icon: Icons.add_box_outlined,
        onPressed: a.onStashIncludeUntracked ??
            (tab == null
                ? null
                : () => controller.runCommand(
                    tab,
                    () => controller.gitService.stashPush(
                      tab.repoRoot,
                      includeUntracked: true,
                    ),
                  )),
      ),
      const MenuSeparator(),
      ContextMenuItem(
        label: 'Pop latest',
        icon: Icons.unarchive_outlined,
        onPressed: a.onStashPopLatest ??
            (tab == null
                ? null
                : () => controller.runCommand(
                    tab,
                    () => controller.gitService.stashPop(tab.repoRoot, index: 0),
                  )),
      ),
      ContextMenuItem(
        label: 'Apply…',
        icon: Icons.playlist_add_check_outlined,
        onPressed: a.onStashApply ??
            (tab == null
                ? null
                : () => controller.runCommand(
                    tab,
                    () => controller.gitService.stashApply(tab.repoRoot, 0),
                  )),
      ),
      const MenuSeparator(),
      ContextMenuItem(
        label: 'Show stashes',
        icon: Icons.list_alt_outlined,
        onPressed: a.onShowStashes ??
            (tab == null
                ? null
                : () => StashDialog.show(
                    context,
                    controller: controller,
                    tab: tab,
                  )),
      ),
    ],
    _ => const [],
  };
}

/// The visible toolbar buttons as they are right now.
List<ToolbarEntry> toolbarEntries(
  BuildContext context,
  GitController controller,
  ToolbarActions actions,
) => [
  for (final item in ToolbarItem.values)
    if (controller.isToolbarItemVisible(item))
      () {
        final (tooltip, onPressed) = describeToolbarItem(
          item,
          controller,
          actions,
        );
        final (label, name, icon) = _toolbarItemFace(item, controller);
        return ToolbarEntry(
          group: item.group,
          icon: icon,
          label: label,
          name: name,
          tooltip: tooltip,
          onPressed: onPressed,
          selected:
              item == ToolbarItem.graph &&
              (controller.activeTab?.showLogView ?? false),
          accentColor: _accent(item, Theme.of(context)),
          dropdownItems: _splitMenuItems(item, actions, context, controller),
        );
      }(),
];

/// Main action toolbar shown as its own row. Which buttons appear, and
/// whether labels are shown, is configurable (right-click the toolbar,
/// View > Toolbar, or Settings); it can also move onto the menu bar
/// ([MenuBarToolbarStrip]) or be turned off.
class TopToolbar extends StatelessWidget {
  const TopToolbar({
    super.key,
    required this.controller,
    required this.actions,
  });

  final GitController controller;
  final ToolbarActions actions;

  @override
  Widget build(BuildContext context) {
    final tab = controller.activeTab;
    return AppToolbar(
      entries: toolbarEntries(context, controller, actions),
      showLabels: controller.toolbarStyle != ToolbarStyle.iconsOnly,
      onCustomize: (position) =>
          showToolbarCustomizeMenu(context, controller, position),
      trailing: tab == null
          ? null
          : BranchChip(controller: controller, tab: tab),
    );
  }
}

/// Toolbar buttons as compact icons on the menu bar row.
class MenuBarToolbarStrip extends StatelessWidget {
  const MenuBarToolbarStrip({
    super.key,
    required this.controller,
    required this.actions,
  });

  final GitController controller;
  final ToolbarActions actions;

  @override
  Widget build(BuildContext context) => CompactToolbarStrip(
    entries: toolbarEntries(context, controller, actions),
    onCustomize: (position) =>
        showToolbarCustomizeMenu(context, controller, position),
  );
}

/// Context menu for showing/hiding toolbar buttons, choosing where the
/// toolbar goes, switching the label style, or hiding it altogether.
void showToolbarCustomizeMenu(
  BuildContext context,
  GitController controller,
  Offset globalPosition,
) {
  final inMenuBar = controller.toolbarInMenuBar;
  ContextMenuHost.maybeOf(context)?.show(globalPosition, [
    for (final item in ToolbarItem.values)
      ContextMenuItem(
        label: item.menuLabel,
        checked: controller.isToolbarItemVisible(item),
        onPressed: () => controller.toggleToolbarItem(item),
      ),
    const MenuSeparator(),
    for (final placement in ToolbarPlacement.values)
      ContextMenuItem(
        label: placement == ToolbarPlacement.menuBar
            ? 'Show in Menu Bar'
            : 'Show as Own Row',
        checked: controller.toolbarPlacement == placement,
        onPressed: () => controller.setToolbarPlacement(placement),
      ),
    // Captions only exist on the toolbar row; the menu bar is icon-only.
    if (!inMenuBar) ...[
      const MenuSeparator(),
      for (final style in ToolbarStyle.values)
        ContextMenuItem(
          label: style.label,
          checked: controller.toolbarStyle == style,
          onPressed: () => controller.setToolbarStyle(style),
        ),
    ],
    const MenuSeparator(),
    ContextMenuItem(
      label: 'Reset Toolbar',
      icon: Icons.restore,
      onPressed: controller.resetToolbar,
    ),
    ContextMenuItem(
      label: 'Hide Toolbar',
      icon: Icons.visibility_off_outlined,
      onPressed: () => controller.setToolbarVisible(false),
    ),
  ]);
}

/// Chip showing the working copy's branch (trunk, branch or tag name).
/// Clicking it opens Branch / Tag / Switch / Merge; hovering shows the URL.
class BranchBadge extends StatelessWidget {
  const BranchBadge({
    super.key,
    required this.name,
    this.url,
    this.onPressed,
    this.compact = false,
  });

  final String name;
  final String? url;
  final VoidCallback? onPressed;

  /// Smaller variant for the title bar.
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;
    final radius = BorderRadius.circular(compact ? 7 : 9);
    final tooltip = [
      'Branch: $name',
      if (url != null && url!.isNotEmpty) url!,
      if (onPressed != null) 'Click to branch, tag, switch or merge',
    ].join('\n');
    return Tooltip(
      message: tooltip,
      waitDuration: const Duration(milliseconds: 500),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          key: const Key('branch_badge'),
          onTap: onPressed,
          borderRadius: radius,
          child: Ink(
            padding: EdgeInsets.symmetric(
              horizontal: compact ? 7 : 8,
              vertical: compact ? 2 : 4,
            ),
            decoration: BoxDecoration(
              color: primary.withValues(alpha: 0.12),
              borderRadius: radius,
              border: Border.all(color: primary.withValues(alpha: 0.35)),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.alt_route, size: compact ? 12 : 13, color: primary),
                const SizedBox(width: 5),
                ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: compact ? 180 : 220),
                  child: Text(
                    name,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: compact ? 11 : 11.5,
                      fontWeight: FontWeight.w600,
                      color: primary,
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
