import 'package:flutter/foundation.dart';
import 'package:smart_vcs_kit/smart_vcs_kit.dart';

import '../models/git_models.dart';
import 'git_controller.dart';

/// Extension helpers for Refs Sidebar and Log & Graph View.
extension GitControllerRefsExt on GitController {
  /// Returns the remote name to use for [ref]: that of its upstream, else
  /// `origin`, else the first configured remote, or `null` if none exist.
  Future<String?> resolveRemoteForRef(RepoTabState tab, GitRef ref) async {
    final upstream = ref.upstream ?? '';
    try {
      final remotes = await gitService.remotes(tab.repoRoot);
      if (remotes.isEmpty) return null;
      // Compared by name, as a remote's name can itself contain a slash.
      for (final r in remotes) {
        if (upstream.startsWith('${r.name}/')) return r.name;
      }
      for (final r in remotes) {
        if (r.name == 'origin') return r.name;
      }
      return remotes.first.name;
    } catch (_) {
      return null;
    }
  }

  /// Fast-forward-only update of a non-current local branch using
  /// `git fetch <remote> <remoteBranch>:<localBranch>` through the
  /// controller's command and auth-retry path.
  Future<CommandResult> fastForwardBranch(
    RepoTabState tab, {
    required String remote,
    required String remoteBranch,
    required String localBranch,
  }) async {
    final res = await runWithAuthRetry(
      remote,
      (env) => gitService.runner.run(
        ['fetch', '--progress', remote, '$remoteBranch:$localBranch'],
        workingDirectory: tab.repoRoot,
        environment: env,
      ),
      workingDirectory: tab.repoRoot,
      tab: tab,
    );
    if (!res.cancelled) await refreshTab(tab);
    return res;
  }

  /// Pushes a tag to [remote] through the controller's command/auth path.
  Future<CommandResult> pushTagTab(
    RepoTabState tab, {
    required String remote,
    required String tagName,
  }) async {
    final res = await runWithAuthRetry(
      remote,
      (env) => gitService.runner.run(
        ['push', '--progress', remote, 'refs/tags/$tagName'],
        workingDirectory: tab.repoRoot,
        environment: env,
      ),
      workingDirectory: tab.repoRoot,
      tab: tab,
    );
    if (!res.cancelled) await refreshTab(tab);
    return res;
  }

  /// Deletes a tag on [remote] through the controller's command/auth path.
  Future<CommandResult> deleteRemoteTagTab(
    RepoTabState tab, {
    required String remote,
    required String tagName,
  }) async {
    final res = await runWithAuthRetry(
      remote,
      (env) => gitService.runner.run(
        ['push', '--delete', remote, 'refs/tags/$tagName'],
        workingDirectory: tab.repoRoot,
        environment: env,
      ),
      workingDirectory: tab.repoRoot,
      tab: tab,
    );
    if (!res.cancelled) await refreshTab(tab);
    return res;
  }

  static final RegExp _hexShaPattern = RegExp(r'^[0-9a-fA-F]{4,40}$');

  /// Searches commits where [query] matches commit message (`--grep`),
  /// author (`--author`), OR SHA prefix (when [query] is 4–40 hex chars).
  ///
  /// Git combines `--grep` and `--author` with AND by default, so we run them
  /// separately and union the results by SHA.
  Future<List<GitCommit>> searchLogOr(
    RepoTabState tab, {
    required String query,
    required bool all,
    required List<String> refs,
    required int maxCount,
    required int skip,
    String? path,
    String? author,
    String? pickaxe,
    String? since,
    String? until,
    bool firstParent = false,
    bool noMerges = false,
    bool topoOrder = true,
  }) async {
    final q = query.trim();
    if (q.isEmpty) {
      return gitService.log(
        tab.repoRoot,
        all: all,
        refs: refs,
        maxCount: maxCount,
        skip: skip,
        path: path,
        author: author,
        pickaxe: pickaxe,
        since: since,
        until: until,
        firstParent: firstParent,
        noMerges: noMerges,
        topoOrder: topoOrder,
      );
    }

    final byMessage = await gitService.log(
      tab.repoRoot,
      all: all,
      refs: refs,
      maxCount: maxCount,
      skip: skip,
      path: path,
      author: author,
      grep: q,
      pickaxe: pickaxe,
      since: since,
      until: until,
      firstParent: firstParent,
      noMerges: noMerges,
      topoOrder: topoOrder,
    );

    final byAuthor = await gitService.log(
      tab.repoRoot,
      all: all,
      refs: refs,
      maxCount: maxCount,
      skip: skip,
      path: path,
      author: q,
      pickaxe: pickaxe,
      since: since,
      until: until,
      firstParent: firstParent,
      noMerges: noMerges,
      topoOrder: topoOrder,
    );

    final bySha = <GitCommit>[];
    if (_hexShaPattern.hasMatch(q)) {
      try {
        final shaHits = await gitService.log(
          tab.repoRoot,
          refs: [q],
          maxCount: 1,
          path: path,
          pickaxe: pickaxe,
          since: since,
          until: until,
          firstParent: firstParent,
          noMerges: noMerges,
          topoOrder: topoOrder,
        );
        bySha.addAll(shaHits);
      } catch (e) {
        debugPrint('SHA lookup ignored for "$q": $e');
      }
    }

    final seen = <String>{};
    final merged = <GitCommit>[];
    for (final c in [...bySha, ...byMessage, ...byAuthor]) {
      if (seen.add(c.sha)) merged.add(c);
    }
    return merged;
  }
}
