import 'package:material_ui/material_ui.dart';
import 'package:smart_vcs_kit/smart_vcs_kit.dart';

import '../../state/git_controller.dart';
import '../../state/repo_tree.dart';

/// Directory tree sidebar with recursive dirty-count badges, "changed only"
/// filter, and recursive/direct toggle.
class DirectoryTreePane extends StatefulWidget {
  const DirectoryTreePane({
    super.key,
    required this.controller,
    required this.tab,
  });

  final GitController controller;
  final RepoTabState tab;

  @override
  State<DirectoryTreePane> createState() => _DirectoryTreePaneState();
}

class _DirectoryTreePaneState extends State<DirectoryTreePane> {
  final Set<String> _collapsed = {};
  bool _changedOnly = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tab = widget.tab;
    final tree = buildRepoTree(tab.name, tab.files);

    final rows = <(RepoTreeNode, int, bool)>[];
    void walk(RepoTreeNode node, int depth) {
      if (_changedOnly && node.relPath.isNotEmpty && node.dirtyCount == 0) {
        return;
      }
      final visibleChildren = _changedOnly
          ? node.children.where((c) => c.dirtyCount > 0).toList()
          : node.children;
      final hasChildren = visibleChildren.isNotEmpty;
      rows.add((node, depth, hasChildren));
      if (hasChildren && !_collapsed.contains(node.relPath)) {
        for (final child in visibleChildren) {
          walk(child, depth + 1);
        }
      }
    }

    walk(tree, 0);

    return Column(
      children: [
        Container(
          height: 28,
          padding: const EdgeInsets.symmetric(horizontal: 6),
          decoration: BoxDecoration(
            color: theme.colorScheme.surface,
            border: Border(bottom: BorderSide(color: theme.dividerColor)),
          ),
          child: Row(
            children: [
              const Text(
                'Folders',
                style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600),
              ),
              const Spacer(),
              Tooltip(
                message: tab.includeSubdirectories
                    ? 'Showing files in subfolders (click for direct only)'
                    : 'Showing direct children only (click for recursive)',
                child: IconButton(
                  icon: Icon(
                    tab.includeSubdirectories
                        ? Icons.account_tree_outlined
                        : Icons.folder_open_outlined,
                    size: 14,
                    color: tab.includeSubdirectories
                        ? theme.colorScheme.primary
                        : null,
                  ),
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints.tightFor(
                    width: 24,
                    height: 24,
                  ),
                  onPressed: () =>
                      widget.controller.toggleIncludeSubdirectories(tab),
                ),
              ),
              Tooltip(
                message: _changedOnly
                    ? 'Show all folders'
                    : 'Show changed folders only',
                child: IconButton(
                  icon: Icon(
                    _changedOnly
                        ? Icons.filter_alt
                        : Icons.filter_alt_outlined,
                    size: 14,
                    color: _changedOnly ? theme.colorScheme.primary : null,
                  ),
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints.tightFor(
                    width: 24,
                    height: 24,
                  ),
                  onPressed: () =>
                      setState(() => _changedOnly = !_changedOnly),
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: ListView.builder(
            itemCount: rows.length,
            itemBuilder: (context, i) {
              final (node, depth, hasChildren) = rows[i];
              final selected = node.relPath == tab.selectedDirPath;
              final collapsed = _collapsed.contains(node.relPath);
              final primary = theme.colorScheme.primary;
              return HoverSurface(
                onTap: () =>
                    widget.controller.selectDirectory(tab, node.relPath),
                color: selected
                    ? primary.withValues(alpha: 0.14)
                    : Colors.transparent,
                child: SizedBox(
                  height: 26,
                  child: Padding(
                    padding: EdgeInsets.only(
                      left: 4.0 + depth * 12,
                      right: 8,
                    ),
                    child: Row(
                      children: [
                        if (hasChildren)
                          GestureDetector(
                            onTap: () {
                              setState(() {
                                if (collapsed) {
                                  _collapsed.remove(node.relPath);
                                } else {
                                  _collapsed.add(node.relPath);
                                }
                              });
                            },
                            child: SizedBox(
                              width: 16,
                              height: 16,
                              child: Icon(
                                collapsed
                                    ? Icons.chevron_right
                                    : Icons.expand_more,
                                size: 14,
                              ),
                            ),
                          )
                        else
                          const SizedBox(width: 16),
                        const SizedBox(width: 2),
                        Icon(
                          selected
                              ? Icons.folder_open_outlined
                              : Icons.folder_outlined,
                          size: 14,
                          color: selected ? primary : null,
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            node.name,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: selected
                                  ? FontWeight.w600
                                  : FontWeight.normal,
                              color: selected ? primary : null,
                            ),
                          ),
                        ),
                        if (node.dirtyCount > 0)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 5,
                              vertical: 1,
                            ),
                            decoration: BoxDecoration(
                              color: primary.withValues(alpha: 0.16),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              '${node.dirtyCount}',
                              style: TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w600,
                                color: primary,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}
