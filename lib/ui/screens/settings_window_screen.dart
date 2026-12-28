import 'package:file_selector/file_selector.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:smart_vcs_kit/smart_vcs_kit.dart';

import '../../models/shortcut_models.dart';
import '../../models/toolbar_models.dart';
import '../../services/git_service.dart';
import '../../services/window_channel.dart';
import '../../state/git_controller.dart';
import '../widgets/window_title_bar.dart';

/// Full-page tabbed Settings screen covering all D5 tabs and options.
/// Rendered in its own OS window (`--window=settings`) or as an in-app modal.
class SettingsWindowScreen extends StatefulWidget {
  const SettingsWindowScreen({
    super.key,
    required this.controller,
    this.windowService,
    this.isStandaloneWindow = true,
    this.initialPage = 0,
    this.hostingPageBuilder,
  });

  final GitController controller;
  final WindowControlService? windowService;
  final bool isStandaloneWindow;
  final int initialPage;

  /// Optional builder for the Hosting tab (supplied in Phase 14).
  final WidgetBuilder? hostingPageBuilder;

  static const int generalPage = 0;
  static const int appearancePage = 1;
  static const int chromePage = 2;
  static const int gitPage = 3;
  static const int repoAndDiffPage = 4;
  static const int editorPage = 5;
  static const int hostingPage = 6;
  static const int shortcutsPage = 7;

  /// The tabs, indexed by the page numbers above.
  static const pages = [
    AppTabItem('General', icon: Icons.settings_outlined),
    AppTabItem('Appearance & Fonts', icon: Icons.palette_outlined),
    AppTabItem('Window & Chrome', icon: Icons.web_asset_outlined),
    AppTabItem('Git', icon: Icons.terminal),
    AppTabItem('Repository & Diff', icon: Icons.difference_outlined),
    AppTabItem('Editor', icon: Icons.edit_note),
    AppTabItem('Hosting', icon: Icons.hub_outlined),
    AppTabItem('Keyboard Shortcuts', icon: Icons.keyboard_outlined),
  ];

  @override
  State<SettingsWindowScreen> createState() => _SettingsWindowScreenState();
}

class _SettingsWindowScreenState extends State<SettingsWindowScreen> {
  static const double _controlWidth = 250;

  late int _page = widget.initialPage.clamp(
    0,
    SettingsWindowScreen.pages.length - 1,
  );
  final _shortcutFilterCtrl = TextEditingController();
  String _shortcutFilter = '';

  late final TextEditingController _gitPathCtrl;
  late final TextEditingController _defaultCloneCtrl;
  late final TextEditingController _uiFontCtrl;
  late final TextEditingController _monoFontCtrl;
  late final TextEditingController _mergeToolCtrl;
  late final TextEditingController _globalNameCtrl;
  late final TextEditingController _globalEmailCtrl;
  late final TextEditingController _defaultBranchCtrl;
  late final TextEditingController _signingKeyCtrl;
  late final TextEditingController _diffToolCtrl;
  String _signingFormat = 'openpgp';
  bool _signingEnabled = false;
  String _credentialHelper = '(not configured)';
  bool _gitConfigLoaded = false;

  (String, bool)? _mergeToolCheck;
  late final WindowControlService _windowService;
  late final bool _ownsWindowService;

  String? _testStatus;
  bool? _testOk;
  bool _testing = false;

  @override
  void initState() {
    super.initState();
    final c = widget.controller;
    _gitPathCtrl = TextEditingController(text: c.customGitExecutable ?? '');
    _defaultCloneCtrl = TextEditingController(text: c.defaultCloneDir ?? '');
    _uiFontCtrl = TextEditingController(text: c.uiFontFamily ?? '');
    _monoFontCtrl = TextEditingController(text: c.monospaceFontFamily ?? '');
    _mergeToolCtrl = TextEditingController(text: c.mergeToolCommand ?? '');
    _globalNameCtrl = TextEditingController();
    _globalEmailCtrl = TextEditingController();
    _defaultBranchCtrl = TextEditingController(text: 'main');
    _signingKeyCtrl = TextEditingController();
    _diffToolCtrl = TextEditingController();

    _ownsWindowService = widget.windowService == null;
    _windowService =
        widget.windowService ??
        WindowControlService(
          channel: gitWindowControlsChannel,
          windowTitle: gitWindowTitle,
          isSettingsWindow: widget.isStandaloneWindow,
        );
    _windowService.initialize().then((_) {
      if (!mounted) return;
      final caps = _windowService.capabilities;
      widget.controller.updateSystemFonts(
        uiFont: caps.systemUiFont,
        monospaceFont: caps.systemMonospaceFont,
      );
    });
    if (widget.isStandaloneWindow) {
      _windowService.onWindowShown = _onWindowReopened;
      widget.controller.initialize();
    }
    _loadGlobalGitConfig();
  }

  Future<void> _loadGlobalGitConfig() async {
    if (_gitConfigLoaded) return;
    _gitConfigLoaded = true;
    final svc = widget.controller.gitService;
    try {
      final name = await svc.globalConfig('user.name') ?? '';
      final email = await svc.globalConfig('user.email') ?? '';
      final branch = await svc.globalConfig('init.defaultBranch') ?? 'main';
      final gpgSign = await svc.globalConfig('commit.gpgsign') ?? 'false';
      final gpgFmt = await svc.globalConfig('gpg.format') ?? 'openpgp';
      final gpgKey = await svc.globalConfig('user.signingkey') ?? '';
      final diffTool = await svc.globalConfig('diff.tool') ?? '';
      final credHelper = await svc.globalConfig('credential.helper');
      if (!mounted) return;
      setState(() {
        _globalNameCtrl.text = name;
        _globalEmailCtrl.text = email;
        _defaultBranchCtrl.text = branch;
        _signingEnabled = gpgSign.toLowerCase() == 'true';
        _signingFormat = gpgFmt.isEmpty ? 'openpgp' : gpgFmt;
        _signingKeyCtrl.text = gpgKey;
        _diffToolCtrl.text = diffTool;
        _credentialHelper =
            (credHelper == null || credHelper.isEmpty)
                ? '(not configured)'
                : credHelper;
      });
    } catch (_) {}
  }

  Future<void> _onWindowReopened() async {
    await widget.controller.reloadPreferences();
    if (!mounted) return;
    setState(() {
      _syncTextFields();
      _testStatus = null;
      _testOk = null;
    });
  }

  void _syncTextFields() {
    final c = widget.controller;
    _gitPathCtrl.text = c.customGitExecutable ?? '';
    _defaultCloneCtrl.text = c.defaultCloneDir ?? '';
    _uiFontCtrl.text = c.uiFontFamily ?? '';
    _monoFontCtrl.text = c.monospaceFontFamily ?? '';
    _mergeToolCtrl.text = c.mergeToolCommand ?? '';
    _mergeToolCheck = null;
  }

  @override
  void dispose() {
    if (_windowService.onWindowShown == _onWindowReopened) {
      _windowService.onWindowShown = null;
    }
    _gitPathCtrl.dispose();
    _defaultCloneCtrl.dispose();
    _shortcutFilterCtrl.dispose();
    _uiFontCtrl.dispose();
    _monoFontCtrl.dispose();
    _mergeToolCtrl.dispose();
    _globalNameCtrl.dispose();
    _globalEmailCtrl.dispose();
    _defaultBranchCtrl.dispose();
    _signingKeyCtrl.dispose();
    _diffToolCtrl.dispose();
    if (_ownsWindowService) _windowService.dispose();
    super.dispose();
  }

  void _closeWindow() {
    if (widget.isStandaloneWindow) {
      _windowService.close();
    } else {
      Navigator.of(context).maybePop();
    }
  }

  Future<void> _notifyMainWindow() async {
    if (!widget.isStandaloneWindow) return;
    await _windowService.notifySettingsChanged();
  }

  Future<void> _apply(Future<void> Function() change) async {
    await change();
    await _notifyMainWindow();
  }

  Future<void> _pickGitExecutable() async {
    final file = await openFile(confirmButtonText: 'Select git executable');
    if (file == null) return;
    _gitPathCtrl.text = file.path;
    await _apply(() => widget.controller.setCustomGitExecutable(file.path));
  }

  Future<void> _pickDefaultCloneDir() async {
    final dir = await getDirectoryPath(
      confirmButtonText: 'Select Default Clone Folder',
    );
    if (dir == null) return;
    _defaultCloneCtrl.text = dir;
    widget.controller.setDefaultCloneDir(dir);
    await _notifyMainWindow();
  }

  Future<void> _testBinary() async {
    setState(() {
      _testing = true;
      _testStatus = null;
      _testOk = null;
    });
    final ver = await widget.controller.verifyGitBinary(
      overridePath: _gitPathCtrl.text.trim().isEmpty
          ? null
          : _gitPathCtrl.text.trim(),
    );
    if (mounted) {
      setState(() {
        _testing = false;
        _testOk = ver != null;
        _testStatus = ver != null
            ? 'Detected git version ${ver.raw}'
                  '${ver.isSupported ? '' : ' (2.30+ recommended)'}'
            : 'Failed to execute git binary.';
      });
    }
  }

  Future<void> _resetToDefaults() async {
    final confirmed = await showAppConfirmDialog(
      context,
      title: 'Reset Settings?',
      message:
          'All settings, including keyboard shortcuts, return to defaults. '
          'Recent repositories are kept.',
      confirmLabel: 'Reset',
      icon: Icons.restore,
      destructive: true,
    );
    if (!confirmed || !mounted) return;
    await widget.controller.resetSettingsToDefaults();
    _syncTextFields();
    await _notifyMainWindow();
  }

  Future<void> _forgetCredentialsForHost() async {
    final hostCtrl = TextEditingController();
    final host = await showDialog<String>(
      context: context,
      builder: (ctx) => AppDialog(
        title: 'Forget Saved Credentials',
        icon: Icons.key_off_outlined,
        width: 440,
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          AppDestructiveButton(
            label: 'Forget',
            onPressed: () => Navigator.pop(ctx, hostCtrl.text.trim()),
          ),
        ],
        child: TextField(
          controller: hostCtrl,
          autofocus: true,
          style: AppTheme.monoStyle(fontSize: 12.5),
          decoration: const InputDecoration(
            labelText: 'Host (e.g. github.com or gitlab.example.com)',
          ),
        ),
      ),
    );
    hostCtrl.dispose();
    if (host == null || host.isEmpty) return;
    try {
      await widget.controller.credentials.reject(
        widget.controller.gitService.runner,
        protocol: 'https',
        host: host,
      );
      if (mounted) {
        DesktopUtils.showToast(
          context,
          'Rejected saved credentials for $host.',
        );
      }
    } catch (e) {
      if (mounted) {
        DesktopUtils.showToast(context, '$e', isError: true);
      }
    }
  }

  Future<void> _saveGlobalGitIdentity() async {
    final svc = widget.controller.gitService;
    try {
      if (_globalNameCtrl.text.trim().isNotEmpty) {
        await svc.setConfig(
          '',
          'user.name',
          _globalNameCtrl.text.trim(),
          scope: 'global',
        );
      }
      if (_globalEmailCtrl.text.trim().isNotEmpty) {
        await svc.setConfig(
          '',
          'user.email',
          _globalEmailCtrl.text.trim(),
          scope: 'global',
        );
      }
      if (_defaultBranchCtrl.text.trim().isNotEmpty) {
        await svc.setConfig(
          '',
          'init.defaultBranch',
          _defaultBranchCtrl.text.trim(),
          scope: 'global',
        );
      }
      await svc.setConfig(
        '',
        'commit.gpgsign',
        _signingEnabled ? 'true' : 'false',
        scope: 'global',
      );
      await svc.setConfig('', 'gpg.format', _signingFormat, scope: 'global');
      if (_signingKeyCtrl.text.trim().isNotEmpty) {
        await svc.setConfig(
          '',
          'user.signingkey',
          _signingKeyCtrl.text.trim(),
          scope: 'global',
        );
      }
      if (_diffToolCtrl.text.trim().isNotEmpty) {
        await svc.setConfig(
          '',
          'diff.tool',
          _diffToolCtrl.text.trim(),
          scope: 'global',
        );
      }
      if (mounted) {
        DesktopUtils.showToast(context, 'Saved global Git configuration.');
      }
    } catch (e) {
      if (mounted) DesktopUtils.showToast(context, '$e', isError: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    if (widget.isStandaloneWindow) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _windowService.setWindowBrightness(isDark);
      });
    }

    return AnimatedBuilder(
      animation: Listenable.merge([widget.controller, _windowService]),
      builder: (context, _) {
        final theme = Theme.of(context);
        final caps = _windowService.capabilities;
        final isMacOs = caps.platform == DesktopHostPlatform.macos;

        final body = Scaffold(
          body: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _SettingsTitleBar(
                controller: widget.controller,
                windowService: _windowService,
                isStandaloneWindow: widget.isStandaloneWindow,
                onClose: _closeWindow,
              ),
              AppTabStrip(
                tabs: SettingsWindowScreen.pages,
                selectedIndex: _page,
                onSelected: (i) => setState(() => _page = i),
                style: AppTabStyle.squircle,
                color: theme.cardColor,
                padding: const EdgeInsets.symmetric(horizontal: 6),
              ),
              Expanded(
                child: KeyedSubtree(
                  key: ValueKey(_page),
                  child: switch (_page) {
                    0 => _buildGeneralTab(theme),
                    1 => _buildAppearanceAndFontsTab(theme),
                    2 => _buildWindowAndChromeTab(theme, caps),
                    3 => _buildGitTab(theme),
                    4 => _buildRepoAndDiffTab(),
                    5 => _buildEditorTab(),
                    6 => widget.hostingPageBuilder?.call(context) ??
                        _buildHostingPlaceholderTab(),
                    _ => _buildShortcutsTab(theme, caps),
                  },
                ),
              ),
              _buildFooter(theme),
            ],
          ),
        );

        final themedBody = Theme(
          data: AppTheme.withFormControls(theme),
          child: body,
        );
        final wrapped = widget.isStandaloneWindow
            ? WindowResizeFrame(
                windowService: _windowService,
                child: themedBody,
              )
            : themedBody;

        return CallbackShortcuts(
          bindings: {
            const SingleActivator(LogicalKeyboardKey.escape): _closeWindow,
            SingleActivator(
              LogicalKeyboardKey.keyW,
              control: !isMacOs,
              meta: isMacOs,
            ): _closeWindow,
          },
          child: Focus(autofocus: true, child: wrapped),
        );
      },
    );
  }

  Widget _buildPage(List<Widget> groups) {
    return LayoutBuilder(
      builder: (context, constraints) {
        const maxWidth = 760.0;
        final side = ((constraints.maxWidth - maxWidth) / 2).clamp(
          20.0,
          double.infinity,
        );
        return ListView(
          padding: EdgeInsets.fromLTRB(side, 20, side, 24),
          children: [
            for (final (i, group) in groups.indexed) ...[
              if (i > 0) const SizedBox(height: 22),
              group,
            ],
          ],
        );
      },
    );
  }

  Widget _control(Widget child) => ConstrainedBox(
    constraints: const BoxConstraints(maxWidth: _controlWidth),
    child: child,
  );

  Widget _fieldWithButtons({
    required TextEditingController controller,
    required String hintText,
    required ValueChanged<String> onSubmitted,
    required List<Widget> buttons,
    TextStyle? style,
  }) {
    return Row(
      children: [
        Expanded(
          child: TextField(
            controller: controller,
            style: style ?? const TextStyle(fontSize: 12.5),
            decoration: InputDecoration(hintText: hintText),
            onSubmitted: onSubmitted,
          ),
        ),
        for (final b in buttons) ...[const SizedBox(width: 6), b],
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // Tab 1: General
  // ---------------------------------------------------------------------------

  Widget _buildGeneralTab(ThemeData theme) {
    final c = widget.controller;
    final recents = c.recentRepositories;
    final detected = c.gitVersion != null;
    return _buildPage([
      AppSettingsGroup(
        title: 'Git CLI Executable',
        description:
            'Smart Git Client uses your system git binary (2.30+ recommended).',
        children: [
          AppSettingsRow(
            title: 'Custom git path',
            subtitle: 'Leave blank to detect git automatically from PATH.',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _fieldWithButtons(
                  controller: _gitPathCtrl,
                  hintText: 'System auto-detect',
                  style: AppTheme.monoStyle(fontSize: 12),
                  onSubmitted: (val) =>
                      _apply(() => c.setCustomGitExecutable(val)),
                  buttons: [
                    OutlinedButton.icon(
                      icon: const Icon(Icons.folder_open, size: 15),
                      label: const Text('Browse'),
                      onPressed: _pickGitExecutable,
                    ),
                    OutlinedButton(
                      onPressed: _testing ? null : _testBinary,
                      child: const Text('Test'),
                    ),
                    FilledButton(
                      onPressed: () => _apply(
                        () => c.setCustomGitExecutable(_gitPathCtrl.text),
                      ),
                      child: const Text('Apply'),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                if (_testing)
                  const LinearProgressIndicator(minHeight: 2)
                else
                  AppInlineMessage(
                    _testStatus ??
                        (detected
                            ? 'Active git CLI version: ${c.gitVersion!}'
                            : 'git CLI not detected. Install git 2.30+ or '
                                  'configure a valid path above.'),
                    kind: (_testOk ?? detected)
                        ? AppMessageKind.success
                        : AppMessageKind.error,
                  ),
              ],
            ),
          ),
        ],
      ),
      AppSettingsGroup(
        title: 'Clone Defaults',
        children: [
          AppSettingsRow(
            title: 'Default clone folder',
            subtitle: 'Pre-filled as the destination base in the Clone dialog.',
            child: _fieldWithButtons(
              controller: _defaultCloneCtrl,
              hintText: 'Ask every time',
              style: AppTheme.monoStyle(fontSize: 12),
              onSubmitted: (v) {
                c.setDefaultCloneDir(v);
                _notifyMainWindow();
              },
              buttons: [
                OutlinedButton.icon(
                  icon: const Icon(Icons.folder_open, size: 15),
                  label: const Text('Browse'),
                  onPressed: _pickDefaultCloneDir,
                ),
                OutlinedButton(
                  onPressed: () {
                    _defaultCloneCtrl.clear();
                    c.setDefaultCloneDir(null);
                    _notifyMainWindow();
                  },
                  child: const Text('Clear'),
                ),
              ],
            ),
          ),
        ],
      ),
      AppSettingsGroup(
        title: 'Workspace History',
        children: [
          AppSettingsRow(
            title: 'Recent repositories',
            subtitle:
                '${recents.length} recent repositor${recents.length == 1 ? 'y' : 'ies'} saved.',
            trailing: OutlinedButton.icon(
              icon: const Icon(Icons.delete_sweep_outlined, size: 16),
              label: const Text('Clear Recent Repositories'),
              onPressed: recents.isEmpty
                  ? null
                  : () => _apply(c.clearRecentRepositories),
            ),
          ),
        ],
      ),
    ]);
  }

  // ---------------------------------------------------------------------------
  // Tab 2: Appearance & Fonts
  // ---------------------------------------------------------------------------

  Widget _buildAppearanceAndFontsTab(ThemeData theme) {
    final c = widget.controller;
    final detectedUi = c.systemUiFont;
    final detectedMono = c.systemMonospaceFont;

    return _buildPage([
      AppSettingsGroup(
        title: 'Theme & Typography',
        description:
            'UI and monospace fonts default to your operating system font settings.',
        children: [
          AppSettingsRow(
            title: 'Color Theme',
            trailing: _control(
              AppDropdown<ThemeMode>(
                key: ValueKey(c.themeMode),
                dense: true,
                value: c.themeMode,
                items: const [
                  AppDropdownItem(
                    ThemeMode.dark,
                    'Dark',
                    icon: Icons.dark_mode_outlined,
                  ),
                  AppDropdownItem(
                    ThemeMode.light,
                    'Light',
                    icon: Icons.light_mode_outlined,
                  ),
                  AppDropdownItem(
                    ThemeMode.system,
                    'System',
                    icon: Icons.brightness_auto_outlined,
                  ),
                ],
                onChanged: (m) => _apply(() async => c.setThemeMode(m)),
              ),
            ),
          ),
          AppSettingsRow(
            title: 'UI Font Family',
            subtitle: 'Used for menus, lists and dialogs.',
            child: _fieldWithButtons(
              controller: _uiFontCtrl,
              hintText: detectedUi.isNotEmpty
                  ? 'System Default ($detectedUi)'
                  : 'System Default',
              onSubmitted: (v) => _apply(() => c.setUiFontFamily(v)),
              buttons: [
                OutlinedButton(
                  onPressed: () {
                    _uiFontCtrl.clear();
                    _apply(() => c.setUiFontFamily(null));
                  },
                  child: const Text('System Default'),
                ),
                FilledButton(
                  onPressed: () =>
                      _apply(() => c.setUiFontFamily(_uiFontCtrl.text)),
                  child: const Text('Apply'),
                ),
              ],
            ),
          ),
          AppSettingsRow(
            title: 'Monospace Font Family',
            subtitle: 'Used for the diff, log, blame, editor and console.',
            child: _fieldWithButtons(
              controller: _monoFontCtrl,
              hintText: detectedMono.isNotEmpty
                  ? 'System Default ($detectedMono)'
                  : 'System Default (monospace)',
              onSubmitted: (v) => _apply(() => c.setMonospaceFontFamily(v)),
              buttons: [
                OutlinedButton(
                  onPressed: () {
                    _monoFontCtrl.clear();
                    _apply(() => c.setMonospaceFontFamily(null));
                  },
                  child: const Text('System Default'),
                ),
                FilledButton(
                  onPressed: () => _apply(
                    () => c.setMonospaceFontFamily(_monoFontCtrl.text),
                  ),
                  child: const Text('Apply'),
                ),
              ],
            ),
          ),
          AppSettingsRow(
            title: 'Monospace Font Size',
            trailing: SizedBox(
              width: _controlWidth,
              child: Row(
                children: [
                  Expanded(
                    child: Slider(
                      min: 10,
                      max: 18,
                      divisions: 8,
                      value: c.monospaceFontSize.clamp(10, 18),
                      onChanged: (v) => _apply(() => c.setMonospaceFontSize(v)),
                    ),
                  ),
                  SizedBox(
                    width: 40,
                    child: Text(
                      '${c.monospaceFontSize.toStringAsFixed(0)} px',
                      textAlign: TextAlign.end,
                      style: const TextStyle(fontSize: 12),
                    ),
                  ),
                ],
              ),
            ),
          ),
          AppSettingsRow(
            title: 'Preview',
            subtitle: c.effectiveMonospaceFontFamily ?? 'system monospace',
            child: AppInsetBox(
              child: Text(
                '@@ -12,2 +12,2 @@\n'
                '- final status = GitStatusKind.modified;\n'
                '+ final status = GitStatusKind.normal;',
                style: AppTheme.monoStyle(fontSize: 12, height: 1.4),
              ),
            ),
          ),
        ],
      ),
    ]);
  }

  // ---------------------------------------------------------------------------
  // Tab 3: Window & Chrome
  // ---------------------------------------------------------------------------

  Widget _buildWindowAndChromeTab(ThemeData theme, WindowCapabilities caps) {
    final c = widget.controller;
    return _buildPage([
      AppSettingsGroup(
        title: 'Window Chrome & Menu Bar',
        children: [
          AppSettingsRow(
            title: 'Main Menu Position',
            trailing: _control(
              AppDropdown<MenuBarPlacement>(
                key: ValueKey(c.menuBarPlacement),
                dense: true,
                value: c.menuBarPlacement,
                items: const [
                  AppDropdownItem(
                    MenuBarPlacement.insideTitleBar,
                    'Inside Title Bar (Compact)',
                  ),
                  AppDropdownItem(
                    MenuBarPlacement.belowTitleBar,
                    'Below Title Bar (Separate Row)',
                  ),
                ],
                onChanged: (p) => _apply(() async => c.setMenuBarPlacement(p)),
              ),
            ),
          ),
          AppSettingsRow(
            title: 'Window Controls Orientation',
            subtitle: _systemLayoutHint(caps),
            trailing: _control(
              AppDropdown<WindowControlsPosition>(
                key: ValueKey(c.windowControlsPosition),
                dense: true,
                value: c.windowControlsPosition,
                items: const [
                  AppDropdownItem(
                    WindowControlsPosition.auto,
                    'Auto (Mirror OS / DE Default)',
                  ),
                  AppDropdownItem(WindowControlsPosition.left, 'Left'),
                  AppDropdownItem(WindowControlsPosition.right, 'Right'),
                ],
                onChanged: (pos) =>
                    _apply(() async => c.setWindowControlsPosition(pos)),
              ),
            ),
          ),
          if (caps.platform == DesktopHostPlatform.macos)
            AppSwitchRow(
              title: 'Use macOS Global Menu Bar',
              value: c.useMacOsGlobalMenuBar,
              onChanged: (v) =>
                  _apply(() async => c.setUseMacOsGlobalMenuBar(v)),
            ),
        ],
      ),
      _buildToolbarGroup(),
      AppSettingsGroup(
        title: 'Panes',
        children: [
          AppSwitchRow(
            title: 'Show Project Pane',
            value: c.leftPaneVisible,
            onChanged: (v) => _apply(() async => c.setLeftPaneVisible(v)),
          ),
          AppSwitchRow(
            title: 'Show Inspector Pane',
            value: c.inspectorPaneVisible,
            onChanged: (v) => _apply(() async => c.setInspectorPaneVisible(v)),
          ),
        ],
      ),
    ]);
  }

  Widget _buildToolbarGroup() {
    final c = widget.controller;
    return AppSettingsGroup(
      title: 'Toolbar & Layout',
      description: 'Right-click the toolbar anytime to customize it quickly.',
      children: [
        AppSwitchRow(
          switchKey: const Key('settings_show_toolbar_switch'),
          title: 'Show Toolbar',
          value: c.toolbarVisible,
          onChanged: (v) => _apply(() async => c.setToolbarVisible(v)),
        ),
        AppSettingsRow(
          title: 'Toolbar Position',
          enabled: c.toolbarVisible,
          trailing: SegmentedButton<ToolbarPlacement>(
            segments: const [
              ButtonSegment(
                value: ToolbarPlacement.ownRow,
                icon: Icon(Icons.view_agenda_outlined),
                label: Text('Own Row'),
              ),
              ButtonSegment(
                value: ToolbarPlacement.menuBar,
                icon: Icon(Icons.view_stream_outlined),
                label: Text('In Menu Bar'),
              ),
            ],
            selected: {c.toolbarPlacement},
            showSelectedIcon: false,
            onSelectionChanged: c.toolbarVisible
                ? (sel) => _apply(() async => c.setToolbarPlacement(sel.first))
                : null,
          ),
        ),
        AppSettingsRow(
          title: 'Toolbar Style',
          enabled: c.toolbarOnOwnRow,
          trailing: _control(
            AppDropdown<ToolbarStyle>(
              key: ValueKey(c.toolbarStyle),
              dense: true,
              value: c.toolbarStyle,
              items: [
                for (final style in ToolbarStyle.values)
                  AppDropdownItem(style, style.label),
              ],
              onChanged: (v) {
                if (c.toolbarOnOwnRow) {
                  _apply(() async => c.setToolbarStyle(v));
                }
              },
            ),
          ),
        ),
        AppSettingsRow(
          title: 'Toolbar Buttons',
          enabled: c.toolbarVisible,
          child: Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final item in ToolbarItem.values)
                FilterChip(
                  avatar: Icon(item.icon),
                  label: Text(item.menuLabel),
                  selected: c.isToolbarItemVisible(item),
                  showCheckmark: false,
                  visualDensity: VisualDensity.compact,
                  onSelected: c.toolbarVisible
                      ? (v) => _apply(() => c.setToolbarItemVisible(item, v))
                      : null,
                ),
            ],
          ),
        ),
        AppSettingsRow(
          title: 'Reset toolbar',
          trailing: OutlinedButton(
            onPressed: () => _apply(() async => c.resetToolbar()),
            child: const Text('Reset Toolbar'),
          ),
        ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // Tab 4: Git (all D5 Git tab options)
  // ---------------------------------------------------------------------------

  Widget _buildGitTab(ThemeData theme) {
    final c = widget.controller;
    return _buildPage([
      AppSettingsGroup(
        title: 'Identity & Defaults (Global Git Config)',
        children: [
          AppSettingsRow(
            title: 'user.name',
            trailing: SizedBox(
              width: _controlWidth,
              child: TextField(
                controller: _globalNameCtrl,
                style: const TextStyle(fontSize: 12.5),
                decoration: const InputDecoration(hintText: 'Your Name'),
              ),
            ),
          ),
          AppSettingsRow(
            title: 'user.email',
            trailing: SizedBox(
              width: _controlWidth,
              child: TextField(
                controller: _globalEmailCtrl,
                style: const TextStyle(fontSize: 12.5),
                decoration: const InputDecoration(hintText: 'you@example.com'),
              ),
            ),
          ),
          AppSettingsRow(
            title: 'Default branch (init.defaultBranch)',
            trailing: SizedBox(
              width: _controlWidth,
              child: TextField(
                controller: _defaultBranchCtrl,
                style: AppTheme.monoStyle(fontSize: 12),
                decoration: const InputDecoration(hintText: 'main'),
              ),
            ),
          ),
          AppSwitchRow(
            title: 'Sign commits by default (commit.gpgsign)',
            value: _signingEnabled,
            onChanged: (v) => setState(() => _signingEnabled = v),
          ),
          AppSettingsRow(
            title: 'Signing format (gpg.format)',
            trailing: _control(
              AppDropdown<String>(
                dense: true,
                value: _signingFormat,
                items: const [
                  AppDropdownItem('openpgp', 'OpenPGP (GPG)'),
                  AppDropdownItem('ssh', 'SSH'),
                ],
                onChanged: (v) => setState(() => _signingFormat = v),
              ),
            ),
          ),
          AppSettingsRow(
            title: 'Signing key (user.signingkey)',
            trailing: SizedBox(
              width: _controlWidth,
              child: TextField(
                controller: _signingKeyCtrl,
                style: AppTheme.monoStyle(fontSize: 12),
                decoration: const InputDecoration(hintText: 'Key ID / path'),
              ),
            ),
          ),
          AppSettingsRow(
            title: 'External diff tool (diff.tool)',
            trailing: SizedBox(
              width: _controlWidth,
              child: TextField(
                controller: _diffToolCtrl,
                style: AppTheme.monoStyle(fontSize: 12),
                decoration: const InputDecoration(hintText: 'e.g. meld'),
              ),
            ),
          ),
          AppSettingsRow(
            title: 'Save global Git config',
            trailing: FilledButton(
              onPressed: _saveGlobalGitIdentity,
              child: const Text('Apply Global Config'),
            ),
          ),
        ],
      ),
      AppSettingsGroup(
        title: 'Fetch, Pull & Push',
        children: [
          AppSettingsRow(
            title: 'Default pull mode',
            trailing: _control(
              AppDropdown<PullMode>(
                dense: true,
                value: c.pullMode,
                items: const [
                  AppDropdownItem(PullMode.merge, 'Merge (--no-rebase)'),
                  AppDropdownItem(PullMode.rebase, 'Rebase (--rebase)'),
                  AppDropdownItem(PullMode.ffOnly, 'Fast-forward only'),
                ],
                onChanged: (m) => _apply(() async => c.setPullMode(m)),
              ),
            ),
          ),
          AppSwitchRow(
            title: 'Autostash on pull/rebase',
            value: c.autostash,
            onChanged: (v) => _apply(() async => c.setAutostash(v)),
          ),
          AppSwitchRow(
            title: 'Prune deleted remote branches on fetch',
            value: c.pruneOnFetch,
            onChanged: (v) => _apply(() async => c.setPruneOnFetch(v)),
          ),
          AppSwitchRow(
            title: 'Fetch tags by default',
            value: c.fetchTags,
            onChanged: (v) => _apply(() async => c.setFetchTags(v)),
          ),
          AppSwitchRow(
            title: 'Auto-fetch in background',
            subtitle: 'Silent and non-interactive; never prompts for auth.',
            value: c.autoFetchEnabled,
            onChanged: (v) => _apply(() async => c.setAutoFetchEnabled(v)),
          ),
          AppSettingsRow(
            title: 'Auto-fetch interval',
            enabled: c.autoFetchEnabled,
            trailing: _control(
              AppDropdown<int>(
                dense: true,
                value: [5, 10, 30].contains(c.autoFetchIntervalMinutes)
                    ? c.autoFetchIntervalMinutes
                    : 10,
                items: const [
                  AppDropdownItem(5, 'Every 5 minutes'),
                  AppDropdownItem(10, 'Every 10 minutes'),
                  AppDropdownItem(30, 'Every 30 minutes'),
                ],
                onChanged: (v) =>
                    _apply(() async => c.setAutoFetchIntervalMinutes(v)),
              ),
            ),
          ),
          AppSwitchRow(
            title: 'Auto-set upstream on first push',
            value: c.pushAutoSetupRemote,
            onChanged: (v) => _apply(() async => c.setPushAutoSetupRemote(v)),
          ),
          AppSwitchRow(
            title: 'Confirm before push and pull',
            value: c.confirmBeforePush,
            onChanged: (v) => _apply(() async => c.setConfirmBeforePush(v)),
          ),
        ],
      ),
      AppSettingsGroup(
        title: 'Commit & Conflict Resolution',
        children: [
          AppSwitchRow(
            title: 'Sign-off commits by default (--signoff)',
            value: c.signOffDefault,
            onChanged: (v) => _apply(() => c.setSignOffDefault(v)),
          ),
          AppSettingsRow(
            title: 'Subject length guide',
            trailing: _control(
              AppDropdown<int>(
                dense: true,
                value: c.subjectLengthGuide == 72 ? 72 : 50,
                items: const [
                  AppDropdownItem(50, '50 characters'),
                  AppDropdownItem(72, '72 characters'),
                ],
                onChanged: (v) => _apply(() => c.setSubjectLengthGuide(v)),
              ),
            ),
          ),
          AppSwitchRow(
            title: 'Show "Commit & Push" button',
            value: c.showCommitAndPush,
            onChanged: (v) => _apply(() => c.setShowCommitAndPush(v)),
          ),
          AppSettingsRow(
            title: 'Merge conflict style',
            trailing: _control(
              AppDropdown<String>(
                dense: true,
                value: c.mergeConflictStyle,
                items: const [
                  AppDropdownItem('merge', 'merge'),
                  AppDropdownItem('diff3', 'diff3'),
                  AppDropdownItem('zdiff3', 'zdiff3 (recommended)'),
                ],
                onChanged: (v) =>
                    _apply(() async => c.setMergeConflictStyle(v)),
              ),
            ),
          ),
          AppSwitchRow(
            title: 'Enable rerere (reuse recorded resolution)',
            value: c.rerereEnabled,
            onChanged: (v) => _apply(() async => c.setRerereEnabled(v)),
          ),
          AppSwitchRow(
            title: 'Auto-open conflict resolver after conflicts',
            value: c.autoOpenConflictResolver,
            onChanged: (v) =>
                _apply(() async => c.setAutoOpenConflictResolver(v)),
          ),
          _buildMergeToolRow(),
        ],
      ),
      AppSettingsGroup(
        title: 'Credentials',
        children: [
          AppSettingsRow(
            title: 'Credential helper',
            subtitle: 'Read-only from global Git config.',
            trailing: Text(
              _credentialHelper,
              style: AppTheme.monoStyle(fontSize: 12),
            ),
          ),
          AppSettingsRow(
            title: 'Saved credentials',
            trailing: OutlinedButton(
              onPressed: _forgetCredentialsForHost,
              child: const Text('Forget Saved Credentials for Host…'),
            ),
          ),
        ],
      ),
    ]);
  }

  String? get _mergeToolProblem {
    final t = _mergeToolCtrl.text.trim();
    if (t.isEmpty) return null;
    if (!t.contains('{merged}') && !t.contains('%merged')) {
      return 'The command must contain {merged}: the conflicted file to write.';
    }
    return null;
  }

  Future<void> _applyMergeTool(String command) async {
    if (_mergeToolProblem != null) {
      setState(() {});
      return;
    }
    widget.controller.setMergeToolCommand(command);
    await _notifyMainWindow();
    if (mounted) _checkMergeTool();
  }

  void _checkMergeTool() {
    final t = _mergeToolCtrl.text.trim();
    setState(() {
      if (t.isEmpty) {
        _mergeToolCheck = null;
        return;
      }
      final found = findMergeToolExecutable(t);
      final program = splitCommandLine(t).firstOrNull ?? t;
      _mergeToolCheck = found == null
          ? ('"$program" was not found on PATH.', false)
          : ('Found $found', true);
    });
  }

  Widget _buildMergeToolRow() {
    final problem = _mergeToolProblem;
    final saved = widget.controller.mergeToolCommand ?? '';
    final pending = _mergeToolCtrl.text.trim() != saved;
    return AppSettingsRow(
      title: 'External merge tool',
      subtitle: 'Placeholders: {base} {mine} {theirs} {merged}.',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: TextField(
                  key: const Key('settings_merge_tool_field'),
                  controller: _mergeToolCtrl,
                  style: AppTheme.monoStyle(fontSize: 12),
                  decoration: const InputDecoration(
                    hintText: 'None (use built-in resolver only)',
                  ),
                  onChanged: (_) => setState(() => _mergeToolCheck = null),
                  onSubmitted: _applyMergeTool,
                ),
              ),
              const SizedBox(width: 6),
              MenuAnchor(
                menuChildren: [
                  for (final preset in MergeToolPreset.all)
                    MenuItemButton(
                      onPressed: () {
                        _mergeToolCtrl.text = preset.command;
                        _applyMergeTool(preset.command);
                      },
                      child: Text(preset.name),
                    ),
                ],
                builder: (context, menu, _) => OutlinedButton.icon(
                  icon: const Icon(Icons.list_alt, size: 15),
                  label: const Text('Presets'),
                  onPressed: () => menu.isOpen ? menu.close() : menu.open(),
                ),
              ),
              const SizedBox(width: 6),
              OutlinedButton(
                onPressed: _mergeToolCtrl.text.trim().isEmpty
                    ? null
                    : _checkMergeTool,
                child: const Text('Check'),
              ),
              const SizedBox(width: 6),
              if (saved.isNotEmpty && !pending)
                OutlinedButton(
                  onPressed: () {
                    _mergeToolCtrl.clear();
                    _applyMergeTool('');
                  },
                  child: const Text('Clear'),
                )
              else
                FilledButton(
                  onPressed: pending && problem == null
                      ? () => _applyMergeTool(_mergeToolCtrl.text)
                      : null,
                  child: const Text('Apply'),
                ),
            ],
          ),
          if (problem != null || _mergeToolCheck != null) ...[
            const SizedBox(height: 10),
            AppInlineMessage(
              problem ?? _mergeToolCheck!.$1,
              kind: problem != null
                  ? AppMessageKind.error
                  : (_mergeToolCheck!.$2
                        ? AppMessageKind.success
                        : AppMessageKind.warning),
            ),
          ],
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Tab 5: Repository & Diff
  // ---------------------------------------------------------------------------

  Widget _buildRepoAndDiffTab() {
    final c = widget.controller;
    return _buildPage([
      AppSettingsGroup(
        title: 'Diff Viewer',
        children: [
          AppSettingsRow(
            title: 'Default Diff Layout',
            trailing: _control(
              AppDropdown<DiffViewMode>(
                key: ValueKey(c.diffViewMode),
                dense: true,
                value: c.diffViewMode,
                items: const [
                  AppDropdownItem(
                    DiffViewMode.sideBySide,
                    'Side-by-Side',
                    icon: Icons.vertical_split_outlined,
                  ),
                  AppDropdownItem(
                    DiffViewMode.unified,
                    'Unified',
                    icon: Icons.view_agenda_outlined,
                  ),
                ],
                onChanged: (m) => _apply(() async => c.setDiffViewMode(m)),
              ),
            ),
          ),
          AppSwitchRow(
            title: 'Ignore whitespace (-w)',
            value: c.diffIgnoreWhitespace,
            onChanged: (v) => _apply(() => c.setDiffIgnoreWhitespace(v)),
          ),
          AppSettingsRow(
            title: 'Context lines (-U)',
            trailing: _control(
              AppDropdown<int>(
                dense: true,
                value: [1, 3, 5, 10, 20].contains(c.diffContextLines)
                    ? c.diffContextLines
                    : 3,
                items: const [
                  AppDropdownItem(1, '1 line'),
                  AppDropdownItem(3, '3 lines (default)'),
                  AppDropdownItem(5, '5 lines'),
                  AppDropdownItem(10, '10 lines'),
                  AppDropdownItem(20, '20 lines'),
                ],
                onChanged: (v) => _apply(() => c.setDiffContextLines(v)),
              ),
            ),
          ),
          AppSwitchRow(
            title: 'Word diff (--word-diff=plain)',
            value: c.diffWordDiff,
            onChanged: (v) => _apply(() => c.setDiffWordDiff(v)),
          ),
          AppSwitchRow(
            title: 'Detect renames (-M)',
            value: c.renameDetection,
            onChanged: (v) => _apply(() => c.setRenameDetection(v)),
          ),
        ],
      ),
      AppSettingsGroup(
        title: 'Status & Graph',
        children: [
          AppSettingsRow(
            title: 'Untracked files shown',
            trailing: _control(
              AppDropdown<String>(
                dense: true,
                value: c.untrackedFilesMode,
                items: const [
                  AppDropdownItem('all', 'All individual files'),
                  AppDropdownItem('normal', 'Normal (collapse directories)'),
                  AppDropdownItem('no', 'None'),
                ],
                onChanged: (v) => _apply(() => c.setUntrackedFilesMode(v)),
              ),
            ),
          ),
          AppSwitchRow(
            title: 'Show ignored files',
            value: c.showIgnoredFiles,
            onChanged: (v) => _apply(() async => c.setShowIgnoredFiles(v)),
          ),
          AppSwitchRow(
            title: 'Show submodule changes',
            value: c.showSubmoduleChanges,
            onChanged: (v) => _apply(() => c.setShowSubmoduleChanges(v)),
          ),
          AppSettingsRow(
            title: 'Log page size',
            trailing: _control(
              AppDropdown<int>(
                dense: true,
                value: [100, 250, 500, 1000].contains(c.logPageSize)
                    ? c.logPageSize
                    : 500,
                items: const [
                  AppDropdownItem(100, '100 commits'),
                  AppDropdownItem(250, '250 commits'),
                  AppDropdownItem(500, '500 commits (default)'),
                  AppDropdownItem(1000, '1000 commits'),
                ],
                onChanged: (v) => _apply(() => c.setLogPageSize(v)),
              ),
            ),
          ),
          AppSettingsRow(
            title: 'Graph order',
            trailing: _control(
              AppDropdown<bool>(
                dense: true,
                value: c.graphTopoOrder,
                items: const [
                  AppDropdownItem(true, 'Topological (--topo-order)'),
                  AppDropdownItem(false, 'Chronological (--date-order)'),
                ],
                onChanged: (v) => _apply(() => c.setGraphTopoOrder(v)),
              ),
            ),
          ),
          AppSwitchRow(
            title: 'Show remote branches in graph by default',
            value: c.showRemoteBranchesInGraph,
            onChanged: (v) => _apply(() => c.setShowRemoteBranchesInGraph(v)),
          ),
          AppSettingsRow(
            title: 'Date format',
            trailing: _control(
              AppDropdown<bool>(
                dense: true,
                value: c.relativeDates,
                items: const [
                  AppDropdownItem(true, 'Relative (e.g. 2 hours ago)'),
                  AppDropdownItem(false, 'Absolute'),
                ],
                onChanged: (v) => _apply(() => c.setRelativeDates(v)),
              ),
            ),
          ),
        ],
      ),
    ]);
  }

  // ---------------------------------------------------------------------------
  // Tab 6: Editor (unchanged from SVN app)
  // ---------------------------------------------------------------------------

  Widget _buildEditorTab() {
    final c = widget.controller;
    final e = c.editorSettings;
    Future<void> update(EditorSettings next) =>
        _apply(() async => c.setEditorSettings(next));

    return _buildPage([
      AppSettingsGroup(
        title: 'Text Display',
        children: [
          AppSettingsRow(
            title: 'Font Size',
            trailing: SizedBox(
              width: _controlWidth,
              child: Row(
                children: [
                  Expanded(
                    child: Slider(
                      key: const Key('editor_font_size_slider'),
                      min: EditorSettings.minFontSize,
                      max: EditorSettings.maxFontSize,
                      divisions:
                          (EditorSettings.maxFontSize -
                                  EditorSettings.minFontSize)
                              .round(),
                      value: e.fontSize,
                      onChanged: (v) => update(e.copyWith(fontSize: v)),
                    ),
                  ),
                  SizedBox(
                    width: 40,
                    child: Text(
                      '${e.fontSize.toStringAsFixed(0)} px',
                      textAlign: TextAlign.end,
                      style: const TextStyle(fontSize: 12),
                    ),
                  ),
                ],
              ),
            ),
          ),
          AppSwitchRow(
            title: 'Word Wrap',
            value: e.wordWrap,
            onChanged: (v) => update(e.copyWith(wordWrap: v)),
          ),
          AppSwitchRow(
            title: 'Show Line Numbers',
            value: e.showLineNumbers,
            onChanged: (v) => update(e.copyWith(showLineNumbers: v)),
          ),
          AppSwitchRow(
            title: 'Highlight Current Line',
            value: e.highlightCurrentLine,
            onChanged: (v) => update(e.copyWith(highlightCurrentLine: v)),
          ),
          AppSwitchRow(
            title: 'Show Change Markers',
            value: e.showChangeMarkers,
            onChanged: (v) => update(e.copyWith(showChangeMarkers: v)),
          ),
          AppSwitchRow(
            title: 'Show Minimap',
            value: e.showMinimap,
            onChanged: (v) => update(e.copyWith(showMinimap: v)),
          ),
        ],
      ),
      AppSettingsGroup(
        title: 'Indentation',
        children: [
          AppSettingsRow(
            title: 'Indent With',
            trailing: _control(
              AppDropdown<EditorIndentMode>(
                dense: true,
                value: e.indentMode,
                items: [
                  for (final mode in EditorIndentMode.values)
                    AppDropdownItem(mode, mode.label),
                ],
                onChanged: (m) => update(e.copyWith(indentMode: m)),
              ),
            ),
          ),
          AppSettingsRow(
            title: 'Indent Size',
            trailing: _control(
              AppDropdown<int>(
                dense: true,
                value: e.indentSize,
                items: [
                  for (final n in EditorSettings.indentSizes)
                    AppDropdownItem(n, '$n spaces'),
                ],
                onChanged: (n) => update(e.copyWith(indentSize: n)),
              ),
            ),
          ),
        ],
      ),
      AppSettingsGroup(
        title: 'Autosave & On Save',
        children: [
          AppSwitchRow(
            title: 'Enable Autosave',
            value: e.autoSave,
            onChanged: (v) => update(e.copyWith(autoSave: v)),
          ),
          AppSettingsRow(
            title: 'Autosave Interval',
            trailing: _control(
              AppDropdown<int>(
                dense: true,
                value: e.autoSaveIntervalSeconds,
                items: [
                  for (final n in EditorSettings.autoSaveIntervals)
                    AppDropdownItem(n, _formatInterval(n)),
                ],
                onChanged: (n) {
                  if (e.autoSave) update(e.copyWith(autoSaveIntervalSeconds: n));
                },
              ),
            ),
          ),
          AppSwitchRow(
            title: 'Trim Trailing Whitespace',
            value: e.trimTrailingWhitespace,
            onChanged: (v) => update(e.copyWith(trimTrailingWhitespace: v)),
          ),
          AppSwitchRow(
            title: 'Insert Final Newline',
            value: e.insertFinalNewline,
            onChanged: (v) => update(e.copyWith(insertFinalNewline: v)),
          ),
        ],
      ),
    ]);
  }

  // ---------------------------------------------------------------------------
  // Tab 7: Hosting placeholder (filled in Phase 14)
  // ---------------------------------------------------------------------------

  Widget _buildHostingPlaceholderTab() {
    return _buildPage([
      const AppSettingsGroup(
        title: 'Hosting Providers',
        description: 'GitHub (`gh` CLI) and GitLab (`glab` CLI) integration.',
        children: [
          AppSettingsRow(
            title: 'Provider setup',
            child: AppInlineMessage(
              'Hosting CLI detection, accounts, self-managed hosts, and PR '
              'defaults are configured in Phase 14.',
              kind: AppMessageKind.info,
            ),
          ),
        ],
      ),
    ]);
  }

  static String _formatInterval(int seconds) => seconds < 60
      ? '$seconds second${seconds == 1 ? '' : 's'}'
      : '${seconds ~/ 60} minute${seconds == 60 ? '' : 's'}';

  // ---------------------------------------------------------------------------
  // Tab 8: Keyboard Shortcuts
  // ---------------------------------------------------------------------------

  Future<void> _editShortcut(AppShortcutAction action, bool isMacOs) async {
    final saved = await showKeyBindingEditor(
      context,
      shortcuts: widget.controller.shortcuts,
      action: action,
      isMacOs: isMacOs,
      onSave: (bindings) => widget.controller.setShortcutBindings(
        action,
        bindings,
        isMacOs: isMacOs,
      ),
    );
    if (saved) await _notifyMainWindow();
  }

  Future<void> _resetAllShortcuts() async {
    final confirmed = await showAppConfirmDialog(
      context,
      title: 'Reset Keyboard Shortcuts?',
      message: 'Every command goes back to its default shortcut.',
      confirmLabel: 'Reset',
      icon: Icons.restore,
      destructive: true,
    );
    if (!confirmed) return;
    await _apply(widget.controller.resetAllShortcuts);
  }

  Widget _buildShortcutsTab(ThemeData theme, WindowCapabilities caps) {
    final c = widget.controller;
    final isMac = caps.platform == DesktopHostPlatform.macos;
    final shortcuts = c.shortcuts;
    final query = _shortcutFilter.trim().toLowerCase();
    bool matches(AppShortcutAction a) =>
        query.isEmpty ||
        a.label.toLowerCase().contains(query) ||
        shortcuts
            .of(a)
            .any((b) => b.label(isMacOs: isMac).toLowerCase().contains(query));
    final muted = theme.colorScheme.onSurface.withValues(alpha: 0.5);

    Widget row(AppShortcutAction action) {
      final bindings = shortcuts.of(action);
      final customized = shortcuts.isCustomized(action);
      return AppSettingsRow(
        key: ValueKey('shortcut_row_${action.name}'),
        title: action.label,
        subtitle: customized ? 'Customized' : null,
        onTap: () => _editShortcut(action, isMac),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (bindings.isEmpty)
              Text('None', style: TextStyle(fontSize: 12, color: muted))
            else
              for (final (i, b) in bindings.indexed) ...[
                if (i > 0) const SizedBox(width: 6),
                AppKeyCap(b.label(isMacOs: isMac)),
              ],
            const SizedBox(width: 6),
            SizedBox(
              width: 28,
              child: customized
                  ? IconButton(
                      tooltip: 'Reset to default',
                      icon: const Icon(Icons.restore, size: 16),
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints.tightFor(
                        width: 28,
                        height: 28,
                      ),
                      onPressed: () => _apply(() => c.resetShortcut(action)),
                    )
                  : null,
            ),
            IconButton(
              tooltip: 'Edit shortcut',
              icon: const Icon(Icons.edit_outlined, size: 16),
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints.tightFor(width: 28, height: 28),
              onPressed: () => _editShortcut(action, isMac),
            ),
          ],
        ),
      );
    }

    final groups = <Widget>[
      for (final category in ShortcutCategory.values)
        if (AppShortcutAction.values
                .where((a) => a.category == category && matches(a))
                .toList()
            case final actions when actions.isNotEmpty)
          AppSettingsGroup(
            title: category.label,
            children: [for (final a in actions) row(a)],
          ),
    ];

    return _buildPage([
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _shortcutFilterCtrl,
                  style: const TextStyle(fontSize: 12.5),
                  decoration: InputDecoration(
                    fillColor: Theme.of(context).scaffoldBackgroundColor,
                    hintText: 'Search commands or keys…',
                    prefixIcon: const Icon(Icons.search, size: 16),
                    suffixIcon: _shortcutFilter.isEmpty
                        ? null
                        : IconButton(
                            tooltip: 'Clear',
                            icon: const Icon(Icons.close, size: 14),
                            onPressed: () => setState(() {
                              _shortcutFilterCtrl.clear();
                              _shortcutFilter = '';
                            }),
                          ),
                  ),
                  onChanged: (v) => setState(() => _shortcutFilter = v),
                ),
              ),
              const SizedBox(width: 8),
              OutlinedButton.icon(
                icon: const Icon(Icons.restore, size: 16),
                label: const Text('Reset All'),
                onPressed: shortcuts.overrides.isEmpty
                    ? null
                    : _resetAllShortcuts,
              ),
            ],
          ),
        ],
      ),
      if (groups.isEmpty)
        Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text(
              'No commands match "$_shortcutFilter".',
              style: TextStyle(fontSize: 12.5, color: muted),
            ),
          ),
        )
      else
        ...groups,
    ]);
  }

  Widget _buildFooter(ThemeData theme) {
    return Container(
      height: 48,
      padding: const EdgeInsets.symmetric(horizontal: 14),
      decoration: BoxDecoration(
        color: theme.cardColor,
        border: Border(top: BorderSide(color: theme.dividerColor)),
      ),
      child: Row(
        children: [
          TextButton.icon(
            icon: const Icon(Icons.restore, size: 16),
            label: const Text('Reset to Defaults'),
            onPressed: _resetToDefaults,
          ),
          const Spacer(),
          FilledButton(onPressed: _closeWindow, child: const Text('Close')),
        ],
      ),
    );
  }

  String _systemLayoutHint(WindowCapabilities caps) {
    final env = caps.desktopEnvironment.isNotEmpty
        ? '${caps.platform.name} / ${caps.desktopEnvironment}'
        : caps.platform.name;
    final layout = caps.decorationLayout.isNotEmpty
        ? caps.decorationLayout
        : 'default';
    return 'Detected: $env (layout "$layout")';
  }
}

class _SettingsTitleBar extends StatelessWidget {
  const _SettingsTitleBar({
    required this.controller,
    required this.windowService,
    required this.isStandaloneWindow,
    required this.onClose,
  });

  final GitController controller;
  final WindowControlService windowService;
  final bool isStandaloneWindow;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final caps = windowService.capabilities;
    final layout = DecorationLayout.resolve(
      capabilities: caps,
      positionOverride: controller.windowControlsPosition,
      textDirection: Directionality.of(context),
    );

    Widget wrapDrag(Widget child) {
      if (!isStandaloneWindow) return child;
      return WindowDragArea(windowService: windowService, child: child);
    }

    final closeLeading =
        isStandaloneWindow &&
        !layout.hasLeadingNativeSpacer &&
        layout.leadingButtons.contains(WindowControlButton.close);
    final closeTrailing =
        !isStandaloneWindow ||
        (!layout.hasLeadingNativeSpacer && !closeLeading);

    Widget closeButton({required bool leading}) {
      if (!isStandaloneWindow) {
        return Padding(
          padding: const EdgeInsets.only(right: 6),
          child: IconButton(
            tooltip: 'Close Settings',
            icon: const Icon(Icons.close, size: 16),
            onPressed: onClose,
          ),
        );
      }
      return WindowControlStrip(
        buttons: const [WindowControlButton.close],
        platform: caps.platform,
        isMaximized: caps.isMaximized,
        isFocused: caps.isFocused,
        isLeading: leading,
        windowService: windowService,
        onClose: onClose,
      );
    }

    return Container(
      height: 36,
      decoration: BoxDecoration(
        color: theme.cardColor,
        border: Border(bottom: BorderSide(color: theme.dividerColor)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (isStandaloneWindow && layout.hasLeadingNativeSpacer)
            wrapDrag(const SizedBox(width: 76, height: double.infinity))
          else if (closeLeading)
            closeButton(leading: true),
          wrapDrag(
            Padding(
              padding: const EdgeInsets.only(left: 12, right: 8),
              child: Icon(
                Icons.settings,
                size: 16,
                color: Theme.of(context).colorScheme.primary,
              ),
            ),
          ),
          Expanded(
            child: wrapDrag(
              const Align(
                alignment: AlignmentDirectional.centerStart,
                child: Text(
                  'Settings — Smart Git Client',
                  style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
          ),
          if (closeTrailing) closeButton(leading: false),
        ],
      ),
    );
  }
}
