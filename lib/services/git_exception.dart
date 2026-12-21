/// Classified error category for a failed `git` invocation.
enum GitErrorKind {
  notARepository,
  authFailed,
  hostKeyUnknown,
  network,
  nonFastForward,
  mergeConflict,
  localChangesWouldBeOverwritten,
  indexLocked,
  untrackedWouldBeOverwritten,
  nothingToCommit,
  detachedHead,
  unknown,
}

/// Exception thrown when a `git` command fails.
class GitException implements Exception {
  const GitException({
    required this.kind,
    required this.message,
    required this.stderr,
    required this.exitCode,
    required this.commandLine,
    this.stdout = '',
  });

  factory GitException.fromResult({
    required String stderr,
    required String stdout,
    required int exitCode,
    required String commandLine,
  }) {
    final kind = classify(stderr: stderr, stdout: stdout, exitCode: exitCode);
    final message = describe(kind: kind, stderr: stderr, exitCode: exitCode);
    return GitException(
      kind: kind,
      message: message,
      stderr: stderr,
      stdout: stdout,
      exitCode: exitCode,
      commandLine: commandLine,
    );
  }

  final GitErrorKind kind;
  final String message;
  final String stderr;
  final String stdout;
  final int exitCode;
  final String commandLine;

  bool get isAuthError => kind == GitErrorKind.authFailed;
  bool get isNetworkError => kind == GitErrorKind.network;

  /// Classifies a failed `git` command from stderr/stdout and exit code.
  ///
  /// Network errors are intentionally checked before auth errors so an
  /// offline server never triggers a login prompt.
  static GitErrorKind classify({
    required String stderr,
    String stdout = '',
    int exitCode = 1,
  }) {
    final lower = stderr.toLowerCase();
    final combined = '$stderr\n$stdout'.toLowerCase();

    if (lower.contains('not a git repository')) {
      return GitErrorKind.notARepository;
    }

    if (lower.contains('host key verification failed')) {
      return GitErrorKind.hostKeyUnknown;
    }

    // Check network failures BEFORE auth failures.
    if (lower.contains('could not resolve host') ||
        lower.contains('connection refused') ||
        lower.contains('timed out') ||
        lower.contains('unable to access') ||
        lower.contains('no route to host') ||
        lower.contains('network is unreachable') ||
        lower.contains('connection reset')) {
      return GitErrorKind.network;
    }

    if (lower.contains('authentication failed') ||
        lower.contains('could not read username') ||
        lower.contains('permission denied (publickey)') ||
        RegExp(r'\b40[13]\b').hasMatch(lower) ||
        lower.contains('invalid username or password') ||
        lower.contains('repository not found') && lower.contains('fatal:')) {
      return GitErrorKind.authFailed;
    }

    if (lower.contains('[rejected]') ||
        lower.contains('fetch first') ||
        lower.contains('non-fast-forward')) {
      return GitErrorKind.nonFastForward;
    }

    if (combined.contains('conflict (') ||
        combined.contains('automatic merge failed')) {
      return GitErrorKind.mergeConflict;
    }

    if (lower.contains('index.lock') ||
        lower.contains('another git process seems to be running')) {
      return GitErrorKind.indexLocked;
    }

    if (lower.contains('untracked working tree files would be overwritten')) {
      return GitErrorKind.untrackedWouldBeOverwritten;
    }

    if (lower.contains('would be overwritten by merge') ||
        lower.contains('would be overwritten by checkout') ||
        lower.contains('please commit your changes or stash them')) {
      return GitErrorKind.localChangesWouldBeOverwritten;
    }

    if (combined.contains('nothing to commit') ||
        combined.contains('no changes added to commit')) {
      return GitErrorKind.nothingToCommit;
    }

    if (lower.contains('detached head') ||
        lower.contains('you are not currently on a branch')) {
      return GitErrorKind.detachedHead;
    }

    return GitErrorKind.unknown;
  }

  static String describe({
    required GitErrorKind kind,
    required String stderr,
    required int exitCode,
  }) {
    final trimmed = stderr.trim();
    switch (kind) {
      case GitErrorKind.notARepository:
        return 'This folder is not a Git repository.';
      case GitErrorKind.network:
        return 'Remote unreachable.\n'
            'Check your network/VPN connection or try again later.';
      case GitErrorKind.authFailed:
        return 'Authentication failed for the remote repository.';
      case GitErrorKind.hostKeyUnknown:
        return 'SSH host key verification failed.';
      case GitErrorKind.indexLocked:
        return 'The Git index is locked by another process (.git/index.lock).';
      case GitErrorKind.nonFastForward:
        return 'Push rejected because the remote contains newer commits.';
      case GitErrorKind.mergeConflict:
        return 'Merge conflict detected. Resolve conflicts to continue.';
      case GitErrorKind.localChangesWouldBeOverwritten:
        return 'Local changes would be overwritten. Commit or stash them first.';
      case GitErrorKind.untrackedWouldBeOverwritten:
        return 'Untracked files would be overwritten by this operation.';
      case GitErrorKind.nothingToCommit:
        return 'Nothing to commit.';
      case GitErrorKind.detachedHead:
        return 'Repository is in a detached HEAD state.';
      case GitErrorKind.unknown:
        return trimmed.isNotEmpty
            ? trimmed
            : 'Git command failed (exit $exitCode).';
    }
  }

  @override
  String toString() => message.isNotEmpty ? message : stderr;
}
