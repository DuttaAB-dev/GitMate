import 'package:flutter_test/flutter_test.dart';
import 'package:smart_vcs_kit/smart_vcs_kit.dart';
import 'package:smart_git_client/services/review_export.dart';
import 'package:smart_git_client/ui/dialogs/review_patch_viewer_dialog.dart';

void main() {
  const sampleDiff = '''
diff --git a/lib/a.dart b/lib/a.dart
index 1111111..2222222 100644
--- a/lib/a.dart
+++ b/lib/a.dart
@@ -1,3 +1,4 @@
 line1
-old2
+new2
+added3
 line3
''';

  final export = gitReviewDocument(
    title: 'Fix login <edge>',
    description: 'Details line 1\nDetails line 2',
    author: 'Alice <alice@example.com>',
    repoName: 'my-repo',
    branch: 'feat/login',
    baseSha: 'abcdef1234567890',
    createdAt: DateTime.utc(2026, 12, 22, 9, 5),
    files: const [
      ReviewedFile(
        path: 'lib/a.dart',
        statusCode: 'M',
        diff: sampleDiff,
      ),
    ],
  );

  test('reviewedFileStats counts added and removed lines', () {
    final stats = reviewedFileStats(export.files.first);
    expect(stats.added, 2);
    expect(stats.removed, 1);
    expect(stats.isBinary, isFalse);
  });

  test('suggestedReviewDocumentName uses repo name, short sha, and date', () {
    expect(
      suggestedReviewDocumentName(export),
      'review-my-repo-abcdef1-20261222-0905',
    );
  });

  test('reviewDocumentToPatch writes commented metadata and git apply hint', () {
    final patch = reviewDocumentToPatch(export);
    expect(patch, contains('# Review: Fix login <edge>'));
    expect(patch, contains('# Branch:      feat/login'));
    expect(patch, contains('git apply <this file>'));
    expect(patch, contains('diff --git a/lib/a.dart b/lib/a.dart'));
    final header = reviewPatchHeader(patch);
    expect(header, contains('Review: Fix login <edge>'));
    expect(header, isNot(contains('diff --git')));
  });

  test('reviewDocumentToMarkdown escapes inline markup and includes diff fence', () {
    final md = reviewDocumentToMarkdown(export);
    expect(md, contains('# Review: Fix login \\<edge\\>'));
    expect(md, contains('```diff'));
    expect(md, contains('+added3'));
  });

  test('reviewDocumentToHtml escapes HTML entities safely', () {
    final html = reviewDocumentToHtml(export);
    expect(html, contains('<!DOCTYPE html>'));
    expect(html, contains('&lt;edge&gt;'));
    expect(html, contains('class="add"'));
    expect(html, contains('class="del"'));
  });
}
