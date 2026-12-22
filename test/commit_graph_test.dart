import 'package:flutter_test/flutter_test.dart';
import 'package:smart_git_client/models/commit_graph.dart';
import 'package:smart_git_client/models/git_models.dart';

GitCommit _c(String sha, List<String> parents) => GitCommit(
  sha: sha,
  parents: parents,
  authorName: 'Test',
  authorEmail: 't@e.st',
  authorTime: null,
  committerName: 'Test',
  committerEmail: 't@e.st',
  commitTime: null,
  refs: const [],
  subject: sha,
  body: '',
);

void main() {
  test('linear history stays on lane 0', () {
    final rows = computeCommitGraph([
      _c('c3', ['c2']),
      _c('c2', ['c1']),
      _c('c1', []),
    ]);
    expect(rows.map((r) => r.column).toList(), [0, 0, 0]);
    expect(rows.every((r) => r.laneCount == 1), isTrue);
  });

  test('branch and merge allocates lane 1 and merges back', () {
    final rows = computeCommitGraph([
      _c('m', ['a2', 'b1']),
      _c('b1', ['a1']),
      _c('a2', ['a1']),
      _c('a1', []),
    ]);
    expect(rows[0].column, 0);
    expect(rows[0].edges.any((e) => e.kind == GraphEdgeKind.branchOut), isTrue);
    expect(rows[1].column, 1);
    expect(rows[2].column, 0);
    expect(rows[3].column, 0);
  });

  test('octopus merge assigns distinct lanes for all extra parents', () {
    final rows = computeCommitGraph([
      _c('m', ['p1', 'p2', 'p3']),
      _c('p3', ['root']),
      _c('p2', ['root']),
      _c('p1', ['root']),
      _c('root', []),
    ]);
    final branchOuts = rows[0].edges
        .where((e) => e.kind == GraphEdgeKind.branchOut)
        .toList();
    expect(branchOuts.length, 2);
    expect(branchOuts.map((e) => e.toCol).toSet(), {1, 2});
  });

  test('multiple roots do not collide', () {
    final rows = computeCommitGraph([
      _c('b1', []),
      _c('a2', ['a1']),
      _c('a1', []),
    ]);
    expect(rows[0].column, 0);
    expect(rows[1].column, 0);
    expect(rows[2].column, 0);
  });

  test('two branches converging on the same parent merge at parent row', () {
    // Tip 'a' on lane 0 and tip 'b' on lane 1 both have parent 'p'.
    // When 'a' is processed, lane 0 keeps 'p'; when 'b' is processed,
    // lane 1 converges back into lane 0 with no dangling stubs.
    final rows = computeCommitGraph([
      _c('a', ['p']),
      _c('b', ['p']),
      _c('p', []),
    ]);
    expect(rows[0].column, 0);
    expect(rows[1].column, 1);
    expect(rows[2].column, 0);
    final bBranchOut = rows[1].edges
        .where((e) => e.kind == GraphEdgeKind.branchOut)
        .toList();
    expect(bBranchOut.length, 1);
    expect(bBranchOut.first.fromCol, 1);
    expect(bBranchOut.first.toCol, 0);
  });

  test('first parent already tracked on rightward lane has no pass+stub overlap', () {
    // 'm' branches to 'r' (lane 1) and keeps 'l' (lane 0).
    // 'r' is processed? No, first we want a commit on lane 0 whose firstParent
    // is already expected on lane 1:
    //   m -> (l, p)  => lane 0 expects l, lane 1 expects p
    //   l -> (p)     => l's firstParent 'p' is already on lane 1!
    //   p -> ()
    final rows = computeCommitGraph([
      _c('m', ['l', 'p']),
      _c('l', ['p']),
      _c('p', []),
    ]);
    expect(rows[0].column, 0);
    expect(rows[1].column, 0);
    expect(rows[2].column, 0);

    // On row 'l', lane 1 must NOT have both a pass edge and a branchOut edge.
    final lEdges = rows[1].edges;
    final lPassCols = lEdges
        .where((e) => e.kind == GraphEdgeKind.pass)
        .map((e) => e.fromCol)
        .toSet();
    final lBranchFromCols = lEdges
        .where((e) => e.kind == GraphEdgeKind.branchOut)
        .map((e) => e.fromCol)
        .toSet();
    expect(lPassCols.intersection(lBranchFromCols), isEmpty);
    expect(lPassCols, contains(1));

    // At parent row 'p', lane 1 cleanly merges into lane 0.
    final pMergeIn = rows[2].edges
        .where((e) => e.kind == GraphEdgeKind.mergeIn && e.fromCol == 1)
        .toList();
    expect(pMergeIn.length, 1);
    expect(pMergeIn.first.toCol, 0);
  });
}
