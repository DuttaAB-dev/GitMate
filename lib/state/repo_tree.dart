import 'package:path/path.dart' as p;

import '../models/git_models.dart';

/// Node in the left-hand repository directory tree.
class RepoTreeNode {
  RepoTreeNode({
    required this.name,
    required this.relativePath,
    List<RepoTreeNode>? children,
    this.dirtyCount = 0,
    this.conflictCount = 0,
    this.directEntry,
  }) : children = children ?? [];

  final String name;
  final String relativePath; // '' for root
  final List<RepoTreeNode> children;
  int dirtyCount;
  int conflictCount;
  GitFileStatus? directEntry;

  /// Backwards-compatible alias for [relativePath].
  String get relPath => relativePath;
  bool get isRoot => relativePath.isEmpty;
  bool get hasChanges => dirtyCount > 0 || conflictCount > 0;
}

class RepoTreeBuilder {
  const RepoTreeBuilder._();

  /// Builds a directory tree from [files] and optional [knownDirectoryPaths]
  /// (relative paths with `/` separators).
  static RepoTreeNode build({
    required String rootName,
    required List<GitFileStatus> files,
    Iterable<String> knownDirectoryPaths = const [],
  }) {
    final nodesByPath = <String, RepoTreeNode>{};
    final root = RepoTreeNode(
      name: rootName,
      relativePath: '',
      children: [],
    );
    nodesByPath[''] = root;

    RepoTreeNode ensureDir(String relDir) {
      final norm = relDir.replaceAll('\\', '/');
      if (norm.isEmpty || norm == '.') return root;
      final existing = nodesByPath[norm];
      if (existing != null) return existing;

      final parts = norm.split('/').where((s) => s.isNotEmpty).toList();
      var currentPath = '';
      var parent = root;
      for (final part in parts) {
        currentPath = currentPath.isEmpty ? part : '$currentPath/$part';
        var node = nodesByPath[currentPath];
        if (node == null) {
          node = RepoTreeNode(
            name: part,
            relativePath: currentPath,
            children: [],
          );
          nodesByPath[currentPath] = node;
          parent.children.add(node);
        }
        parent = node;
      }
      return parent;
    }

    for (final dirPath in knownDirectoryPaths) {
      ensureDir(dirPath);
    }

    for (final file in files) {
      final normPath = file.path.replaceAll('\\', '/');
      final parentDir = p.posix.dirname(normPath);
      final targetDir = parentDir == '.' ? '' : parentDir;
      ensureDir(targetDir);

      final isConflict = file.isConflicted;
      final isDirty = file.displayKind.isDirty;
      if (isConflict || isDirty) {
        // Propagate counts up to root
        var walk = targetDir;
        while (true) {
          final node = nodesByPath[walk];
          if (node != null) {
            if (isConflict) {
              node.conflictCount++;
            } else if (isDirty) {
              node.dirtyCount++;
            }
          }
          if (walk.isEmpty) break;
          final idx = walk.lastIndexOf('/');
          walk = idx == -1 ? '' : walk.substring(0, idx);
        }
      }
    }

    void sortRecursive(RepoTreeNode node) {
      node.children.sort(
        (a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
      );
      for (final child in node.children) {
        sortRecursive(child);
      }
    }

    sortRecursive(root);
    return root;
  }
}

/// Builds a directory tree with recursive dirty/conflict counts from [files]
/// and optional [knownDirectoryPaths].
RepoTreeNode buildRepoTree(
  String rootName,
  List<GitFileStatus> files, {
  Iterable<String> knownDirectoryPaths = const [],
}) => RepoTreeBuilder.build(
  rootName: rootName,
  files: files,
  knownDirectoryPaths: knownDirectoryPaths,
);
