import 'package:material_ui/material_ui.dart';
import 'package:smart_vcs_kit/smart_vcs_kit.dart';

import 'services/preferences_service.dart';
import 'state/git_controller.dart';
import 'ui/screens/home_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final prefs = await PreferencesService.create();
  final controller = GitController(prefs: prefs);
  runApp(SmartGitApp(controller: controller));
}

class SmartGitApp extends StatelessWidget {
  const SmartGitApp({super.key, required this.controller});

  final GitController controller;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        return MaterialApp(
          title: 'Smart Git Client',
          debugShowCheckedModeBanner: false,
          themeMode: controller.themeMode,
          theme: AppTheme.light(accent: AppAccent.gitGreen),
          darkTheme: AppTheme.dark(accent: AppAccent.gitGreen),
          home: HomeScreen(controller: controller),
        );
      },
    );
  }
}
