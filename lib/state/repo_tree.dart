import 'package:path/path.dart' as p;

import '../models/git_models.dart';

/// Directory tree node with recursive dirty & conflict counts for the left sidebar.
class RepoTreeNode {
  RepoTreeNode({
    required this.name,
    required this.relativePath,
    this.dirtyCount = 0,
    this.conflictCount = 0,
    List<RepoTreeNode>? children,
  }) : children = children ?? [];

  final String name;
  final String relativePath;
  int dirtyCount;
  int conflictCount;
  final List<RepoTreeNode> children;

  /// Backwards-compatible alias for [relativePath].
  String get relPath => relativePath;
  bool get isRoot => relativePath.isEmpty;
  bool get hasChanges => dirtyCount > 0 || conflictCount > 0;
}

/// Builds a directory tree with recursive dirty/conflict counts from [files].
RepoTreeNode buildRepoTree(String rootName, List<GitFileStatus> files) {
  final root = RepoTreeNode(name: rootName, relativePath: '');
  final byPath = <String, RepoTreeNode>{'': root};

  for (final file in files) {
    final isConflict = file.isConflicted;
    final isDirty = file.displayKind.isDirty;
    final dir = p.posix.dirname(file.path.replaceAll('\\', '/'));

    void bump(RepoTreeNode node) {
      if (isConflict) {
        node.conflictCount++;
      } else if (isDirty) {
        node.dirtyCount++;
      }
    }

    bump(root);
    if (dir == '.' || dir.isEmpty) continue;

    final segments = dir.split('/').where((s) => s.isNotEmpty).toList();
    var currentPath = '';
    var parent = root;

    for (final seg in segments) {
      currentPath = currentPath.isEmpty ? seg : '$currentPath/$seg';
      var node = byPath[currentPath];
      if (node == null) {
        node = RepoTreeNode(name: seg, relativePath: currentPath);
        byPath[currentPath] = node;
        parent.children.add(node);
      }
      bump(node);
      parent = node;
    }
  }

  void sortNode(RepoTreeNode node) {
    node.children.sort(
      (a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
    );
    for (final child in node.children) {
      sortNode(child);
    }
  }

  sortNode(root);
  return root;
}
