import 'dart:io';
import 'dart:isolate';

import 'package:path/path.dart' as p;

import '../models/git_models.dart';

/// Outputs at least this large are parsed on a background isolate.
const int gitBackgroundParseThreshold = 64 * 1024;

/// Runs [parse] on [input], using a background isolate for large payloads.
Future<R> parseInBackground<R>(String input, R Function(String) parse) {
  if (input.length < gitBackgroundParseThreshold) {
    return Future.value(parse(input));
  }
  return Isolate.run(() => parse(input));
}

/// Pure-Dart parsers for machine-readable `git` CLI outputs.
class GitParsers {
  const GitParsers._();

  static const String fieldSep = '\x1f';
  static const String recordSep = '\x1e';

  static DateTime? _fromUnix(String raw) {
    final secs = int.tryParse(raw.trim());
    if (secs == null) return null;
    return DateTime.fromMillisecondsSinceEpoch(secs * 1000, isUtc: true);
  }

  /// Parses `git status --porcelain=v2 --branch --show-stash -z`.
  static (GitBranchStatus, List<GitFileStatus>) parseStatusV2(String output) {
    var head = '';
    var oid = '';
    String? upstream;
    var ahead = 0;
    var behind = 0;
    var isDetached = false;
    var isInitial = false;
    var stashCount = 0;
    final files = <GitFileStatus>[];

    final records = output.split('\x00');
    for (int i = 0; i < records.length; i++) {
      final rec = records[i];
      if (rec.isEmpty) continue;

      if (rec.startsWith('# ')) {
        if (rec.startsWith('# branch.oid ')) {
          final v = rec.substring('# branch.oid '.length).trim();
          if (v == '(initial)') {
            isInitial = true;
            oid = '';
          } else {
            oid = v;
          }
        } else if (rec.startsWith('# branch.head ')) {
          final v = rec.substring('# branch.head '.length).trim();
          if (v == '(detached)') {
            isDetached = true;
            head = '';
          } else {
            head = v;
          }
        } else if (rec.startsWith('# branch.upstream ')) {
          upstream = rec.substring('# branch.upstream '.length).trim();
        } else if (rec.startsWith('# branch.ab ')) {
          final parts = rec.substring('# branch.ab '.length).trim().split(' ');
          for (final part in parts) {
            if (part.startsWith('+')) {
              ahead = int.tryParse(part.substring(1)) ?? 0;
            } else if (part.startsWith('-')) {
              behind = int.tryParse(part.substring(1)) ?? 0;
            }
          }
        } else if (rec.startsWith('# stash ')) {
          stashCount = int.tryParse(rec.substring('# stash '.length).trim()) ?? 0;
        }
        continue;
      }

      if (rec.startsWith('? ')) {
        final path = rec.substring(2);
        files.add(
          GitFileStatus(
            path: path,
            indexStatus: '?',
            worktreeStatus: '?',
            isUntracked: true,
          ),
        );
        continue;
      }

      if (rec.startsWith('! ')) {
        final path = rec.substring(2);
        files.add(
          GitFileStatus(
            path: path,
            indexStatus: '!',
            worktreeStatus: '!',
            isIgnored: true,
          ),
        );
        continue;
      }

      if (rec.startsWith('1 ')) {
        // 1 XY sub mH mI mW hH hI path
        final tokens = _splitWithMaxFields(rec, 9);
        if (tokens.length < 9) continue;
        final xy = tokens[1];
        final sub = tokens[2];
        final path = tokens[8];
        files.add(
          GitFileStatus(
            path: path,
            indexStatus: xy.isNotEmpty ? xy[0] : '.',
            worktreeStatus: xy.length > 1 ? xy[1] : '.',
            submodule: sub == 'N...' ? null : sub,
          ),
        );
        continue;
      }

      if (rec.startsWith('2 ')) {
        // 2 XY sub mH mI mW hH hI Xscore path\0origPath
        final tokens = _splitWithMaxFields(rec, 10);
        if (tokens.length < 10) continue;
        final xy = tokens[1];
        final sub = tokens[2];
        final path = tokens[9];
        final origPath = (i + 1 < records.length) ? records[++i] : null;
        files.add(
          GitFileStatus(
            path: path,
            origPath: origPath,
            indexStatus: xy.isNotEmpty ? xy[0] : '.',
            worktreeStatus: xy.length > 1 ? xy[1] : '.',
            submodule: sub == 'N...' ? null : sub,
          ),
        );
        continue;
      }

      if (rec.startsWith('u ')) {
        // u XY sub m1 m2 m3 mW h1 h2 h3 path
        final tokens = _splitWithMaxFields(rec, 11);
        if (tokens.length < 11) continue;
        final xy = tokens[1];
        final sub = tokens[2];
        final path = tokens[10];
        files.add(
          GitFileStatus(
            path: path,
            indexStatus: xy.isNotEmpty ? xy[0] : 'U',
            worktreeStatus: xy.length > 1 ? xy[1] : 'U',
            isConflicted: true,
            conflictKind: xy,
            submodule: sub == 'N...' ? null : sub,
          ),
        );
      }
    }

    return (
      GitBranchStatus(
        head: head,
        oid: oid,
        upstream: upstream,
        ahead: ahead,
        behind: behind,
        isDetached: isDetached,
        isInitial: isInitial,
        stashCount: stashCount,
      ),
      files,
    );
  }

  /// Splits [line] on single spaces into at most [maxFields] parts, keeping
  /// spaces in the final field (e.g. file paths).
  static List<String> _splitWithMaxFields(String line, int maxFields) {
    final parts = <String>[];
    var start = 0;
    for (int i = 0; i < maxFields - 1; i++) {
      final idx = line.indexOf(' ', start);
      if (idx < 0) break;
      parts.add(line.substring(start, idx));
      start = idx + 1;
    }
    if (start <= line.length) {
      parts.add(line.substring(start));
    }
    return parts;
  }

  /// Parses `git log --format=%H%x1f%P%x1f%an%x1f%ae%x1f%at%x1f%cn%x1f%ce%x1f%ct%x1f%D%x1f%s%x1f%b%x1e`.
  static List<GitCommit> parseLog(String output) {
    if (output.trim().isEmpty) return const [];
    final commits = <GitCommit>[];
    for (final raw in output.split(recordSep)) {
      final record = raw.startsWith('\n') ? raw.substring(1) : raw;
      if (record.trim().isEmpty) continue;
      final fields = record.split(fieldSep);
      if (fields.length < 11) continue;
      final parentsRaw = fields[1].trim();
      final refsRaw = fields[8].trim();
      commits.add(
        GitCommit(
          sha: fields[0].trim(),
          parents: parentsRaw.isEmpty ? const [] : parentsRaw.split(' '),
          authorName: fields[2],
          authorEmail: fields[3],
          authorTime: _fromUnix(fields[4]),
          committerName: fields[5],
          committerEmail: fields[6],
          commitTime: _fromUnix(fields[7]),
          refs: refsRaw.isEmpty
              ? const []
              : refsRaw
                    .split(',')
                    .map((s) => s.trim())
                    .where((s) => s.isNotEmpty)
                    .toList(),
          subject: fields[9],
          body: fields[10].trimRight(),
        ),
      );
    }
    return commits;
  }

  /// Parses `git for-each-ref --format='%(refname)%1f%(objectname)%1f%(*objectname)%1f%(upstream)%1f%(upstream:track)%1f%(HEAD)%1f%(committerdate:unix)%1f%(contents:subject)'`.
  static List<GitRef> parseRefs(String output) {
    if (output.trim().isEmpty) return const [];
    final refs = <GitRef>[];
    for (final line in output.replaceAll('\r\n', '\n').split('\n')) {
      if (line.isEmpty) continue;
      final f = line.split(fieldSep);
      if (f.length < 8) continue;
      final fullName = f[0].trim();
      if (fullName.isEmpty) continue;

      final GitRefKind kind;
      final String shortName;
      if (fullName.startsWith('refs/heads/')) {
        kind = GitRefKind.localBranch;
        shortName = fullName.substring('refs/heads/'.length);
      } else if (fullName.startsWith('refs/remotes/')) {
        kind = GitRefKind.remoteBranch;
        shortName = fullName.substring('refs/remotes/'.length);
      } else if (fullName.startsWith('refs/tags/')) {
        kind = GitRefKind.tag;
        shortName = fullName.substring('refs/tags/'.length);
      } else if (fullName == 'refs/stash') {
        kind = GitRefKind.stash;
        shortName = 'stash';
      } else {
        kind = GitRefKind.head;
        shortName = fullName;
      }

      final peeled = f[2].trim();
      // The short form (origin/main), as the names of remote branches here.
      final upstream = f[3].trim().replaceFirst(RegExp('^refs/remotes/'), '');
      final track = f[4].trim();
      final isHead = f[5].trim() == '*';

      var ahead = 0;
      var behind = 0;
      var gone = false;
      if (track.isNotEmpty) {
        if (track.contains('gone')) {
          gone = true;
        }
        final aheadMatch = RegExp(r'ahead (\d+)').firstMatch(track);
        if (aheadMatch != null) ahead = int.parse(aheadMatch.group(1)!);
        final behindMatch = RegExp(r'behind (\d+)').firstMatch(track);
        if (behindMatch != null) behind = int.parse(behindMatch.group(1)!);
      }

      refs.add(
        GitRef(
          fullName: fullName,
          shortName: shortName,
          kind: kind,
          sha: f[1].trim(),
          peeledSha: peeled.isEmpty ? null : peeled,
          upstream: upstream.isEmpty ? null : upstream,
          ahead: ahead,
          behind: behind,
          isUpstreamGone: gone,
          isHead: isHead,
          date: _fromUnix(f[6]),
          subject: f[7],
        ),
      );
    }
    return refs;
  }

  /// Parses `git diff-tree --name-status -z` / `git diff --name-status -z`.
  static List<GitChangedFile> parseNameStatusZ(String output) {
    if (output.isEmpty) return const [];
    final tokens = output.split('\x00');
    final files = <GitChangedFile>[];
    for (int i = 0; i < tokens.length; i++) {
      final status = tokens[i];
      if (status.isEmpty) continue;
      final code = status[0];
      if ((code == 'R' || code == 'C') && i + 2 < tokens.length) {
        final oldPath = tokens[++i];
        final newPath = tokens[++i];
        files.add(GitChangedFile(status: status, path: newPath, oldPath: oldPath));
      } else if (i + 1 < tokens.length) {
        final path = tokens[++i];
        files.add(GitChangedFile(status: status, path: path));
      }
    }
    return files;
  }

  /// Parses `git blame --line-porcelain -- <path>`.
  static List<GitBlameLine> parseBlamePorcelain(String output) {
    if (output.isEmpty) return const [];
    final lines = output.replaceAll('\r\n', '\n').split('\n');
    final result = <GitBlameLine>[];

    final headerCache = <String, Map<String, String>>{};
    String currentSha = '';
    int currentLine = 0;
    Map<String, String> currentMeta = {};

    for (final line in lines) {
      if (line.startsWith('\t')) {
        result.add(
          GitBlameLine(
            lineNumber: currentLine,
            sha: currentSha,
            author: currentMeta['author'] ?? '',
            authorEmail: currentMeta['author-mail'] ?? '',
            authorTime: _fromUnix(currentMeta['author-time'] ?? ''),
            summary: currentMeta['summary'] ?? '',
            content: line.substring(1),
          ),
        );
        continue;
      }

      final headerMatch = RegExp(
        r'^([0-9a-f]{40}) \d+ (\d+)',
      ).firstMatch(line);
      if (headerMatch != null) {
        currentSha = headerMatch.group(1)!;
        currentLine = int.parse(headerMatch.group(2)!);
        currentMeta = headerCache.putIfAbsent(currentSha, () => {});
        continue;
      }

      final spaceIdx = line.indexOf(' ');
      if (spaceIdx > 0) {
        final key = line.substring(0, spaceIdx);
        final value = line.substring(spaceIdx + 1);
        currentMeta[key] = value;
      }
    }
    return result;
  }

  /// Parses `git stash list --format=%gd%x1f%H%x1f%ct%x1f%gs%x1e`.
  static List<GitStash> parseStashList(String output) {
    if (output.trim().isEmpty) return const [];
    final stashes = <GitStash>[];
    for (final raw in output.split(recordSep)) {
      final record = raw.trim();
      if (record.isEmpty) continue;
      final f = record.split(fieldSep);
      if (f.length < 4) continue;
      final idxMatch = RegExp(r'stash@\{(\d+)\}').firstMatch(f[0]);
      final index = idxMatch != null ? int.parse(idxMatch.group(1)!) : stashes.length;
      final msg = f[3];
      String? branch;
      final branchMatch = RegExp(r'^(?:WIP )?[Oo]n ([^:]+):').firstMatch(msg);
      if (branchMatch != null) branch = branchMatch.group(1);
      stashes.add(
        GitStash(
          index: index,
          sha: f[1].trim(),
          date: _fromUnix(f[2]),
          message: msg,
          branch: branch,
        ),
      );
    }
    return stashes;
  }

  /// Parses `git worktree list --porcelain -z`.
  static List<GitWorktree> parseWorktrees(String output) {
    if (output.isEmpty) return const [];
    final worktrees = <GitWorktree>[];
    String? path;
    String? head;
    String? branch;
    var isBare = false;
    var isDetached = false;
    var isLocked = false;
    String? lockReason;
    var isPrunable = false;

    void flush() {
      if (path != null) {
        worktrees.add(
          GitWorktree(
            path: path!,
            head: head,
            branch: branch,
            isBare: isBare,
            isDetached: isDetached,
            isLocked: isLocked,
            lockReason: lockReason,
            isPrunable: isPrunable,
          ),
        );
      }
      path = null;
      head = null;
      branch = null;
      isBare = false;
      isDetached = false;
      isLocked = false;
      lockReason = null;
      isPrunable = false;
    }

    for (final token in output.split('\x00')) {
      if (token.isEmpty) {
        flush();
        continue;
      }
      if (token.startsWith('worktree ')) {
        flush();
        path = token.substring('worktree '.length);
      } else if (token.startsWith('HEAD ')) {
        head = token.substring('HEAD '.length);
      } else if (token.startsWith('branch ')) {
        branch = token.substring('branch '.length);
      } else if (token == 'bare') {
        isBare = true;
      } else if (token == 'detached') {
        isDetached = true;
      } else if (token == 'locked') {
        isLocked = true;
      } else if (token.startsWith('locked ')) {
        isLocked = true;
        lockReason = token.substring('locked '.length);
      } else if (token.startsWith('prunable')) {
        isPrunable = true;
      }
    }
    flush();
    return worktrees;
  }

  /// Parses `git submodule status --recursive`.
  static List<GitSubmodule> parseSubmodules(String output) {
    if (output.trim().isEmpty) return const [];
    final subs = <GitSubmodule>[];
    for (final line in output.replaceAll('\r\n', '\n').split('\n')) {
      if (line.length < 2) continue;
      final state = line[0];
      final rest = line.substring(1).trim();
      final match = RegExp(r'^([0-9a-f]+) (\S+)(?: \((.*)\))?$').firstMatch(rest);
      if (match == null) continue;
      subs.add(
        GitSubmodule(
          state: state,
          sha: match.group(1)!,
          path: match.group(2)!,
          describe: match.group(3),
        ),
      );
    }
    return subs;
  }

  /// Parses `git remote -v`.
  static List<GitRemote> parseRemotes(String output) {
    if (output.trim().isEmpty) return const [];
    final byName = <String, ({String fetch, String push})>{};
    for (final line in output.replaceAll('\r\n', '\n').split('\n')) {
      if (line.trim().isEmpty) continue;
      final match = RegExp(r'^(\S+)\s+(\S+)\s+\((fetch|push)\)$').firstMatch(line.trim());
      if (match == null) continue;
      final name = match.group(1)!;
      final url = match.group(2)!;
      final kind = match.group(3)!;
      final prev = byName[name] ?? (fetch: '', push: '');
      byName[name] = kind == 'fetch'
          ? (fetch: url, push: prev.push)
          : (fetch: prev.fetch, push: url);
    }
    return byName.entries
        .map(
          (e) => GitRemote(
            name: e.key,
            fetchUrl: e.value.fetch,
            pushUrl: e.value.push,
          ),
        )
        .toList();
  }

  /// Parses `git config --list --show-scope -z`.
  static List<GitConfigEntry> parseConfigList(String output) {
    if (output.isEmpty) return const [];
    final entries = <GitConfigEntry>[];
    final tokens = output.split('\x00');
    for (int i = 0; i + 1 < tokens.length; i += 2) {
      final scope = tokens[i];
      if (scope.isEmpty) continue;
      final kv = tokens[i + 1];
      final nl = kv.indexOf('\n');
      if (nl < 0) {
        entries.add(GitConfigEntry(scope: scope, key: kv, value: ''));
      } else {
        entries.add(
          GitConfigEntry(
            scope: scope,
            key: kv.substring(0, nl),
            value: kv.substring(nl + 1),
          ),
        );
      }
    }
    return entries;
  }

  /// Parses `git ls-tree -z -l <rev> <path>`.
  static List<GitTreeEntry> parseLsTree(String output) {
    if (output.isEmpty) return const [];
    final entries = <GitTreeEntry>[];
    for (final rec in output.split('\x00')) {
      if (rec.isEmpty) continue;
      final tab = rec.indexOf('\t');
      if (tab < 0) continue;
      final meta = rec.substring(0, tab).trim().split(RegExp(r'\s+'));
      final path = rec.substring(tab + 1);
      if (meta.length < 4) continue;
      entries.add(
        GitTreeEntry(
          mode: meta[0],
          type: meta[1],
          sha: meta[2],
          size: meta[3] == '-' ? null : int.tryParse(meta[3]),
          path: path,
        ),
      );
    }
    return entries;
  }

  /// Detects an in-progress repository operation from the `.git` directory.
  static RepoOperationState detectOperationState(String gitDir) {
    bool exists(String name) => File(p.join(gitDir, name)).existsSync();
    bool dirExists(String name) => Directory(p.join(gitDir, name)).existsSync();
    int? readInt(String relPath) {
      final f = File(p.join(gitDir, relPath));
      if (!f.existsSync()) return null;
      return int.tryParse(f.readAsStringSync().trim());
    }

    if (dirExists('rebase-merge')) {
      return RepoOperationState(
        kind: RepoOperationKind.rebasing,
        isInteractive: exists(p.join('rebase-merge', 'interactive')),
        currentStep: readInt(p.join('rebase-merge', 'msgnum')),
        totalSteps: readInt(p.join('rebase-merge', 'end')),
      );
    }
    if (dirExists('rebase-apply')) {
      final isRebase = exists(p.join('rebase-apply', 'rebasing'));
      return RepoOperationState(
        kind: isRebase
            ? RepoOperationKind.rebasing
            : RepoOperationKind.applyingMailbox,
        currentStep: readInt(p.join('rebase-apply', 'next')),
        totalSteps: readInt(p.join('rebase-apply', 'last')),
      );
    }
    if (exists('MERGE_HEAD')) {
      return const RepoOperationState(kind: RepoOperationKind.merging);
    }
    if (exists('CHERRY_PICK_HEAD')) {
      return const RepoOperationState(kind: RepoOperationKind.cherryPicking);
    }
    if (exists('REVERT_HEAD')) {
      return const RepoOperationState(kind: RepoOperationKind.reverting);
    }
    if (exists('BISECT_LOG')) {
      return const RepoOperationState(kind: RepoOperationKind.bisecting);
    }
    return RepoOperationState.none;
  }
}
