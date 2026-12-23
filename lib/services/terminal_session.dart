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

  /// The shell's current directory, or null when it can't be told.
  String? get currentDirectory;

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
  String? get currentDirectory {
    if (_ended || !Platform.isLinux) return null;
    try {
      return Link('/proc/${_session.pid}/cwd').targetSync();
    } on FileSystemException {
      return null;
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

/// What a saved session keeps of a terminal. Programs that were running in it
/// are not part of it, and nothing is run again.
@immutable
class SavedTerminal {
  const SavedTerminal({required this.output, this.directory});

  /// The last lines of output, with escape sequences for their colours.
  final String output;

  /// Where the shell was; null for the repository root.
  final String? directory;
}

/// The last [maxLines] lines of [buffer], up to [maxLength] characters, as
/// text that shows them again (with colours) when written to a terminal.
@visibleForTesting
String serializeTerminal(
  Buffer buffer, {
  int maxLines = 500,
  int maxLength = 200000,
}) {
  final lines = <StringBuffer>[];
  for (var y = 0; y < buffer.lines.length; y++) {
    final line = buffer.lines[y];
    if (!line.isWrapped || lines.isEmpty) lines.add(StringBuffer());
    _serializeLine(line, lines.last);
  }
  while (lines.isNotEmpty && lines.last.isEmpty) {
    lines.removeLast();
  }
  final kept = <String>[];
  var length = 0;
  for (final line in lines.reversed.take(maxLines)) {
    length += line.length + 2;
    if (length > maxLength) break;
    kept.add(line.toString());
  }
  return kept.reversed.join('\r\n');
}

void _serializeLine(BufferLine line, StringBuffer out) {
  final end = line.getTrimmedLength();
  var style = '';
  for (var x = 0; x < end; x++) {
    // The second half of a wide character.
    if (x > 0 && line.getWidth(x - 1) == 2) continue;
    final next = _styleCodes(
      line.getForeground(x),
      line.getBackground(x),
      line.getAttributes(x),
    );
    if (next != style) {
      out.write('\x1b[0${next}m');
      style = next;
    }
    final char = line.getCodePoint(x);
    out.writeCharCode(char < 0x20 ? 0x20 : char);
    final combining = line.getCombiningCharacters(x);
    if (combining != null) out.write(combining);
  }
  if (style.isNotEmpty) out.write('\x1b[0m');
}

/// SGR parameters, each with a leading `;`.
String _styleCodes(int foreground, int background, int attributes) {
  String color(int value, int base) {
    final v = value & CellColor.valueMask;
    return switch (value & CellColor.typeMask) {
      CellColor.named || CellColor.palette => ';$base;5;$v',
      CellColor.rgb =>
        ';$base;2;${v >> 16 & 0xff};${v >> 8 & 0xff};${v & 0xff}',
      _ => '',
    };
  }

  return [
    for (final (flag, code) in const [
      (CellAttr.bold, 1),
      (CellAttr.faint, 2),
      (CellAttr.italic, 3),
      (CellAttr.underline, 4),
      (CellAttr.inverse, 7),
      (CellAttr.invisible, 8),
      (CellAttr.strikethrough, 9),
    ])
      if (attributes & flag != 0) ';$code',
    color(foreground, 38),
    color(background, 48),
  ].join();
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
    this._saved,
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

  /// What an earlier session left; shown above the new shell's output.
  final SavedTerminal? _saved;

  /// Whether the contents differ from [_saved] plus an unused prompt.
  bool _used = false;
  bool _disposed = false;

  /// Increases with every start, so results of an older shell are ignored.
  int _generation = 0;

  /// Whether closing the terminal would stop a running command.
  bool get isBusy => _process?.isBusy ?? false;

  /// Starts the shell unless one was started before.
  Future<void> ensureStarted() async {
    if (_status != TerminalStatus.idle) return;
    final saved = _saved;
    if (saved == null) return _start();
    terminal.write(
      '${saved.output}\r\n\x1b[0;2m── Session restored ──\x1b[0m\r\n',
    );
    await _start(directory: saved.directory);
  }

  /// What to keep for the next session, or null if the terminal was not used.
  SavedTerminal? save() {
    // Restoring again and again must not pile up unused prompts.
    if (!_used) return _saved;
    final output = serializeTerminal(terminal.mainBuffer);
    if (output.isEmpty) return null;
    return SavedTerminal(
      output: output,
      directory: _process?.currentDirectory,
    );
  }

  /// Stops the current shell, if any, and starts a new one.
  Future<void> restart() async {
    if (_disposed || _status == TerminalStatus.starting) return;
    _stop();
    _used = true;
    // Leaves full-screen mode, colours and similar state of the old program.
    terminal.write('\x1bc');
    await _start();
  }

  void clear() {
    _used = true;
    terminal.buffer.clear();
    terminal.buffer.setCursor(0, 0);
    // Ctrl+L: the shell draws its prompt again.
    if (!isBusy) _process?.write('\x0c');
  }

  Future<void> _start({String? directory}) async {
    final generation = ++_generation;
    _exitCode = null;
    _error = null;
    _setStatus(TerminalStatus.starting);
    final TerminalProcess process;
    try {
      process = await _launcher(
        TerminalLaunchSpec.shell(
          workingDirectory:
              directory != null && Directory(directory).existsSync()
              ? directory
              : workingDirectory,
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
      _used = true;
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
