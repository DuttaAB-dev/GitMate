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
}
