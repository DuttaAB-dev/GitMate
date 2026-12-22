import 'git_models.dart';

/// Git unmerged conflict categories derived from porcelain v2 `XY` codes.
enum GitConflictKind {
  bothModified('UU', 'Both modified'),
  bothAdded('AA', 'Both added'),
  bothDeleted('DD', 'Both deleted'),
  deletedByUs('DU', 'Deleted by us'),
  deletedByThem('UD', 'Deleted by them'),
  addedByUs('AU', 'Added by us'),
  addedByThem('UA', 'Added by them'),
  unknown('U', 'Conflicted');

  const GitConflictKind(this.code, this.label);
  final String code;
  final String label;

  static GitConflictKind fromXy(String x, String y) => switch ('$x$y') {
    'UU' => GitConflictKind.bothModified,
    'AA' => GitConflictKind.bothAdded,
    'DD' => GitConflictKind.bothDeleted,
    'DU' => GitConflictKind.deletedByUs,
    'UD' => GitConflictKind.deletedByThem,
    'AU' => GitConflictKind.addedByUs,
    'UA' => GitConflictKind.addedByThem,
    _ => GitConflictKind.unknown,
  };

  /// Whether this is a structural add/delete conflict (no simple 3-way merge).
  bool get isStructural =>
      this == GitConflictKind.bothDeleted ||
      this == GitConflictKind.deletedByUs ||
      this == GitConflictKind.deletedByThem ||
      this == GitConflictKind.addedByUs ||
      this == GitConflictKind.addedByThem;

  String get description => switch (this) {
    GitConflictKind.bothModified =>
      'Both your branch and the incoming branch modified this file.',
    GitConflictKind.bothAdded =>
      'Both branches added a new file at this path with different contents.',
    GitConflictKind.bothDeleted =>
      'Both branches deleted this file.',
    GitConflictKind.deletedByUs =>
      'Deleted on your branch, but modified on the incoming branch.',
    GitConflictKind.deletedByThem =>
      'Modified on your branch, but deleted on the incoming branch.',
    GitConflictKind.addedByUs =>
      'Added on your branch while the incoming side changed it.',
    GitConflictKind.addedByThem =>
      'Added on the incoming branch while your side changed it.',
    GitConflictKind.unknown =>
      'This file has an unresolved Git conflict.',
  };

  String get oursLabel => switch (this) {
    GitConflictKind.deletedByUs || GitConflictKind.bothDeleted =>
      'Keep deleted (ours)',
    _ => 'Keep ours',
  };

  String get theirsLabel => switch (this) {
    GitConflictKind.deletedByThem || GitConflictKind.bothDeleted =>
      'Accept deletion (theirs)',
    _ => 'Take theirs',
  };
}

/// Returns the conflict kind for a [GitFileStatus] entry.
GitConflictKind conflictKindOf(GitFileStatus entry) {
  if (entry.conflictKind != null && entry.conflictKind!.length == 2) {
    return GitConflictKind.fromXy(
      entry.conflictKind![0],
      entry.conflictKind![1],
    );
  }
  return GitConflictKind.fromXy(entry.indexStatus, entry.worktreeStatus);
}

/// Loaded conflict metadata and index stages (`:1:`, `:2:`, `:3:`) for a file.
class GitConflictInfo {
  const GitConflictInfo({
    required this.relPath,
    required this.fullPath,
    required this.kind,
    this.base,
    this.ours,
    this.theirs,
    this.isBinary = false,
  });

  final String relPath;
  final String fullPath;
  final GitConflictKind kind;
  final String? base;
  final String? ours;
  final String? theirs;
  final bool isBinary;

  bool get hasBase => base != null;
  bool get hasOurs => ours != null;
  bool get hasTheirs => theirs != null;
  bool get isStructural => kind.isStructural;
}

/// Resolution choices when marking Git conflicted items resolved.
enum GitConflictAccept {
  working(
    'Mark as Resolved',
    'Stage the file exactly as it currently stands on disk (`git add`).',
  ),
  ours(
    'Use Ours (Whole File)',
    'Check out our version (`--ours`) and stage it, discarding theirs.',
  ),
  theirs(
    'Use Theirs (Whole File)',
    'Check out the incoming version (`--theirs`) and stage it, discarding ours.',
  ),
  base(
    'Use Base (Common Ancestor)',
    'Restore the common ancestor (`:1:`) and stage it, dropping both sides.',
  );

  const GitConflictAccept(this.label, this.description);

  final String label;
  final String description;

  bool appliesTo(GitConflictKind kind, {bool hasBase = true}) {
    if (this == GitConflictAccept.base) return hasBase && !kind.isStructural;
    if (this == GitConflictAccept.working) return true;
    return kind != GitConflictKind.bothDeleted;
  }

  /// Human-readable label describing what this choice will do for [kind].
  String labelFor(GitConflictKind kind) => switch ((this, kind)) {
    (GitConflictAccept.ours, GitConflictKind.deletedByUs) =>
      'Accept deletion (ours)',
    (GitConflictAccept.theirs, GitConflictKind.deletedByThem) =>
      'Accept deletion (theirs)',
    (GitConflictAccept.ours, GitConflictKind.deletedByThem) =>
      'Keep file (ours)',
    (GitConflictAccept.theirs, GitConflictKind.deletedByUs) =>
      'Keep file (theirs)',
    (GitConflictAccept.ours, GitConflictKind.addedByUs) =>
      'Keep added file (ours)',
    (GitConflictAccept.theirs, GitConflictKind.addedByThem) =>
      'Keep added file (theirs)',
    (GitConflictAccept.ours, GitConflictKind.addedByThem) =>
      'Accept deletion (ours)',
    (GitConflictAccept.theirs, GitConflictKind.addedByUs) =>
      'Accept deletion (theirs)',
    _ => label,
  };

  /// Description of the git action this choice performs for [kind].
  String descriptionFor(GitConflictKind kind) => switch ((this, kind)) {
    (GitConflictAccept.ours, GitConflictKind.deletedByUs) ||
    (GitConflictAccept.theirs, GitConflictKind.deletedByThem) ||
    (GitConflictAccept.ours, GitConflictKind.addedByThem) ||
    (GitConflictAccept.theirs, GitConflictKind.addedByUs) =>
      'Remove the file from the index and working tree (`git rm --`).',
    (GitConflictAccept.ours, GitConflictKind.deletedByThem) ||
    (GitConflictAccept.ours, GitConflictKind.addedByUs) =>
      'Keep our version (`git checkout --ours` and `git add`).',
    (GitConflictAccept.theirs, GitConflictKind.deletedByUs) ||
    (GitConflictAccept.theirs, GitConflictKind.addedByThem) =>
      'Keep the incoming version (`git checkout --theirs` and `git add`).',
    _ => description,
  };

  /// Whether this choice resolves [kind] by deleting the file (`git rm`).
  bool deletesFor(GitConflictKind kind) => switch ((this, kind)) {
    (GitConflictAccept.ours, GitConflictKind.deletedByUs) ||
    (GitConflictAccept.theirs, GitConflictKind.deletedByThem) ||
    (GitConflictAccept.ours, GitConflictKind.addedByThem) ||
    (GitConflictAccept.theirs, GitConflictKind.addedByUs) => true,
    _ => false,
  };

  /// Whether choosing this option discards one side's changes.
  bool get discardsChanges => this != GitConflictAccept.working;
}

/// Choices valid for every conflicted item in [items].
List<GitConflictAccept> applicableGitAccepts(
  Iterable<({GitConflictKind kind, bool hasBase})> items,
) => [
  for (final a in GitConflictAccept.values)
    if (items.every((i) => a.appliesTo(i.kind, hasBase: i.hasBase))) a,
];

/// Summary counts of current conflicted files.
class GitConflictSummary {
  const GitConflictSummary({
    this.content = 0,
    this.structural = 0,
  });

  final int content;
  final int structural;

  int get total => content + structural;
  bool get isEmpty => total == 0;

  static GitConflictSummary fromFiles(Iterable<GitFileStatus> files) {
    var content = 0;
    var structural = 0;
    for (final f in files) {
      if (!f.isConflicted) continue;
      if (conflictKindOf(f).isStructural) {
        structural++;
      } else {
        content++;
      }
    }
    return GitConflictSummary(content: content, structural: structural);
  }
}
