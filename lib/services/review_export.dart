import 'package:smart_vcs_kit/smart_vcs_kit.dart';

/// Local Git changes to export for review. The kit's [ReviewDocument] writes
/// them as a patch, an HTML page or Markdown.
ReviewDocument gitReviewDocument({
  required List<ReviewedFile> files,
  required DateTime createdAt,
  String title = '',
  String description = '',
  String author = '',
  String repoName = '',
  String branch = '',
  String? baseSha,
  List<ReviewSkippedFile> skipped = const [],
}) {
  final base = baseSha ?? '';
  return ReviewDocument(
    files: files,
    createdAt: createdAt,
    title: title,
    description: description,
    author: author,
    projectName: repoName,
    projectKind: 'repository',
    revision: base.length > 7 ? base.substring(0, 7) : base,
    details: {'Branch': branch, 'Base': base},
    applyHint: 'Apply from the repository root with:  git apply <this file>',
    appName: 'Smart Git Client',
    skipped: skipped,
  );
}
