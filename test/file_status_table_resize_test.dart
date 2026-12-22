import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smart_git_client/models/git_models.dart';
import 'package:smart_git_client/services/preferences_service.dart';
import 'package:smart_git_client/state/git_controller.dart';
import 'package:smart_git_client/ui/widgets/file_status_table.dart';

void main() {
  testWidgets(
    'dragging Author resize handle by +80px leaves other columns unchanged and grows total width by 80px',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final sp = await SharedPreferences.getInstance();
      final controller = GitController(prefs: PreferencesService(sp));
      addTearDown(controller.dispose);
      final tab = RepoTabState(repoRoot: '/tmp/fake-repo');
      tab.files = const [
        GitFileStatus(
          path: 'lib/example.dart',
          indexStatus: ' ',
          worktreeStatus: 'M',
        ),
      ];

      await tester.binding.setSurfaceSize(const Size(1280, 720));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: FileStatusTable(controller: controller, tab: tab),
          ),
        ),
      );
      await tester.pump();

      double w(String key) => tester.getSize(find.byKey(Key(key))).width;

      final nameBefore = w('col_header_name');
      final pathBefore = w('col_header_path');
      final commitBefore = w('col_header_commit');
      final authorBefore = w('col_header_author');
      final totalBefore = w('file_table_content');

      final handle = find.byKey(const Key('col_resize_author'));
      await tester.drag(handle, const Offset(80, 0));
      await tester.pump();

      expect(w('col_header_name'), equals(nameBefore));
      expect(w('col_header_path'), equals(pathBefore));
      expect(w('col_header_commit'), equals(commitBefore));
      expect(w('col_header_author'), equals(authorBefore + 80));
      expect(w('file_table_content'), equals(totalBefore + 80));
    },
  );
}
