import 'package:smart_vcs_kit/smart_vcs_kit.dart';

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
class GitException implements Exception, CommandFailure {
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
  @override
  final String message;
  @override
  final String stderr;
  final String stdout;
  @override
  final int exitCode;
  @override
  final String commandLine;

  bool get isAuthError => kind == GitErrorKind.authFailed;
  bool get isNetworkError => kind == GitErrorKind.network;
  bool get isHostKeyError => kind == GitErrorKind.hostKeyUnknown;
  bool get isSshPassphraseError =>
      stderr.toLowerCase().contains('passphrase') ||
      stderr.toLowerCase().contains('permission denied (publickey)');

  /// Classifies a failed `git` command from stderr/stdout and exit code.
  ///
  /// Explicit network errors are checked before auth errors so an offline
  /// server never triggers a login prompt, while HTTP 401/403 ("unable to
  /// access ... returned error: 403") is still classified as [authFailed].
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

    // Check explicit network failures BEFORE auth failures.
    if (lower.contains('could not resolve host') ||
        lower.contains('connection refused') ||
        lower.contains('timed out') ||
        lower.contains('no route to host') ||
        lower.contains('network is unreachable') ||
        lower.contains('connection reset') ||
        lower.contains('could not connect to server') ||
        lower.contains('failed to connect to')) {
      return GitErrorKind.network;
    }

    if (lower.contains('authentication failed') ||
        lower.contains('could not read username') ||
        lower.contains('could not read password') ||
        lower.contains('enter passphrase') ||
        lower.contains('permission denied (publickey)') ||
        RegExp(r'\b40[13]\b').hasMatch(lower) ||
        lower.contains('invalid username or password') ||
        (lower.contains('repository not found') && lower.contains('fatal:'))) {
      return GitErrorKind.authFailed;
    }

    if (lower.contains('unable to access')) {
      return GitErrorKind.network;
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
        final hostMatch = RegExp(
          r"unable to access '([^']+)'|Could not resolve host:\s*(\S+)",
          caseSensitive: false,
        ).firstMatch(stderr);
        final target = hostMatch?.group(1) ?? hostMatch?.group(2);
        final header = target != null
            ? 'Remote unreachable ($target).'
            : 'Remote unreachable.';
        final firstLine = trimmed.split('\n').firstWhere(
          (l) => l.trim().isNotEmpty,
          orElse: () => 'Check your network/VPN connection or try again later.',
        );
        return '$header\n$firstLine';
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
