import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_pty2/flutter_pty2.dart';
import 'package:path/path.dart' as p;
import 'package:xterm2/xterm.dart';

/// What to run in a terminal and where.
@immutable
class TerminalLaunchSpec {
  const TerminalLaunchSpec({
    required this.executable,
    required this.arguments,
    required this.workingDirectory,
    required this.environment,
    required this.columns,
    required this.rows,
  });

  /// The user's shell, started in [workingDirectory].
  factory TerminalLaunchSpec.shell({
    required String workingDirectory,
    required int columns,
    required int rows,
  }) {
    final (executable, arguments) = defaultShell();
    return TerminalLaunchSpec(
      executable: executable,
      arguments: arguments,
      workingDirectory: workingDirectory,
      environment: terminalEnvironment(
        Platform.environment,
        executablePath: Platform.resolvedExecutable,
      ),
      columns: columns,
      rows: rows,
    );
  }

  final String executable;
  final List<String> arguments;
  final String workingDirectory;

  /// The complete environment; nothing else is inherited.
  final Map<String, String> environment;
  final int columns;
  final int rows;
}

/// A program attached to a pseudo-terminal.
abstract interface class TerminalProcess {
  Stream<List<int>> get output;

  /// Completes after the program has exited and its output was delivered.
  Future<int> get exitCode;

  /// Whether a command started from the shell is still running.
  bool get isBusy;

  void write(String data);
  void resize(int columns, int rows);
  Future<void> close();
}

typedef TerminalLauncher = Future<TerminalProcess> Function(
  TerminalLaunchSpec spec,
);

/// The user's preferred shell and its arguments.
(String, List<String>) defaultShell() {
  final env = Platform.environment;
  if (Platform.isWindows) {
    final root = env['SystemRoot'] ?? r'C:\Windows';
    final powershell = p.join(
      root,
      'System32',
      'WindowsPowerShell',
      'v1.0',
      'powershell.exe',
    );
    if (File(powershell).existsSync()) return (powershell, const ['-NoLogo']);
    return (env['COMSPEC'] ?? p.join(root, 'System32', 'cmd.exe'), const []);
  }
  final candidates = [
    ?env['SHELL'],
    if (Platform.isMacOS) '/bin/zsh',
    '/bin/bash',
    '/bin/sh',
  ];
  final shell = candidates.firstWhere(
    (s) => s.isNotEmpty && File(s).existsSync(),
    orElse: () => '/bin/sh',
  );
  // Apps opened from Finder don't get the user's PATH; a login shell sets it.
  return (shell, Platform.isMacOS ? const ['-l'] : const []);
}

/// [base] prepared for an interactive shell.
///
/// The AppImage launcher puts its own libraries and tools first on
/// `LD_LIBRARY_PATH`, `PATH` and `XDG_DATA_DIRS`. System programs such as git
/// and ssh must not load those, so entries inside the bundle are removed.
@visibleForTesting
Map<String, String> terminalEnvironment(
  Map<String, String> base, {
  required String executablePath,
}) {
  final env = Map<String, String>.of(base);
  final appDir = base['APPDIR'];
  // An AppImage started with AppRun directly has no APPDIR.
  final binDir = p.dirname(executablePath);
  final bundle = (appDir != null && appDir.isNotEmpty)
      ? appDir
      : (binDir.endsWith('/usr/bin') && binDir != '/usr/bin')
      ? p.dirname(p.dirname(binDir))
      : null;
  if (bundle != null) {
    for (final key in const ['LD_LIBRARY_PATH', 'PATH', 'XDG_DATA_DIRS']) {
      final value = env[key];
      if (value == null) continue;
      final kept = value
          .split(':')
          .where(
            (e) => e.isNotEmpty && !p.equals(e, bundle) && !p.isWithin(bundle, e),
          )
          .join(':');
      if (kept.isEmpty) {
        env.remove(key);
      } else {
        env[key] = kept;
      }
    }
    for (final key in const ['APPDIR', 'APPIMAGE', 'ARGV0', 'OWD']) {
      env.remove(key);
    }
  }
  env['TERM'] = 'xterm-256color';
  env['COLORTERM'] = 'truecolor';
  env['TERM_PROGRAM'] = 'SmartGitClient';
  env.remove('TERM_PROGRAM_VERSION');
  return env;
}

/// Starts [spec] in a native pseudo-terminal.
Future<TerminalProcess> launchPty(TerminalLaunchSpec spec) async {
  final session = await Pty.spawn(
    PtySpawnOptions(
      executable: spec.executable,
      arguments: spec.arguments,
      workingDirectory: spec.workingDirectory,
      environment: PtyEnvironment.replace(spec.environment),
      size: PtySize(columns: spec.columns, rows: spec.rows),
    ),
  );
  return _PtyProcess(session);
}

class _PtyProcess implements TerminalProcess {
  _PtyProcess(this._session);

  final PtySession _session;
  bool _ended = false;

  @override
  Stream<List<int>> get output => _session.output;

  @override
  late final Future<int> exitCode = _session.done.then((exit) {
    _ended = true;
    return switch (exit) {
      PtyExitCode(:final code) => code,
      // Shells report a signal as 128 + its number.
      PtySignalExit(:final signal) => 128 + signal,
    };
  });

  @override
  bool get isBusy {
    if (_ended) return false;
    try {
      return _session.hasForegroundProcess;
    } on PtyException {
      return false;
    }
  }

  @override
  void write(String data) {
    if (_ended) return;
    // Input that races with the shell's exit has nowhere to go.
    unawaited(
      _session.input
          .writeUtf8(data)
          .catchError((Object _) {}, test: (e) => e is PtyException),
    );
  }

  @override
  void resize(int columns, int rows) {
    if (_ended) return;
    try {
      _session.resize(PtySize(columns: columns, rows: rows));
    } on PtyException {
      // The shell exited while the pane was being resized.
    }
  }

  @override
  Future<void> close() {
    _ended = true;
    return _session.close();
  }
}

enum TerminalStatus { idle, starting, running, exited, failed }

/// One repository's terminal: the screen contents plus the shell behind it.
///
/// It belongs to the repository tab rather than to the pane, because dock
/// panes are destroyed whenever another dock tab is selected.
class RepoTerminal extends ChangeNotifier {
  RepoTerminal({
    required this.workingDirectory,
    this._launcher = launchPty,
    this.onCommandSettled,
    this.settleDelay = const Duration(milliseconds: 400),
  }) {
    terminal.onOutput = _onInput;
    terminal.onResize = (columns, rows, _, _) =>
        _process?.resize(columns, rows);
  }

  final String workingDirectory;
  final TerminalLauncher _launcher;

  /// Called when a command entered by the user looks finished. Returns false
  /// to be asked again a little later.
  final bool Function()? onCommandSettled;
  final Duration settleDelay;

  final Terminal terminal = Terminal(
    maxLines: 10000,
    platform: Platform.isMacOS
        ? TerminalTargetPlatform.macos
        : Platform.isWindows
        ? TerminalTargetPlatform.windows
        : TerminalTargetPlatform.linux,
    windowsPtyMode: Platform.isWindows,
  );
  final TerminalController selection = TerminalController();

  TerminalStatus _status = TerminalStatus.idle;
  TerminalStatus get status => _status;

  int? _exitCode;
  int? get exitCode => _exitCode;

  String? _error;
  String? get error => _error;

  TerminalProcess? _process;
  StreamSubscription<String>? _outputSub;
  Timer? _settleTimer;
  bool _commandPending = false;
  bool _disposed = false;

  /// Increases with every start, so results of an older shell are ignored.
  int _generation = 0;

  /// Whether closing the terminal would stop a running command.
  bool get isBusy => _process?.isBusy ?? false;

  /// Starts the shell unless one was started before.
  Future<void> ensureStarted() async {
    if (_status == TerminalStatus.idle) await _start();
  }

  /// Stops the current shell, if any, and starts a new one.
  Future<void> restart() async {
    if (_disposed || _status == TerminalStatus.starting) return;
    _stop();
    // Leaves full-screen mode, colours and similar state of the old program.
    terminal.write('\x1bc');
    await _start();
  }

  void clear() {
    terminal.buffer.clear();
    terminal.buffer.setCursor(0, 0);
    // Ctrl+L: the shell draws its prompt again.
    if (!isBusy) _process?.write('\x0c');
  }

  Future<void> _start() async {
    final generation = ++_generation;
    _exitCode = null;
    _error = null;
    _setStatus(TerminalStatus.starting);
    final TerminalProcess process;
    try {
      process = await _launcher(
        TerminalLaunchSpec.shell(
          workingDirectory: workingDirectory,
          columns: terminal.viewWidth,
          rows: terminal.viewHeight,
        ),
      );
    } catch (e) {
      if (_disposed || generation != _generation) return;
      _error = '$e';
      _setStatus(TerminalStatus.failed);
      return;
    }
    if (_disposed || generation != _generation) {
      unawaited(process.close());
      return;
    }
    _process = process;
    // The pane may have been resized while the shell was starting.
    process.resize(terminal.viewWidth, terminal.viewHeight);
    _outputSub = const Utf8Decoder(
      allowMalformed: true,
    ).bind(process.output).listen(_onOutput);
    unawaited(
      process.exitCode.then((code) {
        if (_disposed || generation != _generation) return;
        _stop();
        _exitCode = code;
        _setStatus(TerminalStatus.exited);
        onCommandSettled?.call();
      }),
    );
    _setStatus(TerminalStatus.running);
  }

  void _onInput(String data) {
    final process = _process;
    if (process == null) return;
    process.write(data);
    if (data.contains('\r')) {
      _commandPending = true;
      _armSettleTimer();
    }
  }

  void _onOutput(String data) {
    terminal.write(data);
    if (_commandPending) _armSettleTimer();
  }

  void _armSettleTimer() {
    _settleTimer?.cancel();
    _settleTimer = Timer(settleDelay, () {
      // A silent command is still running: its prompt will re-arm the timer.
      if (_disposed || isBusy) return;
      if (onCommandSettled?.call() ?? true) {
        _commandPending = false;
      } else {
        _armSettleTimer();
      }
    });
  }

  void _stop() {
    _settleTimer?.cancel();
    _settleTimer = null;
    _commandPending = false;
    unawaited(_outputSub?.cancel());
    _outputSub = null;
    final process = _process;
    _process = null;
    if (process != null) unawaited(process.close());
  }

  void _setStatus(TerminalStatus value) {
    if (_disposed) return;
    _status = value;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _stop();
    selection.dispose();
    super.dispose();
  }
}
