import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:smart_git_client/main.dart';
import 'package:smart_git_client/state/git_controller.dart';
import 'package:smart_vcs_kit/smart_vcs_kit.dart';

void main() {
  testWidgets('SmartGitApp renders welcome view with green accent', (
    tester,
  ) async {
    final controller = GitController();
    addTearDown(controller.dispose);

    await tester.pumpWidget(SmartGitApp(controller: controller));
    expect(find.text('Smart Git Client'), findsWidgets);
    expect(find.text('Open Repository'), findsOneWidget);
    expect(find.text('Clone'), findsWidgets);
    expect(find.text('Init'), findsOneWidget);
    expect(find.text('Git Command Console'), findsOneWidget);

    final materialApp = tester.widget<MaterialApp>(find.byType(MaterialApp));
    expect(
      materialApp.darkTheme?.colorScheme.primary,
      AppAccent.gitGreen.darkPrimary,
    );
    expect(
      materialApp.theme?.colorScheme.primary,
      AppAccent.gitGreen.lightPrimary,
    );
  });
}
