import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:path/path.dart' as p;
import 'package:smart_vcs_kit/smart_vcs_kit.dart';

import '../models/git_models.dart';
import 'git_exception.dart';
import 'git_parsers.dart';
import 'git_runner.dart';

enum PullMode { merge, rebase, ffOnly }

class GitDiffResult {
  const GitDiffResult({
    required this.raw,
    required this.files,
  });

  final String raw;
  final List<DiffFile> files;
}

/// High-level headless Git CLI service. Every failing command throws [GitException].
class GitService {
  GitService({GitRunner? runner}) : runner = runner ?? GitRunner();

  final GitRunner runner;

  static const String _logFormat =
      '%H%x1f%P%x1f%an%x1f%ae%x1f%at%x1f%cn%x1f%ce%x1f%ct%x1f%D%x1f%s%x1f%b%x1e';

  static const String _refFormat =
      '%(refname)%1f%(objectname)%1f%(*objectname)%1f%(upstream)%1f%(upstream:track)%1f%(HEAD)%1f%(committerdate:unix)%1f%(contents:subject)';

  // ---------------------------------------------------------------------------
  // Repository discovery & setup
  // ---------------------------------------------------------------------------

  Future<String?> findRepoRoot(String path) async {
    try {
      final res = await runner.run(
        const ['rev-parse', '--show-toplevel'],
        workingDirectory: path,
        readOnly: true,
      );
      final trimmed = res.stdout.trim();
      return trimmed.isEmpty ? null : trimmed;
    } on GitException catch (e) {
      if (e.kind == GitErrorKind.notARepository) return null;
      rethrow;
    }
  }

  Future<String> gitDir(String repoPath) async {
    final res = await runner.run(
      const ['rev-parse', '--absolute-git-dir'],
      workingDirectory: repoPath,
      readOnly: true,
    );
    return res.stdout.trim();
  }

  Future<String> gitPath(String repoPath, String name) async {
    final res = await runner.run(
      ['rev-parse', '--git-path', name],
      workingDirectory: repoPath,
      readOnly: true,
    );
    final raw = res.stdout.trim();
    return p.isAbsolute(raw) ? raw : p.normalize(p.join(repoPath, raw));
  }

  Future<bool> isBare(String repoPath) async {
    final res = await runner.run(
      const ['rev-parse', '--is-bare-repository'],
      workingDirectory: repoPath,
      readOnly: true,
    );
    return res.stdout.trim() == 'true';
  }

  Future<void> init(
    String path, {
    String? initialBranch,
    bool bare = false,
  }) async {
    await Directory(path).create(recursive: true);
    final args = <String>[
      'init',
      if (bare) '--bare',
      if (initialBranch != null && initialBranch.isNotEmpty) ...[
        '-b',
        initialBranch,
      ],
    ];
    await runner.run(args, workingDirectory: path);
  }

  Future<CommandResult> clone(
    String url,
    String targetDir, {
    String? branch,
    int? depth,
    bool recurseSubmodules = false,
    bool filterBlobNone = false,
    bool sparse = false,
    Map<String, String>? environment,
    void Function(GitProgress progress)? onProgress,
    CommandCancelToken? cancelToken,
  }) {
    final args = <String>[
      'clone',
      '--progress',
      if (branch != null && branch.isNotEmpty) ...['--branch', branch],
      if (depth != null && depth > 0) ...['--depth', '$depth'],
      if (recurseSubmodules) '--recurse-submodules',
      if (filterBlobNone) '--filter=blob:none',
      if (sparse) '--sparse',
      '--',
      url,
      targetDir,
    ];
    return runner.runRemote(
      args,
      environment: environment,
      onProgress: onProgress,
      cancelToken: cancelToken,
    );
  }

  // ---------------------------------------------------------------------------
  // Status & operation state
  // ---------------------------------------------------------------------------

  Future<(GitBranchStatus, List<GitFileStatus>)> status(
    String repoPath, {
    String untrackedFiles = 'all',
    bool showIgnored = false,
    bool ignoreSubmodules = false,
  }) async {
    final args = <String>[
      'status',
      '--porcelain=v2',
      '--branch',
      '--show-stash',
      '-z',
      '--untracked-files=$untrackedFiles',
      if (showIgnored) '--ignored=matching',
      if (ignoreSubmodules) '--ignore-submodules=all',
    ];
    final res = await runner.run(
      args,
      workingDirectory: repoPath,
      readOnly: true,
    );
    return parseInBackground(res.stdout, GitParsers.parseStatusV2);
  }

  Future<RepoOperationState> operationState(String repoPath) async {
    final dir = await gitDir(repoPath);
    return GitParsers.detectOperationState(dir);
  }

  // ---------------------------------------------------------------------------
  // Staging & discard
  // ---------------------------------------------------------------------------

  Future<void> stage(String repoPath, List<String> paths) async {
    if (paths.isEmpty) return;
    if (paths.length > 1) await _writeObjects(repoPath, paths);
    if (paths.length > 50) {
      await runner.run(
        const [
          'add',
          '-A',
          '--pathspec-from-file=-',
          '--pathspec-file-nul',
        ],
        workingDirectory: repoPath,
        stdin: paths.join('\x00'),
      );
    } else {
      await runner.run(
        ['add', '-A', '--', ...paths],
        workingDirectory: repoPath,
      );
    }
  }

  /// Below this total size a plain `git add` is quick enough on its own.
  static const int parallelStageBytes = 16 * 1024 * 1024;

  /// Compresses [paths] into the object database with several `git` processes.
  ///
  /// `git add` does this one file at a time, which takes most of its time on
  /// large selections; it skips files whose object already exists. This never
  /// touches the index, and `git add` still handles (and reports) anything
  /// that fails here.
  Future<void> _writeObjects(String repoPath, List<String> paths) async {
    final writers = math.min(4, Platform.numberOfProcessors - 1);
    if (writers < 2) return;
    final groups = await _groupBySize(repoPath, paths, writers);
    await Future.wait([
      for (final group in groups)
        () async {
          try {
            await runner.run(
              const ['hash-object', '-w', '--stdin-paths'],
              workingDirectory: repoPath,
              stdin: '${group.join('\n')}\n',
            );
          } catch (_) {}
        }(),
    ]);
  }

  /// Splits the regular files in [paths] into [count] groups of similar total
  /// size, or returns nothing when they are below [parallelStageBytes].
  static Future<List<List<String>>> _groupBySize(
    String repoPath,
    List<String> paths,
    int count,
  ) => Isolate.run(() {
    final sizes = <(String, int)>[];
    var total = 0;
    for (final path in paths) {
      // `--stdin-paths` reads one path per line and unquotes a leading `"`.
      if (path.contains('\n') || path.startsWith('"')) continue;
      final full = p.join(repoPath, path);
      // Links are left to `git add`: hash-object would read their target.
      if (FileSystemEntity.typeSync(full, followLinks: false) !=
          FileSystemEntityType.file) {
        continue;
      }
      final size = FileStat.statSync(full).size;
      sizes.add((path, size));
      total += size;
    }
    if (total < parallelStageBytes) return const [];
    sizes.sort((a, b) => b.$2.compareTo(a.$2));
    final groups = List.generate(count, (_) => <String>[]);
    final loads = List.filled(count, 0);
    for (final (path, size) in sizes) {
      final i = loads.indexOf(loads.reduce(math.min));
      groups[i].add(path);
      loads[i] += size;
    }
    return groups.where((g) => g.isNotEmpty).toList();
  });

  Future<void> unstage(
    String repoPath,
    List<String> paths, {
    bool isUnborn = false,
  }) async {
    if (paths.isEmpty) return;
    if (isUnborn) {
      await runner.run(
        ['rm', '--cached', '-r', '-f', '--', ...paths],
        workingDirectory: repoPath,
      );
      return;
    }
    try {
      await runner.run(
        ['restore', '--staged', '--', ...paths],
        workingDirectory: repoPath,
      );
    } on GitException catch (e) {
      // Fall back to `rm --cached` when HEAD does not exist yet (initial repo).
      if (e.stderr.contains('could not resolve HEAD') ||
          e.stderr.contains('Failed to resolve') ||
          e.stderr.contains('ambiguous argument \'HEAD\'')) {
        await runner.run(
          ['rm', '--cached', '-r', '-f', '--', ...paths],
          workingDirectory: repoPath,
        );
      } else {
        rethrow;
      }
    }
  }

  Future<void> stageAll(String repoPath) async {
    final changed = await runner.run(
      const ['ls-files', '-m', '-o', '--exclude-standard', '-z'],
      workingDirectory: repoPath,
      readOnly: true,
    );
    final paths = {...changed.stdout.split('\x00')}..remove('');
    if (paths.length > 1) await _writeObjects(repoPath, paths.toList());
    await runner.run(const ['add', '-A'], workingDirectory: repoPath);
  }

  Future<void> unstageAll(String repoPath) async {
    try {
      await runner.run(
        const ['restore', '--staged', '.'],
        workingDirectory: repoPath,
      );
    } on GitException catch (e) {
      if (e.stderr.contains('could not resolve HEAD') ||
          e.stderr.contains('Failed to resolve') ||
          e.stderr.contains('ambiguous argument \'HEAD\'')) {
        await runner.run(
          const ['rm', '--cached', '-r', '-f', '.'],
          workingDirectory: repoPath,
        );
      } else {
        rethrow;
      }
    }
  }

  Future<void> applyPatch(
    String repoPath,
    String patch, {
    bool cached = false,
    bool reverse = false,
    bool checkOnly = false,
  }) async {
    final args = <String>[
      'apply',
      '--whitespace=nowarn',
      if (checkOnly) '--check',
      if (cached) '--cached',
      if (reverse) '-R',
      '-',
    ];
    await runner.run(args, workingDirectory: repoPath, stdin: patch);
  }

  Future<void> discard(
    String repoPath,
    List<String> paths, {
    List<String> untrackedPaths = const [],
  }) async {
    if (paths.isNotEmpty) {
      final headRes = await runner.run(
        ['ls-tree', '--name-only', '-z', 'HEAD', '--', ...paths],
        workingDirectory: repoPath,
        readOnly: true,
        allowedExitCodes: const {0, 128},
      );
      final inHead = headRes.exitCode == 0
          ? headRes.stdout.split('\x00').where((s) => s.isNotEmpty).toSet()
          : const <String>{};
      final trackedInHead = <String>[];
      final addedOnly = <String>[];
      for (final path in paths) {
        if (inHead.contains(path)) {
          trackedInHead.add(path);
        } else {
          addedOnly.add(path);
        }
      }
      if (trackedInHead.isNotEmpty) {
        await runner.run(
          [
            'restore',
            '--staged',
            '--worktree',
            '--source=HEAD',
            '--',
            ...trackedInHead,
          ],
          workingDirectory: repoPath,
        );
      }
      if (addedOnly.isNotEmpty) {
        await runner.run(
          ['rm', '--cached', '-f', '--', ...addedOnly],
          workingDirectory: repoPath,
        );
        for (final rel in addedOnly) {
          final file = File(p.join(repoPath, rel));
          if (await file.exists()) {
            await file.delete();
          }
        }
      }
    }
    if (untrackedPaths.isNotEmpty) {
      await runner.run(
        ['clean', '-f', '-d', '--', ...untrackedPaths],
        workingDirectory: repoPath,
      );
    }
  }

  Future<void> checkoutFileAt(
    String repoPath,
    String rev,
    String path,
  ) async {
    await runner.run(
      ['restore', '--source=$rev', '--worktree', '--', path],
      workingDirectory: repoPath,
    );
  }

  // ---------------------------------------------------------------------------
  // Diff & show
  // ---------------------------------------------------------------------------

  List<String> _diffOptions({
    bool ignoreWhitespace = false,
    int? contextLines,
    bool wordDiff = false,
  }) => [
    if (ignoreWhitespace) '-w',
    if (contextLines != null) '-U$contextLines',
    if (wordDiff) '--word-diff=plain',
  ];

  Future<GitDiffResult> _runDiff(
    String repoPath,
    List<String> args, {
    Set<int> allowedExitCodes = const {0},
  }) async {
    final res = await runner.run(
      args,
      workingDirectory: repoPath,
      readOnly: true,
      isDiff: true,
      allowedExitCodes: allowedExitCodes,
    );
    final files = await parseInBackground(res.stdout, UnifiedDiffParser.parse);
    return GitDiffResult(raw: res.stdout, files: files);
  }

  Future<GitDiffResult> diffWorktree(
    String repoPath, {
    String? path,
    bool ignoreWhitespace = false,
    int? contextLines,
    bool wordDiff = false,
  }) {
    return _runDiff(repoPath, [
      'diff',
      ..._diffOptions(
        ignoreWhitespace: ignoreWhitespace,
        contextLines: contextLines,
        wordDiff: wordDiff,
      ),
      if (path != null) ...['--', path],
    ]);
  }

  Future<GitDiffResult> diffStaged(
    String repoPath, {
    String? path,
    bool ignoreWhitespace = false,
    int? contextLines,
    bool wordDiff = false,
  }) {
    return _runDiff(repoPath, [
      'diff',
      '--cached',
      ..._diffOptions(
        ignoreWhitespace: ignoreWhitespace,
        contextLines: contextLines,
        wordDiff: wordDiff,
      ),
      if (path != null) ...['--', path],
    ]);
  }

  Future<GitDiffResult> diffCommit(
    String repoPath,
    String sha, {
    String? path,
    bool ignoreWhitespace = false,
    int? contextLines,
    bool wordDiff = false,
    bool renameDetection = true,
  }) {
    return _runDiff(repoPath, [
      'show',
      '--format=',
      renameDetection ? '-M' : '--no-renames',
      ..._diffOptions(
        ignoreWhitespace: ignoreWhitespace,
        contextLines: contextLines,
        wordDiff: wordDiff,
      ),
      sha,
      if (path != null) ...['--', path],
    ]);
  }

  Future<GitDiffResult> diffRange(
    String repoPath,
    String revA,
    String revB, {
    String? path,
    bool ignoreWhitespace = false,
    int? contextLines,
    bool wordDiff = false,
    bool renameDetection = true,
  }) {
    return _runDiff(repoPath, [
      'diff',
      renameDetection ? '-M' : '--no-renames',
      ..._diffOptions(
        ignoreWhitespace: ignoreWhitespace,
        contextLines: contextLines,
        wordDiff: wordDiff,
      ),
      revA,
      if (revB.isNotEmpty) revB,
      if (path != null) ...['--', path],
    ]);
  }

  Future<GitDiffResult> diffUntracked(
    String repoPath,
    String path, {
    int? contextLines,
  }) {
    final nullDevice = Platform.isWindows ? 'NUL' : '/dev/null';
    return _runDiff(
      repoPath,
      [
        'diff',
        '--no-index',
        if (contextLines != null) '-U$contextLines',
        '--',
        nullDevice,
        path,
      ],
      // `git diff --no-index` returns exit code 1 when files differ.
      allowedExitCodes: const {0, 1},
    );
  }

  Future<String> showFile(String repoPath, String rev, String path) async {
    final res = await runner.run(
      ['show', '$rev:$path'],
      workingDirectory: repoPath,
      readOnly: true,
    );
    return res.stdout;
  }

  Future<Uint8List> catBlobAsBytes(
    String repoPath,
    String rev,
    String path,
  ) async {
    final proc = await Process.run(
      'git',
      [...GitRunner.baseFlags, 'show', '$rev:$path'],
      workingDirectory: repoPath,
      stdoutEncoding: null,
    );
    if (proc.exitCode != 0) {
      throw GitException.fromResult(
        stderr: proc.stderr is String
            ? proc.stderr as String
            : String.fromCharCodes(proc.stderr as List<int>),
        stdout: '',
        exitCode: proc.exitCode,
        commandLine: 'git show $rev:$path',
      );
    }
    return Uint8List.fromList(proc.stdout as List<int>);
  }

  // ---------------------------------------------------------------------------
  // Commit
  // ---------------------------------------------------------------------------

  Future<CommandResult> commit(
    String repoPath, {
    required String message,
    bool amend = false,
    bool signoff = false,
    bool gpgSign = false,
    bool noVerify = false,
    String? author,
    bool allowEmpty = false,
    List<String>? onlyPaths,
  }) {
    final args = <String>[
      'commit',
      '-F',
      '-',
      if (amend) '--amend',
      if (signoff) '--signoff',
      if (gpgSign) '-S',
      if (noVerify) '--no-verify',
      if (author != null && author.isNotEmpty) '--author=$author',
      if (allowEmpty) '--allow-empty',
      if (onlyPaths != null && onlyPaths.isNotEmpty) ...['--', ...onlyPaths],
    ];
    return runner.run(args, workingDirectory: repoPath, stdin: message);
  }

  Future<String> lastCommitMessage(String repoPath) async {
    final res = await runner.run(
      const ['log', '-1', '--format=%B'],
      workingDirectory: repoPath,
      readOnly: true,
    );
    return res.stdout.trimRight();
  }

  Future<String?> commitTemplate(String repoPath) async {
    final path = await getConfig(repoPath, 'commit.template');
    if (path == null || path.isEmpty) return null;
    final resolved = p.isAbsolute(path) ? path : p.join(repoPath, path);
    final f = File(resolved);
    if (!await f.exists()) return null;
    return f.readAsString();
  }

  // ---------------------------------------------------------------------------
  // Log, reflog, blame
  // ---------------------------------------------------------------------------

  Future<List<GitCommit>> log(
    String repoPath, {
    List<String> refs = const [],
    bool all = false,
    int maxCount = 500,
    int skip = 0,
    String? path,
    bool follow = false,
    String? author,
    String? grep,
    String? pickaxe,
    String? since,
    String? until,
    bool firstParent = false,
    bool noMerges = false,
    bool topoOrder = true,
  }) async {
    final args = <String>[
      'log',
      '--format=$_logFormat',
      if (topoOrder) '--topo-order' else '--date-order',
      if (all) '--all',
      if (maxCount > 0) '--max-count=$maxCount',
      if (skip > 0) '--skip=$skip',
      if (follow) '--follow',
      if (author != null && author.isNotEmpty) '--author=$author',
      if (grep != null && grep.isNotEmpty) '--grep=$grep',
      if (pickaxe != null && pickaxe.isNotEmpty) '-S$pickaxe',
      if (since != null && since.isNotEmpty) '--since=$since',
      if (until != null && until.isNotEmpty) '--until=$until',
      if (firstParent) '--first-parent',
      if (noMerges) '--no-merges',
      ...refs,
      if (path != null && path.isNotEmpty) ...['--', path],
    ];
    final res = await runner.run(
      args,
      workingDirectory: repoPath,
      readOnly: true,
    );
    return parseInBackground(res.stdout, GitParsers.parseLog);
  }

  Future<List<GitChangedFile>> changedFiles(
    String repoPath,
    String sha, {
    bool renameDetection = true,
  }) async {
    final res = await runner.run(
      [
        'diff-tree',
        '--root',
        '-r',
        '-z',
        renameDetection ? '-M' : '--no-renames',
        '--name-status',
        '--no-commit-id',
        sha,
      ],
      workingDirectory: repoPath,
      readOnly: true,
    );
    return parseInBackground(res.stdout, GitParsers.parseNameStatusZ);
  }

  Future<List<GitCommit>> reflog(
    String repoPath, {
    String ref = 'HEAD',
    int maxCount = 200,
  }) async {
    final res = await runner.run(
      [
        'reflog',
        'show',
        '--format=$_logFormat',
        '--max-count=$maxCount',
        ref,
      ],
      workingDirectory: repoPath,
      readOnly: true,
    );
    return parseInBackground(res.stdout, GitParsers.parseLog);
  }

  Future<List<GitCommit>> fileHistory(
    String repoPath,
    String path, {
    int maxCount = 200,
  }) {
    return log(repoPath, path: path, follow: true, maxCount: maxCount);
  }

  Future<List<GitBlameLine>> blame(
    String repoPath,
    String path, {
    String? rev,
    bool ignoreWhitespace = false,
  }) async {
    final args = <String>[
      'blame',
      '--line-porcelain',
      if (ignoreWhitespace) '-w',
      if (rev != null && rev.isNotEmpty) rev,
      '--',
      path,
    ];
    final res = await runner.run(
      args,
      workingDirectory: repoPath,
      readOnly: true,
    );
    return parseInBackground(res.stdout, GitParsers.parseBlamePorcelain);
  }

  // ---------------------------------------------------------------------------
  // Refs & tags
  // ---------------------------------------------------------------------------

  Future<List<GitRef>> refs(String repoPath) async {
    final res = await runner.run(
      [
        'for-each-ref',
        '--format=$_refFormat',
        'refs/heads',
        'refs/remotes',
        'refs/tags',
      ],
      workingDirectory: repoPath,
      readOnly: true,
    );
    return parseInBackground(res.stdout, GitParsers.parseRefs);
  }

  Future<String?> currentBranch(String repoPath) async {
    final res = await runner.run(
      const ['branch', '--show-current'],
      workingDirectory: repoPath,
      readOnly: true,
    );
    final b = res.stdout.trim();
    return b.isEmpty ? null : b;
  }

  Future<void> createBranch(
    String repoPath,
    String name, {
    String? startPoint,
    bool checkout = false,
    bool track = false,
  }) async {
    final args = <String>[
      if (checkout) ...['switch', '-c', name] else ...['branch', name],
      if (track) '--track',
      if (startPoint != null && startPoint.isNotEmpty) startPoint,
    ];
    await runner.run(args, workingDirectory: repoPath);
  }

  Future<void> renameBranch(
    String repoPath,
    String oldName,
    String newName,
  ) async {
    await runner.run(
      ['branch', '-m', oldName, newName],
      workingDirectory: repoPath,
    );
  }

  Future<void> deleteBranch(
    String repoPath,
    String name, {
    bool force = false,
  }) async {
    await runner.run(
      ['branch', force ? '-D' : '-d', name],
      workingDirectory: repoPath,
    );
  }

  Future<void> checkout(
    String repoPath,
    String ref, {
    bool detach = false,
    String? createBranchFromRemote,
  }) async {
    final args = <String>[
      'switch',
      if (detach)
        '--detach'
      else if (createBranchFromRemote != null) ...[
        '-c',
        createBranchFromRemote,
        '--track',
      ],
      ref,
    ];
    await runner.run(args, workingDirectory: repoPath);
  }

  Future<void> setUpstream(
    String repoPath,
    String branch,
    String upstream,
  ) async {
    await runner.run(
      ['branch', '--set-upstream-to=$upstream', branch],
      workingDirectory: repoPath,
    );
  }

  Future<void> unsetUpstream(String repoPath, String branch) async {
    await runner.run(
      ['branch', '--unset-upstream', branch],
      workingDirectory: repoPath,
    );
  }

  Future<void> createTag(
    String repoPath,
    String name, {
    String? sha,
    String? message,
    bool sign = false,
  }) async {
    final args = <String>[
      'tag',
      if (sign) '-s' else if (message != null) '-a',
      if (message != null) ...['-m', message],
      name,
      if (sha != null && sha.isNotEmpty) sha,
    ];
    await runner.run(args, workingDirectory: repoPath);
  }

  Future<void> deleteTag(String repoPath, String name) async {
    await runner.run(['tag', '-d', name], workingDirectory: repoPath);
  }

  Future<void> pushTag(
    String repoPath,
    String remote,
    String name,
  ) async {
    await runner.run(
      ['push', remote, 'refs/tags/$name'],
      workingDirectory: repoPath,
    );
  }

  Future<void> deleteRemoteTag(
    String repoPath,
    String remote,
    String name,
  ) async {
    await runner.run(
      ['push', '--delete', remote, 'refs/tags/$name'],
      workingDirectory: repoPath,
    );
  }

  // ---------------------------------------------------------------------------
  // Remotes
  // ---------------------------------------------------------------------------

  Future<List<GitRemote>> remotes(String repoPath) async {
    final res = await runner.run(
      const ['remote', '-v'],
      workingDirectory: repoPath,
      readOnly: true,
    );
    return GitParsers.parseRemotes(res.stdout);
  }

  Future<void> addRemote(String repoPath, String name, String url) async {
    await runner.run(
      ['remote', 'add', name, url],
      workingDirectory: repoPath,
    );
  }

  Future<void> renameRemote(
    String repoPath,
    String oldName,
    String newName,
  ) async {
    await runner.run(
      ['remote', 'rename', oldName, newName],
      workingDirectory: repoPath,
    );
  }

  Future<void> removeRemote(String repoPath, String name) async {
    await runner.run(['remote', 'remove', name], workingDirectory: repoPath);
  }

  Future<void> setRemoteUrl(
    String repoPath,
    String name,
    String url, {
    bool pushOnly = false,
  }) async {
    await runner.run(
      ['remote', 'set-url', if (pushOnly) '--push', name, url],
      workingDirectory: repoPath,
    );
  }

  Future<void> prune(String repoPath, String remote) async {
    await runner.run(['remote', 'prune', remote], workingDirectory: repoPath);
  }

  Future<CommandResult> fetch(
    String repoPath, {
    String? remote,
    bool all = false,
    bool prune = false,
    bool tags = false,
    void Function(GitProgress progress)? onProgress,
    CommandCancelToken? cancelToken,
    Map<String, String>? environment,
  }) {
    final args = <String>[
      'fetch',
      '--progress',
      if (all) '--all',
      if (prune) '--prune',
      if (tags) '--tags',
      if (!all && remote != null && remote.isNotEmpty) remote,
    ];
    return runner.runRemote(
      args,
      workingDirectory: repoPath,
      environment: environment,
      onProgress: onProgress,
      cancelToken: cancelToken,
    );
  }

  Future<CommandResult> pull(
    String repoPath, {
    PullMode mode = PullMode.merge,
    bool autostash = false,
    String? remote,
    String? branch,
    void Function(GitProgress progress)? onProgress,
    CommandCancelToken? cancelToken,
    Map<String, String>? environment,
  }) {
    final args = <String>[
      'pull',
      '--progress',
      switch (mode) {
        PullMode.merge => '--no-rebase',
        PullMode.rebase => '--rebase',
        PullMode.ffOnly => '--ff-only',
      },
      if (autostash) '--autostash',
      if (remote != null && remote.isNotEmpty) remote,
      if (branch != null && branch.isNotEmpty) branch,
    ];
    return runner.runRemote(
      args,
      workingDirectory: repoPath,
      conflictConfig: true,
      environment: environment,
      onProgress: onProgress,
      cancelToken: cancelToken,
    );
  }

  Future<CommandResult> push(
    String repoPath, {
    String? remote,
    String? refspec,
    bool setUpstream = false,
    bool forceWithLease = false,
    bool forceIfIncludes = false,
    bool tags = false,
    void Function(GitProgress progress)? onProgress,
    CommandCancelToken? cancelToken,
    Map<String, String>? environment,
  }) {
    final args = <String>[
      'push',
      '--progress',
      if (setUpstream) '--set-upstream',
      if (forceWithLease) '--force-with-lease',
      if (forceIfIncludes) '--force-if-includes',
      if (tags) '--tags',
      if (remote != null && remote.isNotEmpty) remote,
      if (refspec != null && refspec.isNotEmpty) refspec,
    ];
    return runner.runRemote(
      args,
      workingDirectory: repoPath,
      environment: environment,
      onProgress: onProgress,
      cancelToken: cancelToken,
    );
  }

  // ---------------------------------------------------------------------------
  // Config
  // ---------------------------------------------------------------------------

  Future<String?> globalConfig(String key) async {
    final res = await runner.run(
      ['config', '--global', '--get', key],
      readOnly: true,
      allowedExitCodes: const {0, 1},
    );
    if (res.exitCode == 1) return null;
    final val = res.stdout.trimRight();
    return val.isEmpty ? null : val;
  }

  Future<String> defaultBranchName() async {
    try {
      return await globalConfig('init.defaultBranch') ?? 'main';
    } catch (_) {
      return 'main';
    }
  }

  Future<String?> getConfig(
    String repoPath,
    String key, {
    String? scope,
  }) async {
    final args = <String>[
      'config',
      if (scope != null && scope.isNotEmpty) '--$scope',
      '--get',
      key,
    ];
    final res = await runner.run(
      args,
      workingDirectory: repoPath,
      readOnly: true,
      allowedExitCodes: const {0, 1},
    );
    if (res.exitCode == 1) return null;
    return res.stdout.trimRight();
  }

  Future<void> setConfig(
    String repoPath,
    String key,
    String value, {
    String? scope,
  }) async {
    await runner.run(
      [
        'config',
        if (scope != null && scope.isNotEmpty) '--$scope',
        key,
        value,
      ],
      workingDirectory: repoPath,
    );
  }

  Future<void> unsetConfig(
    String repoPath,
    String key, {
    String? scope,
  }) async {
    await runner.run(
      [
        'config',
        if (scope != null && scope.isNotEmpty) '--$scope',
        '--unset',
        key,
      ],
      workingDirectory: repoPath,
      allowedExitCodes: const {0, 5},
    );
  }

  Future<List<GitConfigEntry>> listConfig(String repoPath) async {
    final res = await runner.run(
      const ['config', '--list', '--show-scope', '-z'],
      workingDirectory: repoPath,
      readOnly: true,
    );
    return GitParsers.parseConfigList(res.stdout);
  }

  /// Lists all tracked directories at `HEAD` as POSIX-relative paths.
  /// Returns an empty list for repositories with no `HEAD` commit.
  Future<List<String>> trackedDirectories(String repoPath) async {
    final res = await runner.run(
      const ['ls-tree', '-r', '-d', '--name-only', '-z', 'HEAD'],
      workingDirectory: repoPath,
      readOnly: true,
      allowedExitCodes: const {0, 128},
    );
    if (res.exitCode != 0 || res.stdout.isEmpty) return const [];
    return res.stdout
        .split('\x00')
        .where((entry) => entry.isNotEmpty)
        .toList();
  }
}
