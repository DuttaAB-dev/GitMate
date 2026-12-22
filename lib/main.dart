import 'package:material_ui/material_ui.dart';
import 'package:smart_vcs_kit/smart_vcs_kit.dart';

import 'services/git_runner.dart';
import 'services/git_service.dart';
import 'services/preferences_service.dart';
import 'services/window_channel.dart';
import 'state/git_controller.dart';
import 'ui/screens/home_screen.dart';
import 'ui/screens/settings_window_screen.dart';
import 'ui/widgets/hosting_settings_page.dart';

Future<void> main(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();
  final isSettingsWindow = args.contains('--window=settings');

  final prefs = await PreferencesService.create();
  final windowService = WindowControlService(
    channel: gitWindowControlsChannel,
    windowTitle: gitWindowTitle,
    isSettingsWindow: isSettingsWindow,
  );
  await windowService.initialize();

  late GitController controller;
  final runner = GitRunner(
    onCommandLogged: isSettingsWindow
        ? null
        : (entry) => controller.addCommandLog(entry),
  );
  final gitService = GitService(runner: runner);
  controller = GitController(gitService: gitService, prefs: prefs);

  controller.updateSystemFonts(
    uiFont: windowService.capabilities.systemUiFont,
    monospaceFont: windowService.capabilities.systemMonospaceFont,
  );

  if (!isSettingsWindow) {
    controller.enableSessionTracking();
    controller.openNewTab();
    windowService.onSettingsChanged = () {
      controller.reloadPreferences();
    };
  }

  runApp(
    SmartGitApp(
      controller: controller,
      windowService: windowService,
      isSettingsWindow: isSettingsWindow,
    ),
  );
}

class SmartGitApp extends StatefulWidget {
  const SmartGitApp({
    super.key,
    required this.controller,
    this.windowService,
    this.isSettingsWindow = false,
  });

  final GitController controller;
  final WindowControlService? windowService;
  final bool isSettingsWindow;

  @override
  State<SmartGitApp> createState() => _SmartGitAppState();
}

/// Rebuilds [MaterialApp] (and regenerates both themes) only when the theme
/// mode or UI font changes.
class _SmartGitAppState extends State<SmartGitApp> {
  late ThemeMode _themeMode;
  late String? _uiFont;
  late ThemeData _light;
  late ThemeData _dark;

  @override
  void initState() {
    super.initState();
    _readAppearance();
    widget.controller.addListener(_onControllerChanged);
  }

  @override
  void didUpdateWidget(covariant SmartGitApp oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_onControllerChanged);
      widget.controller.addListener(_onControllerChanged);
      _readAppearance();
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onControllerChanged);
    super.dispose();
  }

  void _readAppearance() {
    _themeMode = widget.controller.themeMode;
    _uiFont = widget.controller.effectiveUiFontFamily;
    _light = AppTheme.light(
      uiFontFamily: _uiFont,
      accent: AppAccent.gitGreen,
    );
    _dark = AppTheme.dark(
      uiFontFamily: _uiFont,
      accent: AppAccent.gitGreen,
    );
  }

  void _onControllerChanged() {
    final controller = widget.controller;
    if (controller.themeMode == _themeMode &&
        controller.effectiveUiFontFamily == _uiFont) {
      return;
    }
    setState(_readAppearance);
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: widget.isSettingsWindow
          ? 'Settings — Smart Git Client'
          : 'Smart Git Client',
      debugShowCheckedModeBanner: false,
      theme: _light,
      darkTheme: _dark,
      themeMode: _themeMode,
      home: widget.isSettingsWindow
          ? SettingsWindowScreen(
              controller: widget.controller,
              windowService: widget.windowService,
              isStandaloneWindow: true,
              hostingPageBuilder: (_) =>
                  HostingSettingsPage(controller: widget.controller),
            )
          : HomeScreen(
              controller: widget.controller,
              windowService: widget.windowService,
            ),
    );
  }
}
