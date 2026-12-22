import 'package:flutter/services.dart';

/// Method channel registered by the native Linux, macOS, and Windows runners
/// for window controls, chrome metrics, and settings-window coordination.
const gitWindowControlsChannel = MethodChannel(
  'smart_git_client/window_controls',
);

/// Native title of the main window.
const gitWindowTitle = 'Smart Git Client';
