import 'package:smart_vcs_kit/smart_vcs_kit.dart';

/// Content shown by a diff tab: the parsed diff, or an untracked file's
/// text, or an error.
typedef DiffTabContent = ({
  List<DiffFile> files,
  String? newFileText,
  String? unversionedPreview,
  String? error,
});

/// A diff opened in its own workspace tab.
///
/// The tab keeps a snapshot of the diff; when [reload] is set (working-tree
/// diffs) the tab can refresh it, otherwise (a past commit) it is fixed.
class DiffTabState {
  DiffTabState({
    required this.key,
    required this.title,
    required this.description,
    required this.content,
    this.repoRoot,
    this.reload,
    this.onEdit,
  });

  /// Identifies what is diffed (e.g. a file path or a commit SHA).
  /// Opening a diff whose key matches an open tab reuses that tab.
  final String key;

  /// Short tab title, e.g. the file name or short SHA.
  final String title;

  /// Longer text for the tab tooltip and the viewer header.
  final String description;

  /// Repository the diff belongs to, if any.
  final String? repoRoot;

  /// Fetches the current diff again; null for diffs that cannot change.
  final Future<DiffTabContent> Function()? reload;

  /// Opens the diffed file in the text editor; null when the diff is not of
  /// one editable working file.
  final void Function()? onEdit;

  /// What the tab shows; replaced by a reload.
  DiffTabContent content;

  bool loading = false;
}
