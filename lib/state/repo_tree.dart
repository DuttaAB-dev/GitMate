import 'package:path/path.dart' as p;

import '../models/git_models.dart';

/// Directory tree node with dirty file counts for the left sidebar.
class RepoTreeNode {
  RepoTreeNode({
    required this.name,
    required this.relPath,
    this.dirtyCount = 0,
    List<RepoTreeNode>? children,
  }) : children = children ?? [];

  final String name;
  final String relPath;
  int dirtyCount;
  final List<RepoTreeNode> children;
}

/// Builds a directory tree with recursive dirty-file counts from [files].
RepoTreeNode buildRepoTree(String rootName, List<GitFileStatus> files) {
  final root = RepoTreeNode(name: rootName, relPath: '');
  final byPath = <String, RepoTreeNode>{'': root};

  for (final file in files) {
    final isDirty = file.displayKind.isDirty;
    final dir = p.posix.dirname(file.path.replaceAll('\\', '/'));
    if (dir == '.' || dir.isEmpty) {
      if (isDirty) root.dirtyCount++;
      continue;
    }

    final segments = dir.split('/').where((s) => s.isNotEmpty).toList();
    var currentPath = '';
    var parent = root;
    if (isDirty) root.dirtyCount++;

    for (final seg in segments) {
      currentPath = currentPath.isEmpty ? seg : '$currentPath/$seg';
      var node = byPath[currentPath];
      if (node == null) {
        node = RepoTreeNode(name: seg, relPath: currentPath);
        byPath[currentPath] = node;
        parent.children.add(node);
      }
      if (isDirty) node.dirtyCount++;
      parent = node;
    }
  }

  void sortNode(RepoTreeNode node) {
    node.children.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    for (final child in node.children) {
      sortNode(child);
    }
  }

  sortNode(root);
  return root;
}
