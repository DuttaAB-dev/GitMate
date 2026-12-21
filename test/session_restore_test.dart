import 'package:flutter_test/flutter_test.dart';
import 'package:smart_git_client/models/session_models.dart';

void main() {
  test('SessionSnapshot round-trips repository and editor tabs', () {
    final snap = SessionSnapshot(
      tabs: const [
        SessionTab.repository(
          path: '/repos/alpha',
          selectedDirPath: 'lib',
          includeSubdirectories: false,
          statusFilter: 'staged',
          searchQuery: 'foo',
          sortColumn: 'name',
          sortAscending: false,
          focusedPath: 'lib/a.dart',
        ),
        SessionTab.editor(
          path: '/repos/alpha',
          relPath: 'lib/a.dart',
          unsavedText: 'edited\n',
        ),
      ],
      activeIndex: 1,
      savedAt: DateTime.utc(2026, 12, 22),
      leftPaneVisible: true,
      inspectorPaneVisible: false,
      consoleExpanded: true,
      inspectorTab: 'commit',
      leftPaneMode: 'refs',
      leftPaneWidth: 260,
      rightPaneWidth: 420,
    );

    final decoded = SessionSnapshot.fromJson(snap.toJson());
    expect(decoded, isNotNull);
    expect(decoded!.tabs, hasLength(2));
    expect(decoded.repositoryCount, 1);
    expect(decoded.editorCount, 1);
    expect(decoded.activeIndex, 1);
    expect(decoded.inspectorPaneVisible, isFalse);
    expect(decoded.consoleExpanded, isTrue);
    expect(decoded.leftPaneMode, 'refs');
    expect(decoded.leftPaneWidth, 260);
    expect(decoded.rightPaneWidth, 420);
    expect(decoded.tabs[1].unsavedText, 'edited\n');
  });

  test('SessionSnapshot.fromJson returns null for empty or invalid data', () {
    expect(SessionSnapshot.fromJson(null), isNull);
    expect(SessionSnapshot.fromJson({'tabs': []}), isNull);
  });
}
