import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:smart_vcs_kit/smart_vcs_kit.dart';

import '../models/git_models.dart';
import 'git_exception.dart';
import 'git_parsers.dart';
import 'git_service.dart';

enum ResetMode { soft, mixed, hard, keep }

class ConflictVersions {
  const ConflictVersions({
    required this.base,
    required this.ours,
    required this.theirs,
  });

  final String? base;
  final String? ours;
  final String? theirs;
}

class GitGrepMatch {
  const GitGrepMatch({
    required this.path,
    required this.lineNumber,
    required this.text,
  });

  final String path;
  final int lineNumber;
  final String text;
}

class SigningSettings {
  const SigningSettings({
    this.enabled = false,
    this.format = 'openpgp',
    this.signingKey = '',
  });

  final bool enabled;
  final String format;
  final String signingKey;
}

/// Advanced Git operations extending [GitService].
extension GitServiceAdvanced on GitService {
  // ---------------------------------------------------------------------------
  // Integration: merge, rebase, cherry-pick, revert, reset
  // ---------------------------------------------------------------------------

  Future<CommandResult> merge(
    String repoPath,
    String ref, {
    bool noFf = false,
    bool ffOnly = false,
    bool squash = false,
    bool noCommit = false,
    String? message,
  }) {
    final args = <String>[
      'merge',
      if (noFf || noCommit) '--no-ff',
      if (ffOnly) '--ff-only',
      if (squash) '--squash',
      if (noCommit) '--no-commit',
      if (message != null && message.isNotEmpty) ...['-m', message],
      ref,
    ];
    return runner.runConflict(args, workingDirectory: repoPath);
  }

  Future<void> abortMerge(String repoPath) async {
    await runner.run(const ['merge', '--abort'], workingDirectory: repoPath);
  }

  Future<CommandResult> rebase(
    String repoPath,
    String onto, {
    bool autostash = false,
  }) {
    return runner.runConflict(
      ['rebase', if (autostash) '--autostash', onto],
      workingDirectory: repoPath,
    );
  }

  Future<CommandResult> rebaseContinue(String repoPath) {
    return runner.runConflict(
      const ['rebase', '--continue'],
      workingDirectory: repoPath,
      editor: 'true',
    );
  }

  Future<CommandResult> rebaseSkip(String repoPath) {
    return runner.run(
      const ['rebase', '--skip'],
      workingDirectory: repoPath,
    );
  }

  Future<void> rebaseAbort(String repoPath) async {
    await runner.run(const ['rebase', '--abort'], workingDirectory: repoPath);
  }

  /// Runs an interactive rebase from [base] using the supplied [items].
  Future<CommandResult> interactiveRebase(
    String repoPath,
    String base,
    List<RebaseTodoItem> items,
  ) async {
    final mergeCheck = await runner.run(
      ['rev-list', '--merges', '$base..HEAD'],
      workingDirectory: repoPath,
      readOnly: true,
    );
    if (mergeCheck.stdout.trim().isNotEmpty) {
      throw GitException(
        kind: GitErrorKind.unknown,
        message:
            'Interactive rebase cannot proceed: the selected range contains merge commits.',
        stderr:
            'Interactive rebase cannot proceed: the selected range contains merge commits.',
        exitCode: 1,
        commandLine: 'git rev-list --merges $base..HEAD',
      );
    }

    final gitDirRes = await runner.run(
      const ['rev-parse', '--git-dir'],
      workingDirectory: repoPath,
      readOnly: true,
    );
    final rawGitDir = gitDirRes.stdout.trim();
    final gitDir = p.isAbsolute(rawGitDir)
        ? rawGitDir
        : p.normalize(p.join(repoPath, rawGitDir));
    final rebaseDir = Directory(p.join(gitDir, 'smart-git-rebase'));
    await rebaseDir.create(recursive: true);

    try {
      final todoFile = File(p.join(rebaseDir.path, 'todo.txt'));
      final lines = <String>[];
      var msgIdx = 0;

      for (final item in items) {
        if (item.action == RebaseTodoAction.reword &&
            item.newMessage != null &&
            item.newMessage!.isNotEmpty) {
          final msgFile = File(p.join(rebaseDir.path, 'msg_${msgIdx++}.txt'));
          await msgFile.writeAsString(item.newMessage!);
          lines.add('pick ${item.sha} ${item.subject}');
          lines.add(
            'exec git commit --amend --allow-empty -F "${msgFile.path}"',
          );
        } else {
          lines.add('${item.action.name} ${item.sha} ${item.subject}');
        }
      }
      await todoFile.writeAsString('${lines.join('\n')}\n');

      final scriptPath = p.join(
        rebaseDir.path,
        Platform.isWindows ? 'seq_editor.cmd' : 'seq_editor.sh',
      );
      final scriptFile = File(scriptPath);
      if (Platform.isWindows) {
        await scriptFile.writeAsString(
          '@echo off\r\ncopy /Y "${todoFile.path}" "%~1" >nul\r\n',
        );
      } else {
        await scriptFile.writeAsString(
          '#!/bin/sh\ncp "${todoFile.path}" "\$1"\n',
        );
        await Process.run('chmod', ['+x', scriptPath]);
      }

      return await runner.run(
        ['rebase', '-i', base],
        workingDirectory: repoPath,
        editor: 'true',
        environment: {
          'GIT_SEQUENCE_EDITOR': scriptPath,
          'GIT_EDITOR': 'true',
        },
      );
    } finally {
      final rebaseMergeDir = Directory(p.join(gitDir, 'rebase-merge'));
      if (!await rebaseMergeDir.exists() && await rebaseDir.exists()) {
        await rebaseDir.delete(recursive: true);
      }
    }
  }

  Future<CommandResult> cherryPick(
    String repoPath,
    List<String> shas, {
    bool noCommit = false,
    int? mainline,
  }) {
    return runner.runConflict(
      [
        'cherry-pick',
        if (noCommit) '--no-commit',
        if (mainline != null) ...['-m', '$mainline'],
        ...shas,
      ],
      workingDirectory: repoPath,
    );
  }

  Future<void> cherryPickContinue(String repoPath) async {
    await runner.runConflict(
      const ['cherry-pick', '--continue'],
      workingDirectory: repoPath,
      editor: 'true',
    );
  }

  Future<void> cherryPickSkip(String repoPath) async {
    await runner.run(
      const ['cherry-pick', '--skip'],
      workingDirectory: repoPath,
    );
  }

  Future<void> cherryPickAbort(String repoPath) async {
    await runner.run(
      const ['cherry-pick', '--abort'],
      workingDirectory: repoPath,
    );
  }

  Future<CommandResult> revert(
    String repoPath,
    List<String> shas, {
    bool noCommit = false,
    int? mainline,
  }) {
    return runner.runConflict(
      [
        'revert',
        if (noCommit) '--no-commit',
        if (mainline != null) ...['-m', '$mainline'],
        ...shas,
      ],
      workingDirectory: repoPath,
    );
  }

  Future<void> revertContinue(String repoPath) async {
    await runner.runConflict(
      const ['revert', '--continue'],
      workingDirectory: repoPath,
      editor: 'true',
    );
  }

  Future<void> revertAbort(String repoPath) async {
    await runner.run(const ['revert', '--abort'], workingDirectory: repoPath);
  }

  Future<void> reset(
    String repoPath,
    String sha, {
    ResetMode mode = ResetMode.mixed,
  }) async {
    await runner.run(
      ['reset', '--${mode.name}', sha],
      workingDirectory: repoPath,
    );
  }

  // ---------------------------------------------------------------------------
  // Conflicts
  // ---------------------------------------------------------------------------

  Future<String?> _showStageOrNull(
    String repoPath,
    int stage,
    String path,
  ) async {
    final res = await runner.run(
      ['show', ':$stage:$path'],
      workingDirectory: repoPath,
      readOnly: true,
      allowedExitCodes: const {0, 128},
    );
    if (res.exitCode != 0) return null;
    return res.stdout;
  }

  Future<ConflictVersions> conflictVersions(
    String repoPath,
    String path,
  ) async {
    final base = await _showStageOrNull(repoPath, 1, path);
    final ours = await _showStageOrNull(repoPath, 2, path);
    final theirs = await _showStageOrNull(repoPath, 3, path);
    return ConflictVersions(base: base, ours: ours, theirs: theirs);
  }

  Future<void> resolveUseOurs(String repoPath, String path) async {
    await runner.run(
      ['checkout', '--ours', '--', path],
      workingDirectory: repoPath,
    );
    await stage(repoPath, [path]);
  }

  Future<void> resolveUseTheirs(String repoPath, String path) async {
    await runner.run(
      ['checkout', '--theirs', '--', path],
      workingDirectory: repoPath,
    );
    await stage(repoPath, [path]);
  }

  Future<void> resolveByDelete(String repoPath, String path) async {
    await runner.run(
      ['rm', '--', path],
      workingDirectory: repoPath,
    );
  }

  Future<void> markResolved(String repoPath, String path) =>
      stage(repoPath, [path]);

  Future<void> markUnresolved(String repoPath, String path) async {
    await runner.run(
      ['checkout', '-m', '--', path],
      workingDirectory: repoPath,
    );
  }

  // ---------------------------------------------------------------------------
  // Stash
  // ---------------------------------------------------------------------------

  Future<void> stashPush(
    String repoPath, {
    String? message,
    bool includeUntracked = false,
    bool keepIndex = false,
    bool staged = false,
    List<String> paths = const [],
  }) async {
    final args = <String>[
      'stash',
      'push',
      if (includeUntracked) '--include-untracked',
      if (keepIndex) '--keep-index',
      if (staged) '--staged',
      if (message != null && message.isNotEmpty) ...['-m', message],
      if (paths.isNotEmpty) ...['--', ...paths],
    ];
    await runner.run(args, workingDirectory: repoPath);
  }

  Future<List<GitStash>> stashList(String repoPath) async {
    final res = await runner.run(
      const ['stash', 'list', '--format=%gd%x1f%H%x1f%ct%x1f%gs%x1e'],
      workingDirectory: repoPath,
      readOnly: true,
    );
    return GitParsers.parseStashList(res.stdout);
  }

  Future<void> stashApply(
    String repoPath,
    int index, {
    bool restoreIndex = false,
  }) async {
    await runner.runConflict(
      ['stash', 'apply', if (restoreIndex) '--index', 'stash@{$index}'],
      workingDirectory: repoPath,
    );
  }

  Future<void> stashPop(
    String repoPath, {
    int index = 0,
    bool restoreIndex = false,
  }) async {
    await runner.runConflict(
      ['stash', 'pop', if (restoreIndex) '--index', 'stash@{$index}'],
      workingDirectory: repoPath,
    );
  }

  Future<void> stashDrop(String repoPath, int index) async {
    await runner.run(
      ['stash', 'drop', 'stash@{$index}'],
      workingDirectory: repoPath,
    );
  }

  Future<GitDiffResult> stashShow(String repoPath, int index) async {
    final res = await runner.run(
      ['stash', 'show', '-p', '--include-untracked', 'stash@{$index}'],
      workingDirectory: repoPath,
      readOnly: true,
      isDiff: true,
    );
    final files = await parseInBackground(res.stdout, UnifiedDiffParser.parse);
    return GitDiffResult(raw: res.stdout, files: files);
  }

  Future<void> stashBranch(
    String repoPath,
    String branchName,
    int index,
  ) async {
    await runner.run(
      ['stash', 'branch', branchName, 'stash@{$index}'],
      workingDirectory: repoPath,
    );
  }

  // ---------------------------------------------------------------------------
  // Worktrees
  // ---------------------------------------------------------------------------

  Future<List<GitWorktree>> worktreeList(String repoPath) async {
    final res = await runner.run(
      const ['worktree', 'list', '--porcelain', '-z'],
      workingDirectory: repoPath,
      readOnly: true,
    );
    return GitParsers.parseWorktrees(res.stdout);
  }

  Future<void> worktreeAdd(
    String repoPath,
    String path, {
    String? branch,
    String? newBranch,
    bool detach = false,
  }) async {
    final args = <String>[
      'worktree',
      'add',
      if (detach) '--detach',
      if (newBranch != null && newBranch.isNotEmpty) ...['-b', newBranch],
      path,
      if (branch != null && branch.isNotEmpty) branch,
    ];
    await runner.run(args, workingDirectory: repoPath);
  }

  Future<void> worktreeRemove(
    String repoPath,
    String path, {
    bool force = false,
  }) async {
    await runner.run(
      ['worktree', 'remove', if (force) '--force', path],
      workingDirectory: repoPath,
    );
  }

  Future<void> worktreePrune(String repoPath) async {
    await runner.run(const ['worktree', 'prune'], workingDirectory: repoPath);
  }

  Future<void> worktreeLock(
    String repoPath,
    String path, {
    String? reason,
  }) async {
    await runner.run(
      [
        'worktree',
        'lock',
        if (reason != null && reason.isNotEmpty) ...['--reason', reason],
        path,
      ],
      workingDirectory: repoPath,
    );
  }

  Future<void> worktreeUnlock(String repoPath, String path) async {
    await runner.run(
      ['worktree', 'unlock', path],
      workingDirectory: repoPath,
    );
  }

  // ---------------------------------------------------------------------------
  // Submodules
  // ---------------------------------------------------------------------------

  Future<List<GitSubmodule>> submoduleStatus(String repoPath) async {
    final res = await runner.run(
      const ['submodule', 'status', '--recursive'],
      workingDirectory: repoPath,
      readOnly: true,
    );
    return GitParsers.parseSubmodules(res.stdout);
  }

  Future<void> submoduleInit(String repoPath) async {
    await runner.run(const ['submodule', 'init'], workingDirectory: repoPath);
  }

  Future<void> submoduleUpdate(
    String repoPath, {
    bool init = false,
    bool recursive = false,
    bool remote = false,
  }) async {
    await runner.run(
      [
        'submodule',
        'update',
        if (init) '--init',
        if (recursive) '--recursive',
        if (remote) '--remote',
      ],
      workingDirectory: repoPath,
    );
  }

  Future<void> submoduleSync(String repoPath) async {
    await runner.run(
      const ['submodule', 'sync', '--recursive'],
      workingDirectory: repoPath,
    );
  }

  Future<void> submoduleAdd(String repoPath, String url, String path) async {
    await runner.run(
      ['submodule', 'add', url, path],
      workingDirectory: repoPath,
    );
  }

  // ---------------------------------------------------------------------------
  // Housekeeping: clean, gitignore, gc, fsck
  // ---------------------------------------------------------------------------

  Future<List<String>> cleanPreview(
    String repoPath, {
    bool dirs = false,
    bool ignored = false,
  }) async {
    final res = await runner.run(
      ['clean', '-n', if (dirs) '-d', if (ignored) '-x'],
      workingDirectory: repoPath,
      readOnly: true,
    );
    return res.stdout
        .split('\n')
        .map((l) => l.trim())
        .where((l) => l.startsWith('Would remove '))
        .map((l) => l.substring('Would remove '.length))
        .toList();
  }

  Future<void> clean(
    String repoPath, {
    bool dirs = false,
    bool ignored = false,
    List<String> paths = const [],
  }) async {
    await runner.run(
      [
        'clean',
        '-f',
        if (dirs) '-d',
        if (ignored) '-x',
        if (paths.isNotEmpty) ...['--', ...paths],
      ],
      workingDirectory: repoPath,
    );
  }

  Future<void> addToGitignore(
    String repoPath,
    String pattern, {
    bool localExclude = false,
  }) async {
    final targetPath = localExclude
        ? await gitPath(repoPath, 'info/exclude')
        : p.join(repoPath, '.gitignore');
    final file = File(targetPath);
    await file.parent.create(recursive: true);
    final existing = await file.exists() ? await file.readAsString() : '';
    final sep = existing.isEmpty || existing.endsWith('\n') ? '' : '\n';
    await file.writeAsString('$existing$sep$pattern\n');
  }

  Future<String?> checkIgnore(String repoPath, String path) async {
    final res = await runner.run(
      ['check-ignore', '-v', path],
      workingDirectory: repoPath,
      readOnly: true,
      allowedExitCodes: const {0, 1},
    );
    if (res.exitCode == 1) return null;
    final trimmed = res.stdout.trim();
    return trimmed.isEmpty ? null : trimmed;
  }

  Future<void> gc(String repoPath) async {
    await runner.run(const ['gc'], workingDirectory: repoPath);
  }

  Future<String> fsck(String repoPath) async {
    final res = await runner.run(
      const ['fsck', '--full'],
      workingDirectory: repoPath,
      readOnly: true,
      allowedExitCodes: const {0, 2, 4, 6},
    );
    return '${res.stdout}\n${res.stderr}'.trim();
  }

  // ---------------------------------------------------------------------------
  // Bisect
  // ---------------------------------------------------------------------------

  Future<CommandResult> bisectStart(
    String repoPath,
    String bad,
    String good,
  ) => runner.run(
    ['bisect', 'start', bad, good],
    workingDirectory: repoPath,
  );

  Future<CommandResult> bisectGood(String repoPath) =>
      runner.run(const ['bisect', 'good'], workingDirectory: repoPath);

  Future<CommandResult> bisectBad(String repoPath) =>
      runner.run(const ['bisect', 'bad'], workingDirectory: repoPath);

  Future<CommandResult> bisectSkip(String repoPath) =>
      runner.run(const ['bisect', 'skip'], workingDirectory: repoPath);

  Future<void> bisectReset(String repoPath) async {
    await runner.run(const ['bisect', 'reset'], workingDirectory: repoPath);
  }

  Future<String> bisectLog(String repoPath) async {
    final res = await runner.run(
      const ['bisect', 'log'],
      workingDirectory: repoPath,
      readOnly: true,
    );
    return res.stdout;
  }

  // ---------------------------------------------------------------------------
  // Patches & archives
  // ---------------------------------------------------------------------------

  Future<List<String>> formatPatch(
    String repoPath,
    String range,
    String outDir, {
    int? maxCount,
  }) async {
    await Directory(outDir).create(recursive: true);
    final res = await runner.run(
      [
        'format-patch',
        '-o',
        outDir,
        if (maxCount != null) '-$maxCount',
        range,
      ],
      workingDirectory: repoPath,
    );
    return res.stdout
        .split('\n')
        .map((l) => l.trim())
        .where((l) => l.isNotEmpty)
        .toList();
  }

  Future<CommandResult> am(
    String repoPath,
    List<String> files, {
    bool threeWay = false,
  }) => runner.runConflict(
    ['am', if (threeWay) '-3', ...files],
    workingDirectory: repoPath,
  );

  Future<void> amAbort(String repoPath) async {
    await runner.run(const ['am', '--abort'], workingDirectory: repoPath);
  }

  Future<void> amContinue(String repoPath) async {
    await runner.runConflict(
      const ['am', '--continue'],
      workingDirectory: repoPath,
    );
  }

  Future<void> applyFile(
    String repoPath,
    String patchFile, {
    bool check = false,
    bool threeWay = false,
    bool cached = false,
  }) async {
    await runner.run(
      [
        'apply',
        if (check) '--check',
        if (threeWay) '--3way',
        if (cached) '--cached',
        patchFile,
      ],
      workingDirectory: repoPath,
    );
  }

  Future<void> archive(
    String repoPath,
    String ref,
    String outFile, {
    String format = 'zip',
  }) async {
    await runner.run(
      ['archive', '--format=$format', '--output=$outFile', ref],
      workingDirectory: repoPath,
    );
  }

  // ---------------------------------------------------------------------------
  // LFS
  // ---------------------------------------------------------------------------

  Future<bool> hasLfs() async {
    try {
      final res = await runner.run(const ['lfs', 'version']);
      return res.isSuccess;
    } on GitException {
      return false;
    }
  }

  Future<void> lfsTrack(String repoPath, String pattern) async {
    await runner.run(
      ['lfs', 'track', pattern],
      workingDirectory: repoPath,
    );
  }

  Future<void> lfsUntrack(String repoPath, String pattern) async {
    await runner.run(
      ['lfs', 'untrack', pattern],
      workingDirectory: repoPath,
    );
  }

  Future<void> lfsPull(String repoPath) async {
    await runner.run(const ['lfs', 'pull'], workingDirectory: repoPath);
  }

  Future<String> lfsLocks(String repoPath) async {
    final res = await runner.run(
      const ['lfs', 'locks'],
      workingDirectory: repoPath,
      readOnly: true,
    );
    return res.stdout;
  }

  Future<void> lfsLock(String repoPath, String path) async {
    await runner.run(['lfs', 'lock', path], workingDirectory: repoPath);
  }

  Future<void> lfsUnlock(String repoPath, String path) async {
    await runner.run(['lfs', 'unlock', path], workingDirectory: repoPath);
  }

  // ---------------------------------------------------------------------------
  // Sparse checkout
  // ---------------------------------------------------------------------------

  Future<void> sparseInit(String repoPath, {bool cone = true}) async {
    await runner.run(
      ['sparse-checkout', 'init', if (cone) '--cone'],
      workingDirectory: repoPath,
    );
  }

  Future<void> sparseSet(String repoPath, List<String> dirs) async {
    await runner.run(
      ['sparse-checkout', 'set', ...dirs],
      workingDirectory: repoPath,
    );
  }

  Future<List<String>> sparseList(String repoPath) async {
    final res = await runner.run(
      const ['sparse-checkout', 'list'],
      workingDirectory: repoPath,
      readOnly: true,
    );
    return res.stdout
        .split('\n')
        .map((l) => l.trim())
        .where((l) => l.isNotEmpty)
        .toList();
  }

  Future<void> sparseDisable(String repoPath) async {
    await runner.run(
      const ['sparse-checkout', 'disable'],
      workingDirectory: repoPath,
    );
  }

  // ---------------------------------------------------------------------------
  // Search & signing
  // ---------------------------------------------------------------------------

  Future<List<GitGrepMatch>> grep(
    String repoPath,
    String pattern, {
    String? rev,
    bool ignoreCase = false,
    bool regex = false,
  }) async {
    final res = await runner.run(
      [
        'grep',
        '-n',
        '-z',
        if (ignoreCase) '-i',
        if (!regex) '-F',
        '-e',
        pattern,
        if (rev != null && rev.isNotEmpty) rev,
      ],
      workingDirectory: repoPath,
      readOnly: true,
      allowedExitCodes: const {0, 1},
    );
    if (res.exitCode == 1 || res.stdout.isEmpty) return const [];
    final matches = <GitGrepMatch>[];
    for (final line in res.stdout.split('\n')) {
      if (line.isEmpty) continue;
      final parts = line.split('\x00');
      if (parts.length < 3) continue;
      final lineNum = int.tryParse(parts[1]) ?? 0;
      matches.add(
        GitGrepMatch(
          path: parts[0],
          lineNumber: lineNum,
          text: parts.sublist(2).join('\x00'),
        ),
      );
    }
    return matches;
  }

  Future<SigningSettings> readSigningSettings(String repoPath) async {
    final enabled = await getConfig(repoPath, 'commit.gpgsign');
    final format = await getConfig(repoPath, 'gpg.format');
    final key = await getConfig(repoPath, 'user.signingkey');
    return SigningSettings(
      enabled: enabled?.toLowerCase() == 'true',
      format: (format == null || format.isEmpty) ? 'openpgp' : format,
      signingKey: key ?? '',
    );
  }

  Future<void> writeSigningSettings(
    String repoPath,
    SigningSettings settings, {
    String scope = 'local',
  }) async {
    await setConfig(
      repoPath,
      'commit.gpgsign',
      settings.enabled ? 'true' : 'false',
      scope: scope,
    );
    await setConfig(repoPath, 'gpg.format', settings.format, scope: scope);
    if (settings.signingKey.isNotEmpty) {
      await setConfig(
        repoPath,
        'user.signingkey',
        settings.signingKey,
        scope: scope,
      );
    }
  }
}
