/// Saved session state so the next launch can offer to restore open tabs
/// and pane layout.
library;

class RecentRepository {
  const RecentRepository({
    required this.path,
    required this.name,
    required this.lastOpened,
  });

  final String path;
  final String name;
  final DateTime lastOpened;

  Map<String, dynamic> toJson() => {
    'path': path,
    'name': name,
    'lastOpened': lastOpened.toIso8601String(),
  };

  factory RecentRepository.fromJson(Map<String, dynamic> json) =>
      RecentRepository(
        path: json['path'] as String? ?? '',
        name: json['name'] as String? ?? '',
        lastOpened:
            DateTime.tryParse(json['lastOpened'] as String? ?? '') ??
            DateTime.fromMillisecondsSinceEpoch(0),
      );
}

/// One tab of a saved session.
class SessionTab {
  const SessionTab.repository({
    required this.path,
    this.selectedDirPath = '',
    this.includeSubdirectories = true,
    this.statusFilter,
    this.searchQuery = '',
    this.sortColumn,
    this.sortAscending = true,
    this.focusedPath,
    this.terminalOutput,
    this.terminalDirectory,
  }) : relPath = null,
       unsavedText = null;

  const SessionTab.editor({
    required this.path,
    required String this.relPath,
    this.unsavedText,
  }) : selectedDirPath = '',
       includeSubdirectories = true,
       statusFilter = null,
       searchQuery = '',
       sortColumn = null,
       sortAscending = true,
       focusedPath = null,
       terminalOutput = null,
       terminalDirectory = null;

  final String path;
  final String? relPath;
  bool get isEditor => relPath != null;

  final String? unsavedText;
  final String selectedDirPath;
  final bool includeSubdirectories;
  final String? statusFilter;
  final String searchQuery;
  final String? sortColumn;
  final bool sortAscending;
  final String? focusedPath;

  /// What the repository's terminal showed, if it was used.
  final String? terminalOutput;
  final String? terminalDirectory;

  Map<String, dynamic> toJson() => isEditor
      ? {
          'kind': 'editor',
          'path': path,
          'relPath': relPath,
          'unsavedText': ?unsavedText,
        }
      : {
          'kind': 'repository',
          'path': path,
          'selectedDirPath': selectedDirPath,
          'includeSubdirectories': includeSubdirectories,
          'statusFilter': ?statusFilter,
          'searchQuery': searchQuery,
          'sortColumn': ?sortColumn,
          'sortAscending': sortAscending,
          'focusedPath': ?focusedPath,
          'terminalOutput': ?terminalOutput,
          'terminalDirectory': ?terminalDirectory,
        };

  static SessionTab? fromJson(Object? json) {
    if (json is! Map) return null;
    final path = json['path'];
    if (path is! String || path.isEmpty) return null;
    switch (json['kind']) {
      case 'editor':
        final rel = json['relPath'];
        if (rel is! String || rel.isEmpty) return null;
        return SessionTab.editor(
          path: path,
          relPath: rel,
          unsavedText: json['unsavedText'] as String?,
        );
      case 'repository':
        return SessionTab.repository(
          path: path,
          selectedDirPath: json['selectedDirPath'] as String? ?? '',
          includeSubdirectories: json['includeSubdirectories'] as bool? ?? true,
          statusFilter: json['statusFilter'] as String?,
          searchQuery: json['searchQuery'] as String? ?? '',
          sortColumn: json['sortColumn'] as String?,
          sortAscending: json['sortAscending'] as bool? ?? true,
          focusedPath: json['focusedPath'] as String?,
          terminalOutput: json['terminalOutput'] as String?,
          terminalDirectory: json['terminalDirectory'] as String?,
        );
    }
    return null;
  }
}

class SessionSnapshot {
  const SessionSnapshot({
    required this.tabs,
    required this.activeIndex,
    required this.savedAt,
    this.leftPaneVisible = true,
    this.inspectorPaneVisible = true,
    this.consoleExpanded = false,
    this.inspectorTab,
    this.leftPaneMode,
    this.diffExpanded = false,
    this.leftPaneWidth,
    this.rightPaneWidth,
    this.paneLayout,
  });

  final List<SessionTab> tabs;
  final int activeIndex;
  final DateTime savedAt;

  final bool leftPaneVisible;
  final bool inspectorPaneVisible;
  final bool consoleExpanded;
  final String? inspectorTab;
  final String? leftPaneMode;
  final bool diffExpanded;
  final double? leftPaneWidth;
  final double? rightPaneWidth;
  final Map<String, dynamic>? paneLayout;

  int get repositoryCount => tabs.where((t) => !t.isEditor).length;
  int get editorCount => tabs.where((t) => t.isEditor).length;
  int get unsavedEditorCount =>
      tabs.where((t) => t.isEditor && t.unsavedText != null).length;

  Map<String, dynamic> toJson() => {
    'version': 1,
    'savedAt': savedAt.toIso8601String(),
    'tabs': [for (final t in tabs) t.toJson()],
    'activeIndex': activeIndex,
    'leftPaneVisible': leftPaneVisible,
    'inspectorPaneVisible': inspectorPaneVisible,
    'consoleExpanded': consoleExpanded,
    'inspectorTab': ?inspectorTab,
    'leftPaneMode': ?leftPaneMode,
    'diffExpanded': diffExpanded,
    'leftPaneWidth': ?leftPaneWidth,
    'rightPaneWidth': ?rightPaneWidth,
    'paneLayout': ?paneLayout,
  };

  static SessionSnapshot? fromJson(Object? json) {
    if (json is! Map) return null;
    final rawTabs = json['tabs'];
    if (rawTabs is! List) return null;
    final tabs = [for (final t in rawTabs) ?SessionTab.fromJson(t)];
    if (tabs.isEmpty) return null;
    double? width(Object? v) => v is num ? v.toDouble() : null;
    return SessionSnapshot(
      tabs: tabs,
      activeIndex: (json['activeIndex'] as int? ?? 0).clamp(
        -1,
        tabs.length - 1,
      ),
      savedAt:
          DateTime.tryParse(json['savedAt'] as String? ?? '') ??
          DateTime.fromMillisecondsSinceEpoch(0),
      leftPaneVisible: json['leftPaneVisible'] as bool? ?? true,
      inspectorPaneVisible: json['inspectorPaneVisible'] as bool? ?? true,
      consoleExpanded: json['consoleExpanded'] as bool? ?? false,
      inspectorTab: json['inspectorTab'] as String?,
      leftPaneMode: json['leftPaneMode'] as String?,
      diffExpanded: json['diffExpanded'] as bool? ?? false,
      leftPaneWidth: width(json['leftPaneWidth']),
      rightPaneWidth: width(json['rightPaneWidth']),
      paneLayout: json['paneLayout'] is Map
          ? Map<String, dynamic>.from(json['paneLayout'] as Map)
          : null,
    );
  }
}
