import 'dart:async';

import 'package:flutter/foundation.dart';

import '../services/git_runner.dart';

/// Metadata for the last commit that touched a file path.
class FileCommitInfo {
  const FileCommitInfo({
    required this.hash,
    required this.author,
    required this.subject,
    this.date,
  });

  final String hash;
  final String author;
  final String subject;
  final DateTime? date;

  String get shortHash => hash.length > 7 ? hash.substring(0, 7) : hash;
}

/// Lazily loads and caches the last-commit metadata (hash, author, date,
/// subject) for each file path in a repository.
///
/// Paths are batched into a single `git log` invocation and invalidated
/// whenever `HEAD` changes. Untracked and added-only files are never queried.
class FileAuthorCache extends ChangeNotifier {
  FileAuthorCache();

  String? _repoRoot;
  String? _headOid;
  int _generation = 0;

  /// Maps repo-relative path -> commit metadata, or `null` when known to have
  /// no commit history yet.
  final Map<String, FileCommitInfo?> _commits = {};
  final Set<String> _inFlight = {};

  /// Returns the cached commit metadata for [path], or `null` if unknown or
  /// not yet loaded.
  FileCommitInfo? commitFor(String path) => _commits[path];

  /// Returns the cached author name for [path], or `null` if unknown or not
  /// yet loaded.
  String? authorFor(String path) {
    final value = _commits[path]?.author;
    if (value == null || value.isEmpty) return null;
    return value;
  }

  /// Clears cached entries if [repoRoot] or [headOid] changed.
  void invalidateIfHeadChanged(String repoRoot, String headOid) {
    if (_repoRoot == repoRoot && _headOid == headOid) return;
    _repoRoot = repoRoot;
    _headOid = headOid;
    _generation++;
    _commits.clear();
    _inFlight.clear();
  }

  /// Requests commit metadata lookup for any paths in [paths] not already
  /// cached or in-flight. Runs at most one `git log` process per batch.
  Future<void> ensureLoaded({
    required GitRunner runner,
    required String repoRoot,
    required String headOid,
    required Iterable<String> paths,
  }) async {
    invalidateIfHeadChanged(repoRoot, headOid);

    final missing = <String>[];
    for (final path in paths) {
      if (path.isEmpty) continue;
      if (_commits.containsKey(path) || _inFlight.contains(path)) continue;
      missing.add(path);
    }
    if (missing.isEmpty) return;

    final gen = _generation;
    _inFlight.addAll(missing);
    try {
      final result = await runner.run(
        [
          'log',
          '--format=%x1e%H%x1f%an%x1f%aI%x1f%s%x1f',
          '--name-only',
          '-z',
          '-n',
          '${missing.length * 4 < 50 ? 50 : missing.length * 4}',
          '--',
          ...missing,
        ],
        workingDirectory: repoRoot,
        readOnly: true,
        allowedExitCodes: const {0, 128},
      );

      if (gen != _generation) return;

      final wanted = missing.toSet();
      final parsed = result.exitCode == 0
          ? parseGitLogCommits(result.stdout, wanted)
          : const <String, FileCommitInfo>{};

      for (final path in missing) {
        _commits[path] = parsed[path];
      }
      notifyListeners();
    } finally {
      if (gen == _generation) {
        _inFlight.removeAll(missing);
      }
    }
  }

  /// Parses output from `git log --format=%x1e%H%x1f%an%x1f%aI%x1f%s%x1f --name-only -z`.
  ///
  /// Records the first (most recent) commit seen for each path in
  /// [wantedPaths].
  static Map<String, FileCommitInfo> parseGitLogCommits(
    String stdout,
    Set<String> wantedPaths,
  ) {
    final result = <String, FileCommitInfo>{};
    if (stdout.isEmpty || wantedPaths.isEmpty) return result;

    final chunks = stdout.split('\x1e');
    for (final chunk in chunks) {
      if (chunk.isEmpty) continue;
      final parts = chunk.split('\x1f');
      if (parts.length < 5) continue;
      final hash = parts[0].trim();
      final author = parts[1].trim();
      final dateStr = parts[2].trim();
      final subject = parts[3].trim();
      final rest = parts.sublist(4).join('\x1f');
      if (rest.isEmpty) continue;

      final info = FileCommitInfo(
        hash: hash,
        author: author,
        subject: subject,
        date: DateTime.tryParse(dateStr),
      );

      for (final rawPath in rest.split('\x00')) {
        final path = rawPath.trim();
        if (path.isEmpty) continue;
        if (wantedPaths.contains(path) && !result.containsKey(path)) {
          result[path] = info;
          if (result.length == wantedPaths.length) return result;
        }
      }
    }
    return result;
  }

  /// Parses output from `git log --format=%x1e%an%x1f --name-only -z`.
  ///
  /// Records the first (most recent) author seen for each path in
  /// [wantedPaths].
  static Map<String, String> parseGitLogAuthors(
    String stdout,
    Set<String> wantedPaths,
  ) {
    final result = <String, String>{};
    if (stdout.isEmpty || wantedPaths.isEmpty) return result;

    final chunks = stdout.split('\x1e');
    for (final chunk in chunks) {
      if (chunk.isEmpty) continue;
      final sep = chunk.indexOf('\x1f');
      if (sep < 0) continue;
      final author = chunk.substring(0, sep).trim();
      final rest = chunk.substring(sep + 1);
      if (rest.isEmpty) continue;

      for (final rawPath in rest.split('\x00')) {
        final path = rawPath.trim();
        if (path.isEmpty) continue;
        if (wantedPaths.contains(path) && !result.containsKey(path)) {
          result[path] = author;
          if (result.length == wantedPaths.length) return result;
        }
      }
    }
    return result;
  }
}
