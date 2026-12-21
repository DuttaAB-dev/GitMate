import 'dart:ui' show Brightness, Color;

/// Semantic status category for a Git file entry.
enum GitStatusKind {
  modified,
  added,
  deleted,
  renamed,
  copied,
  typeChanged,
  untracked,
  conflicted,
  ignored,
  normal,
  submodule;

  String get label => switch (this) {
    GitStatusKind.modified => 'Modified',
    GitStatusKind.added => 'Added',
    GitStatusKind.deleted => 'Deleted',
    GitStatusKind.renamed => 'Renamed',
    GitStatusKind.copied => 'Copied',
    GitStatusKind.typeChanged => 'Type changed',
    GitStatusKind.untracked => 'Untracked',
    GitStatusKind.conflicted => 'Conflicted',
    GitStatusKind.ignored => 'Ignored',
    GitStatusKind.normal => 'Unchanged',
    GitStatusKind.submodule => 'Submodule',
  };

  /// Colour table matching the design spec (D1) and `SvnStatusKind.badgeColor`.
  Color badgeColor(Brightness brightness) {
    final isDark = brightness == Brightness.dark;
    return switch (this) {
      GitStatusKind.modified =>
        isDark ? const Color(0xFF58A6FF) : const Color(0xFF0969DA),
      GitStatusKind.added =>
        isDark ? const Color(0xFF3FB950) : const Color(0xFF1A7F37),
      GitStatusKind.deleted =>
        isDark ? const Color(0xFFF85149) : const Color(0xFFCF222E),
      GitStatusKind.renamed || GitStatusKind.copied =>
        isDark ? const Color(0xFFBC8CFF) : const Color(0xFF8250DF),
      GitStatusKind.typeChanged || GitStatusKind.submodule =>
        isDark ? const Color(0xFF39C5CF) : const Color(0xFF1B7C83),
      GitStatusKind.conflicted =>
        isDark ? const Color(0xFFD29922) : const Color(0xFF9A6700),
      GitStatusKind.untracked =>
        isDark ? const Color(0xFF9E9E9E) : const Color(0xFF6E7781),
      GitStatusKind.ignored || GitStatusKind.normal =>
        isDark ? const Color(0xFF7C7C7C) : const Color(0xFF8C959F),
    };
  }

  bool get isDirty => this != GitStatusKind.normal && this != GitStatusKind.ignored;
}

/// Filter options for the file status table.
enum GitStatusFilter {
  changes('Changes'),
  staged('Staged'),
  unstaged('Unstaged'),
  untracked('Untracked'),
  conflicted('Conflicted'),
  ignored('Ignored'),
  all('All files');

  const GitStatusFilter(this.label);
  final String label;
}

/// Single file entry parsed from `git status --porcelain=v2 -z`.
class GitFileStatus {
  const GitFileStatus({
    required this.path,
    this.origPath,
    this.indexStatus = '.',
    this.worktreeStatus = '.',
    this.isUntracked = false,
    this.isIgnored = false,
    this.isConflicted = false,
    this.conflictKind,
    this.submodule,
    this.isDirectory = false,
  });

  final String path;
  final String? origPath;
  final String indexStatus;
  final String worktreeStatus;
  final bool isUntracked;
  final bool isIgnored;
  final bool isConflicted;
  final String? conflictKind;
  final String? submodule;
  final bool isDirectory;

  bool get isStaged =>
      !isUntracked && !isIgnored && !isConflicted && indexStatus != '.';

  bool get isUnstaged =>
      isUntracked ||
      (!isIgnored && !isConflicted && worktreeStatus != '.');

  bool get isPartiallyStaged => isStaged && isUnstaged;

  /// Tri-state value for `StageCheckbox`:
  /// - `true`: staged (no unstaged changes)
  /// - `false`: unstaged / untracked
  /// - `null`: partially staged (both staged and unstaged changes)
  bool? get stageState {
    if (isPartiallyStaged) return null;
    if (isStaged) return true;
    return false;
  }

  /// Two-letter `XY` status badge (e.g. `M·`, `·M`, `MM`, `??`, `UU`).
  String get xyBadge {
    if (isUntracked) return '??';
    if (isIgnored) return '!!';
    final x = indexStatus == '.' ? '·' : indexStatus;
    final y = worktreeStatus == '.' ? '·' : worktreeStatus;
    return '$x$y';
  }

  String get statusTooltip {
    if (isUntracked) return 'Untracked file';
    if (isIgnored) return 'Ignored file';
    if (isConflicted) return 'Conflict ($indexStatus$worktreeStatus)';
    final parts = <String>[];
    if (indexStatus != '.') {
      parts.add('Staged: ${_codeLabel(indexStatus)}');
    }
    if (worktreeStatus != '.') {
      parts.add('Unstaged: ${_codeLabel(worktreeStatus)}');
    }
    return parts.isEmpty ? 'Unchanged' : parts.join(' / ');
  }

  static String _codeLabel(String code) => switch (code) {
    'M' => 'modified',
    'A' => 'added',
    'D' => 'deleted',
    'R' => 'renamed',
    'C' => 'copied',
    'T' => 'type changed',
    'U' => 'unmerged',
    _ => code,
  };

  GitStatusKind get displayKind {
    if (isConflicted) return GitStatusKind.conflicted;
    if (isUntracked) return GitStatusKind.untracked;
    if (isIgnored) return GitStatusKind.ignored;
    final code = indexStatus != '.' ? indexStatus : worktreeStatus;
    return switch (code) {
      'M' => GitStatusKind.modified,
      'A' => GitStatusKind.added,
      'D' => GitStatusKind.deleted,
      'R' => GitStatusKind.renamed,
      'C' => GitStatusKind.copied,
      'T' => GitStatusKind.typeChanged,
      'U' => GitStatusKind.conflicted,
      _ => submodule != null && submodule != 'N...'
          ? GitStatusKind.submodule
          : GitStatusKind.normal,
    };
  }
}

/// Branch header information parsed from `git status --porcelain=v2 --branch`.
class GitBranchStatus {
  const GitBranchStatus({
    this.head = '',
    this.oid = '',
    this.upstream,
    this.ahead = 0,
    this.behind = 0,
    this.isDetached = false,
    this.isInitial = false,
    this.stashCount = 0,
  });

  final String head;
  final String oid;
  final String? upstream;
  final int ahead;
  final int behind;
  final bool isDetached;
  final bool isInitial;
  final int stashCount;

  String get displayBranch {
    if (isDetached) {
      return oid.length >= 7 ? oid.substring(0, 7) : oid;
    }
    return head.isEmpty ? '(HEAD)' : head;
  }
}

/// Parsed commit record from `git log`.
class GitCommit {
  const GitCommit({
    required this.sha,
    required this.parents,
    required this.authorName,
    required this.authorEmail,
    required this.authorTime,
    required this.committerName,
    required this.committerEmail,
    required this.commitTime,
    required this.refs,
    required this.subject,
    required this.body,
  });

  final String sha;
  final List<String> parents;
  final String authorName;
  final String authorEmail;
  final DateTime? authorTime;
  final String committerName;
  final String committerEmail;
  final DateTime? commitTime;
  final List<String> refs;
  final String subject;
  final String body;

  String get shortSha => sha.length >= 7 ? sha.substring(0, 7) : sha;
  bool get isMerge => parents.length > 1;
}

enum GitRefKind { localBranch, remoteBranch, tag, stash, head }

/// Reference entry parsed from `git for-each-ref`.
class GitRef {
  const GitRef({
    required this.fullName,
    required this.shortName,
    required this.kind,
    required this.sha,
    this.upstream,
    this.ahead = 0,
    this.behind = 0,
    this.isUpstreamGone = false,
    this.isHead = false,
    this.subject = '',
    this.date,
    this.peeledSha,
  });

  final String fullName;
  final String shortName;
  final GitRefKind kind;
  final String sha;
  final String? upstream;
  final int ahead;
  final int behind;
  final bool isUpstreamGone;
  final bool isHead;
  final String subject;
  final DateTime? date;
  final String? peeledSha;
}

class GitRemote {
  const GitRemote({
    required this.name,
    this.fetchUrl = '',
    this.pushUrl = '',
  });

  final String name;
  final String fetchUrl;
  final String pushUrl;
}

class GitStash {
  const GitStash({
    required this.index,
    required this.sha,
    required this.message,
    this.branch,
    this.date,
  });

  final int index;
  final String sha;
  final String message;
  final String? branch;
  final DateTime? date;
}

class GitWorktree {
  const GitWorktree({
    required this.path,
    this.head,
    this.branch,
    this.isBare = false,
    this.isDetached = false,
    this.isLocked = false,
    this.lockReason,
    this.isPrunable = false,
  });

  final String path;
  final String? head;
  final String? branch;
  final bool isBare;
  final bool isDetached;
  final bool isLocked;
  final String? lockReason;
  final bool isPrunable;
}

class GitSubmodule {
  const GitSubmodule({
    required this.path,
    required this.sha,
    this.describe,
    this.state = '',
  });

  final String path;
  final String sha;
  final String? describe;

  /// Status prefix char from `git submodule status`: `' '`, `'-'`, `'+'`, `'U'`.
  final String state;
}

class GitBlameLine {
  const GitBlameLine({
    required this.lineNumber,
    required this.sha,
    required this.author,
    required this.authorEmail,
    required this.authorTime,
    required this.summary,
    required this.content,
  });

  final int lineNumber;
  final String sha;
  final String author;
  final String authorEmail;
  final DateTime? authorTime;
  final String summary;
  final String content;

  String get shortSha => sha.length >= 7 ? sha.substring(0, 7) : sha;
}

class GitConfigEntry {
  const GitConfigEntry({
    required this.scope,
    required this.key,
    required this.value,
  });

  final String scope;
  final String key;
  final String value;
}

class GitChangedFile {
  const GitChangedFile({
    required this.status,
    required this.path,
    this.oldPath,
  });

  final String status;
  final String path;
  final String? oldPath;
}

class GitTreeEntry {
  const GitTreeEntry({
    required this.mode,
    required this.type,
    required this.sha,
    required this.size,
    required this.path,
  });

  final String mode;
  final String type;
  final String sha;
  final int? size;
  final String path;
}

enum RepoOperationKind {
  none,
  merging,
  rebasing,
  cherryPicking,
  reverting,
  bisecting,
  applyingMailbox,
}

class RepoOperationState {
  const RepoOperationState({
    this.kind = RepoOperationKind.none,
    this.isInteractive = false,
    this.currentStep,
    this.totalSteps,
  });

  static const RepoOperationState none = RepoOperationState();

  final RepoOperationKind kind;
  final bool isInteractive;
  final int? currentStep;
  final int? totalSteps;

  bool get isInProgress => kind != RepoOperationKind.none;

  String get label => switch (kind) {
    RepoOperationKind.none => '',
    RepoOperationKind.merging => 'Merging',
    RepoOperationKind.rebasing => isInteractive
        ? _stepLabel('Interactive rebase')
        : _stepLabel('Rebasing'),
    RepoOperationKind.cherryPicking => 'Cherry-picking',
    RepoOperationKind.reverting => 'Reverting',
    RepoOperationKind.bisecting => 'Bisecting',
    RepoOperationKind.applyingMailbox => _stepLabel('Applying patch'),
  };

  String _stepLabel(String base) {
    if (currentStep != null && totalSteps != null) {
      return '$base ($currentStep/$totalSteps)';
    }
    return base;
  }
}

/// Action for an interactive rebase todo item.
enum RebaseTodoAction { pick, reword, edit, squash, fixup, drop }

class RebaseTodoItem {
  const RebaseTodoItem({
    required this.action,
    required this.sha,
    required this.subject,
    this.newMessage,
  });

  final RebaseTodoAction action;
  final String sha;
  final String subject;
  final String? newMessage;
}
