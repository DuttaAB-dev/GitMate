import 'package:material_ui/material_ui.dart';

import 'git_models.dart';

enum GraphEdgeKind {
  /// Vertical pass-through line from top to bottom in the same lane.
  pass,

  /// Incoming lane line merging into the commit node from above.
  mergeIn,

  /// Outgoing line from the commit node to a parent lane below.
  branchOut,

  /// Straight line from the commit node down to its first parent.
  parent,
}

class GraphEdge {
  const GraphEdge({
    required this.fromCol,
    required this.toCol,
    required this.kind,
    required this.colorIndex,
  });

  final int fromCol;
  final int toCol;
  final GraphEdgeKind kind;
  final int colorIndex;
}

class GraphRow {
  const GraphRow({
    required this.commit,
    required this.column,
    required this.colorIndex,
    required this.laneCount,
    required this.edges,
  });

  final GitCommit commit;
  final int column;
  final int colorIndex;
  final int laneCount;
  final List<GraphEdge> edges;
}

/// Computes commit graph lane assignments and edges for commits ordered in
/// `--topo-order` or `--date-order`.
List<GraphRow> computeCommitGraph(List<GitCommit> commits) {
  final lanes = <String?>[];
  final laneColors = <int>[];
  var nextColor = 0;

  int ensureLane(String sha) {
    final existing = lanes.indexOf(sha);
    if (existing >= 0) return existing;
    final free = lanes.indexOf(null);
    if (free >= 0) {
      lanes[free] = sha;
      laneColors[free] = nextColor++;
      return free;
    }
    lanes.add(sha);
    laneColors.add(nextColor++);
    return lanes.length - 1;
  }

  final rows = <GraphRow>[];

  for (final commit in commits) {
    final edges = <GraphEdge>[];

    // 1. Find all lanes expecting this commit's SHA.
    final matching = <int>[];
    for (var i = 0; i < lanes.length; i++) {
      if (lanes[i] == commit.sha) matching.add(i);
    }

    int col;
    int colColor;
    if (matching.isNotEmpty) {
      col = matching.first;
      colColor = laneColors[col];
    } else {
      final free = lanes.indexOf(null);
      if (free >= 0) {
        col = free;
        colColor = nextColor++;
        lanes[col] = commit.sha;
        laneColors[col] = colColor;
      } else {
        col = lanes.length;
        colColor = nextColor++;
        lanes.add(commit.sha);
        laneColors.add(colColor);
      }
    }

    // Track pass-through lanes active before updating for this commit.
    for (var i = 0; i < lanes.length; i++) {
      final expected = lanes[i];
      if (expected == null) continue;
      if (i == col) continue;
      if (matching.contains(i)) {
        // 2. Other lanes expecting the same SHA merge into `col` and free up.
        edges.add(
          GraphEdge(
            fromCol: i,
            toCol: col,
            kind: GraphEdgeKind.mergeIn,
            colorIndex: laneColors[i],
          ),
        );
        lanes[i] = null;
      } else {
        edges.add(
          GraphEdge(
            fromCol: i,
            toCol: i,
            kind: GraphEdgeKind.pass,
            colorIndex: laneColors[i],
          ),
        );
      }
    }

    // If this commit was expected from above, draw incoming vertical edge into node.
    if (matching.isNotEmpty) {
      edges.add(
        GraphEdge(
          fromCol: col,
          toCol: col,
          kind: GraphEdgeKind.mergeIn,
          colorIndex: colColor,
        ),
      );
    }

    // 3. First parent takes over `col` (or converges into an existing lane).
    if (commit.parents.isEmpty) {
      lanes[col] = null;
    } else {
      final firstParent = commit.parents.first;
      final existingFirst = lanes.indexOf(firstParent);
      if (existingFirst >= 0 && existingFirst < col) {
        // Converge rightward commit back into the leftward trunk lane.
        lanes[col] = null;
        edges.add(
          GraphEdge(
            fromCol: col,
            toCol: existingFirst,
            kind: GraphEdgeKind.branchOut,
            colorIndex: colColor,
          ),
        );
      } else {
        if (existingFirst > col) {
          // Keep the first-parent trunk in this smaller lane; pull the
          // existing lane expecting `firstParent` into `col`.
          lanes[existingFirst] = null;
          edges.add(
            GraphEdge(
              fromCol: existingFirst,
              toCol: col,
              kind: GraphEdgeKind.branchOut,
              colorIndex: laneColors[existingFirst],
            ),
          );
        }
        lanes[col] = firstParent;
        edges.add(
          GraphEdge(
            fromCol: col,
            toCol: col,
            kind: GraphEdgeKind.parent,
            colorIndex: colColor,
          ),
        );
      }

      // 4. Further parents reuse a lane expecting them or allocate a new one.
      for (var pIdx = 1; pIdx < commit.parents.length; pIdx++) {
        final parentSha = commit.parents[pIdx];
        final targetLane = ensureLane(parentSha);
        edges.add(
          GraphEdge(
            fromCol: col,
            toCol: targetLane,
            kind: GraphEdgeKind.branchOut,
            colorIndex: laneColors[targetLane],
          ),
        );
      }
    }

    // Trim trailing empty lanes so width stays compact.
    while (lanes.isNotEmpty && lanes.last == null) {
      lanes.removeLast();
      laneColors.removeLast();
    }

    final maxColInEdges = edges.fold<int>(
      col,
      (m, e) => [m, e.fromCol, e.toCol].reduce((a, b) => a > b ? a : b),
    );
    final laneCount = (lanes.length > maxColInEdges + 1)
        ? lanes.length
        : maxColInEdges + 1;

    rows.add(
      GraphRow(
        commit: commit,
        column: col,
        colorIndex: colColor,
        laneCount: laneCount,
        edges: edges,
      ),
    );
  }

  return rows;
}

/// Lane colour palette whose first colour is the theme accent (green).
List<Color> graphLanePalette(ThemeData theme) {
  final isDark = theme.brightness == Brightness.dark;
  return [
    theme.colorScheme.primary, // lane 0: accent green
    isDark ? const Color(0xFF58A6FF) : const Color(0xFF0969DA),
    isDark ? const Color(0xFFBC8CFF) : const Color(0xFF8250DF),
    isDark ? const Color(0xFFD29922) : const Color(0xFF9A6700),
    isDark ? const Color(0xFF39C5CF) : const Color(0xFF1B7C83),
    isDark ? const Color(0xFFF778BA) : const Color(0xFFBF3989),
    isDark ? const Color(0xFFF85149) : const Color(0xFFCF222E),
    isDark ? const Color(0xFFA5D6FF) : const Color(0xFF218BFF),
  ];
}
