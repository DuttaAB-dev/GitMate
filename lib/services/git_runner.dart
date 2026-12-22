import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:smart_vcs_kit/smart_vcs_kit.dart';

import 'git_exception.dart';

/// Structured progress parsed from `git --progress` stderr lines.
class GitProgress {
  const GitProgress({
    required this.phase,
    this.percent,
    required this.rawLine,
  });

  final String phase;
  final int? percent;
  final String rawLine;

  static final RegExp _progressRegex = RegExp(
    r'^([A-Za-z][A-Za-z0-9 \-]+):\s+(\d{1,3})%',
  );

  static GitProgress? tryParse(String line) {
    final trimmed = line.trim();
    if (trimmed.isEmpty) return null;
    final match = _progressRegex.firstMatch(trimmed);
    if (match == null) return null;
    final phase = match.group(1)!.trim();
    final percent = int.tryParse(match.group(2)!);
    return GitProgress(
      phase: phase,
      percent: percent?.clamp(0, 100),
      rawLine: trimmed,
    );
  }
}

/// Runs `git` commands with deterministic, machine-readable config and env.
class GitRunner {
  GitRunner({
    CommandRunner? runner,
    this.customExecutablePath,
    this.askPassScriptPath,
    this.onCommandLogged,
  }) : _runner =
           runner ??
           _ProcessGroupCommandRunner(
             executableName: 'git',
             onCommandLogged: onCommandLogged,
           );

  final CommandRunner _runner;
  final void Function(CommandLogEntry entry)? onCommandLogged;

  /// Optional custom `git` executable path from Settings.
  String? customExecutablePath;

  /// Optional askpass script path used for `GIT_ASKPASS` / `SSH_ASKPASS`.
  String? askPassScriptPath;

  /// Extra `-c key=value` flags passed to conflict-producing commands
  /// (e.g. `merge.conflictStyle`, `rerere.enabled`).
  List<String> extraConfig = const [];

  /// Default SSH command used for remote ops when the user has not set
  /// `GIT_SSH_COMMAND`.
  static const String defaultSshCommand = 'ssh -o ConnectTimeout=20';

  /// Default SSH command used for background/non-interactive remote ops.
  static const String batchSshCommand =
      'ssh -o ConnectTimeout=20 -o BatchMode=yes';

  static const List<String> baseFlags = [
    '-c',
    'color.ui=false',
    '-c',
    'core.quotepath=off',
    '-c',
    'core.pager=cat',
    '-c',
    'i18n.logOutputEncoding=UTF-8',
    '--no-pager',
  ];

  static const List<String> diffFlags = [
    '--no-ext-diff',
    '--src-prefix=a/',
    '--dst-prefix=b/',
  ];

  /// Builds the environment map for a `git` subprocess call.
  Map<String, String> buildEnvironment({
    bool readOnly = false,
    String? editor,
    Map<String, String>? extra,
  }) => _buildEnv(readOnly: readOnly, editor: editor, extra: extra);

  /// Builds the environment map for a remote `git` subprocess call
  /// (`fetch`, `pull`, `push`, `clone`, `ls-remote`).
  ///
  /// Sets `GIT_SSH_COMMAND` to [defaultSshCommand] (or [batchSshCommand] when
  /// [batchMode] is true) unless the caller or process environment already
  /// specifies `GIT_SSH_COMMAND`.
  Map<String, String> buildEnvironmentForRemote({
    bool readOnly = false,
    bool batchMode = false,
    String? editor,
    Map<String, String>? extra,
  }) => _buildEnv(
    readOnly: readOnly,
    isRemote: true,
    batchMode: batchMode,
    editor: editor,
    extra: extra,
  );

  Map<String, String> _buildEnv({
    bool readOnly = false,
    bool isRemote = false,
    bool batchMode = false,
    String? editor,
    Map<String, String>? extra,
  }) {
    final hasCallerSshCmd =
        (extra != null && extra.containsKey('GIT_SSH_COMMAND')) ||
        (Platform.environment['GIT_SSH_COMMAND']?.isNotEmpty ?? false);
    final env = <String, String>{
      'GIT_TERMINAL_PROMPT': '0',
      'LC_ALL': 'C.UTF-8',
      'GIT_EDITOR': editor ?? 'true',
      if (readOnly) 'GIT_OPTIONAL_LOCKS': '0',
      if (isRemote && !hasCallerSshCmd)
        'GIT_SSH_COMMAND': batchMode ? batchSshCommand : defaultSshCommand,
      if (askPassScriptPath != null && askPassScriptPath!.isNotEmpty) ...{
        'GIT_ASKPASS': askPassScriptPath!,
        'SSH_ASKPASS': askPassScriptPath!,
        'SSH_ASKPASS_REQUIRE': 'force',
      },
      ...?extra,
    };
    return env;
  }

  /// Runs `git` with [args] and returns the raw [CommandResult].
  ///
  /// When [isDiff] is true, `--no-ext-diff --src-prefix=a/ --dst-prefix=b/`
  /// are inserted right after the subcommand (Wait: or right before args?
  /// In git, those are subcommand flags, so [diffSubcommand] inserts them
  /// right after the first element of [args]).
  Future<CommandResult> run(
    List<String> args, {
    String? workingDirectory,
    bool readOnly = false,
    bool isDiff = false,
    String? stdin,
    String? editor,
    Map<String, String>? environment,
    void Function(GitProgress progress)? onProgress,
    void Function(String line)? onStderrLine,
    CommandCancelToken? cancelToken,
    Duration? timeout,
    Set<int> allowedExitCodes = const {0},
  }) => _runImpl(
    args,
    workingDirectory: workingDirectory,
    readOnly: readOnly,
    isDiff: isDiff,
    stdin: stdin,
    editor: editor,
    environment: environment,
    onProgress: onProgress,
    onStderrLine: onStderrLine,
    cancelToken: cancelToken,
    timeout: timeout,
    allowedExitCodes: allowedExitCodes,
  );

  /// Runs a remote `git` command with safe `GIT_SSH_COMMAND` defaults.
  Future<CommandResult> runRemote(
    List<String> args, {
    String? workingDirectory,
    bool batchMode = false,
    bool conflictConfig = false,
    Map<String, String>? environment,
    void Function(GitProgress progress)? onProgress,
    CommandCancelToken? cancelToken,
    Duration? timeout,
    Set<int> allowedExitCodes = const {0},
  }) {
    final remoteEnv = buildEnvironmentForRemote(
      batchMode: batchMode,
      extra: environment,
    );
    return run(
      args,
      workingDirectory: workingDirectory,
      environment: remoteEnv,
      onProgress: onProgress,
      cancelToken: cancelToken,
      timeout: timeout,
      allowedExitCodes: allowedExitCodes,
    );
  }

  /// Runs a conflict-producing `git` command with [extraConfig] prepended.
  Future<CommandResult> runConflict(
    List<String> args, {
    String? workingDirectory,
    String? editor,
    Set<int> allowedExitCodes = const {0},
  }) => _runImpl(
    args,
    workingDirectory: workingDirectory,
    conflictConfig: true,
    editor: editor,
    allowedExitCodes: allowedExitCodes,
  );

  Future<CommandResult> _runImpl(
    List<String> args, {
    String? workingDirectory,
    bool readOnly = false,
    bool isDiff = false,
    bool isRemote = false,
    bool batchMode = false,
    bool conflictConfig = false,
    String? stdin,
    String? editor,
    Map<String, String>? environment,
    void Function(GitProgress progress)? onProgress,
    void Function(String line)? onStderrLine,
    CommandCancelToken? cancelToken,
    Duration? timeout,
    Set<int> allowedExitCodes = const {0},
  }) async {
    final effectiveArgs = <String>[
      ...baseFlags,
      if (conflictConfig && extraConfig.isNotEmpty) ...extraConfig,
      if (isDiff && args.isNotEmpty) ...[
        args.first,
        ...diffFlags,
        ...args.skip(1),
      ] else
        ...args,
    ];

    final env = _buildEnv(
      readOnly: readOnly,
      isRemote: isRemote,
      batchMode: batchMode,
      editor: editor,
      extra: environment,
    );

    final result = await _runner.run(
      effectiveArgs,
      workingDirectory: workingDirectory,
      environment: env,
      stdin: stdin,
      onStderrLine: (onProgress == null && onStderrLine == null)
          ? null
          : (line) {
              onStderrLine?.call(line);
              if (onProgress != null) {
                final parsed = GitProgress.tryParse(line);
                if (parsed != null) onProgress(parsed);
              }
            },
      cancelToken: cancelToken,
      timeout: timeout,
      executablePath: customExecutablePath,
    );

    if (result.cancelled || result.timedOut) {
      return result;
    }

    if (!allowedExitCodes.contains(result.exitCode)) {
      throw GitException.fromResult(
        stderr: result.stderr,
        stdout: result.stdout,
        exitCode: result.exitCode,
        commandLine: result.commandLine,
      );
    }

    return result;
  }

  /// Convenience wrapper for `git --version`.
  Future<CommandResult> version() => _runner.run(
    const ['--version'],
    executablePath: customExecutablePath,
  );
}

/// [CommandRunner] that starts `git` in its own process group (via `setsid` on
/// Linux/macOS) so that [CommandCancelToken.cancel] and timeouts kill the
/// entire process tree (including `ssh`, `git-remote-*`, and hook scripts) and
/// stop awaiting stdout/stderr pipes immediately.
class _ProcessGroupCommandRunner implements CommandRunner {
  _ProcessGroupCommandRunner({
    required this.executableName,
    this.onCommandLogged,
  });

  final String executableName;
  final void Function(CommandLogEntry entry)? onCommandLogged;
  final Set<String> redactArgValues = const {'--password'};

  final Map<String?, String> _resolved = {};

  static final Map<String, String> _baseEnvironment = {
    ...Platform.environment,
    'LC_ALL': 'C.UTF-8',
    'LANG': 'C.UTF-8',
  };

  static bool? _hasSetsidCache;
  static bool get _hasSetsid {
    if (_hasSetsidCache != null) return _hasSetsidCache!;
    if (Platform.isWindows) return _hasSetsidCache = false;
    try {
      final res = Process.runSync('which', const ['setsid']);
      _hasSetsidCache = res.exitCode == 0;
    } catch (_) {
      _hasSetsidCache = false;
    }
    return _hasSetsidCache!;
  }

  static void _killProcessTree(Process process, {required bool useGroup}) {
    final pid = process.pid;
    if (Platform.isWindows) {
      unawaited(
        Process.run('taskkill', ['/PID', '$pid', '/T', '/F']).catchError(
          (_) => ProcessResult(pid, -1, '', ''),
        ),
      );
      return;
    }
    if (useGroup) {
      try {
        Process.killPid(-pid, ProcessSignal.sigterm);
      } catch (_) {
        process.kill(ProcessSignal.sigterm);
      }
      Timer(const Duration(milliseconds: 250), () {
        try {
          Process.killPid(-pid, ProcessSignal.sigkill);
        } catch (_) {
          // Process group already exited.
        }
      });
    } else {
      process.kill(ProcessSignal.sigterm);
      Timer(const Duration(milliseconds: 250), () {
        try {
          process.kill(ProcessSignal.sigkill);
        } catch (_) {}
      });
    }
  }

  @override
  Future<CommandResult> run(
    List<String> args, {
    String? workingDirectory,
    Map<String, String>? environment,
    String? stdin,
    void Function(String line)? onStderrLine,
    CommandCancelToken? cancelToken,
    Duration? timeout,
    String? executablePath,
  }) async {
    var exe = _resolved[executablePath];
    if (exe == null) {
      exe = SystemCommandRunner.resolveExecutable(
        executableName: executableName,
        customPath: executablePath,
      );
      if (exe != executableName) _resolved[executablePath] = exe;
    }

    final displayCmd = SystemCommandRunner.redactCommand(
      exe,
      args,
      redactArgValues,
    );
    final mergedEnv = environment == null
        ? _baseEnvironment
        : {..._baseEnvironment, ...environment};

    if (cancelToken?.isCancelled ?? false) {
      final result = CommandResult(
        exitCode: -1,
        stdout: '',
        stderr: 'Cancelled',
        commandLine: displayCmd,
        duration: Duration.zero,
        cancelled: true,
      );
      onCommandLogged?.call(
        CommandLogEntry(
          timestamp: DateTime.now(),
          commandLine: displayCmd,
          exitCode: -1,
          stdout: '',
          stderr: 'Cancelled',
          duration: Duration.zero,
          workingDirectory: workingDirectory,
        ),
      );
      return result;
    }

    final useSetsid = _hasSetsid;
    final sw = Stopwatch()..start();
    final process = await Process.start(
      useSetsid ? 'setsid' : exe,
      useSetsid ? <String>[exe, ...args] : args,
      workingDirectory: workingDirectory,
      environment: mergedEnv,
    );

    final stdoutBuf = BytesBuilder(copy: false);
    final stderrBuf = BytesBuilder(copy: false);
    final stderrPending = StringBuffer();

    final stdoutDone = Completer<void>();
    final stderrDone = Completer<void>();

    late final StreamSubscription<List<int>> stdoutSub;
    late final StreamSubscription<List<int>> stderrSub;

    stdoutSub = process.stdout.listen(
      stdoutBuf.add,
      onDone: () {
        if (!stdoutDone.isCompleted) stdoutDone.complete();
      },
      onError: (_) {
        if (!stdoutDone.isCompleted) stdoutDone.complete();
      },
      cancelOnError: true,
    );

    stderrSub = process.stderr.listen(
      (chunk) {
        stderrBuf.add(chunk);
        if (onStderrLine != null) {
          final text = utf8.decode(chunk, allowMalformed: true);
          for (int i = 0; i < text.length; i++) {
            final ch = text[i];
            if (ch == '\r' || ch == '\n') {
              if (stderrPending.isNotEmpty) {
                onStderrLine(stderrPending.toString());
                stderrPending.clear();
              }
            } else {
              stderrPending.write(ch);
            }
          }
        }
      },
      onDone: () {
        if (onStderrLine != null && stderrPending.isNotEmpty) {
          onStderrLine(stderrPending.toString());
          stderrPending.clear();
        }
        if (!stderrDone.isCompleted) stderrDone.complete();
      },
      onError: (_) {
        if (!stderrDone.isCompleted) stderrDone.complete();
      },
      cancelOnError: true,
    );

    var cancelled = false;
    var timedOut = false;
    final aborted = Completer<void>();

    void abort({required bool isCancel}) {
      if (aborted.isCompleted) return;
      if (isCancel) {
        cancelled = true;
      } else {
        timedOut = true;
      }
      _killProcessTree(process, useGroup: useSetsid);
      unawaited(stdoutSub.cancel());
      unawaited(stderrSub.cancel());
      if (!stdoutDone.isCompleted) stdoutDone.complete();
      if (!stderrDone.isCompleted) stderrDone.complete();
      aborted.complete();
    }

    void onCancel() => abort(isCancel: true);

    cancelToken?.addListener(onCancel);
    Timer? timer;
    if (timeout != null) {
      timer = Timer(timeout, () => abort(isCancel: false));
    }

    if (stdin != null) {
      try {
        process.stdin.add(utf8.encode(stdin));
        await process.stdin.close();
      } on IOException {
        // Process may exit early before reading all stdin.
      }
    } else {
      unawaited(process.stdin.close().catchError((_) {}));
    }

    final int exitCode = await Future.any<int>([
      process.exitCode,
      aborted.future.then((_) => -1),
    ]);

    if (!aborted.isCompleted) {
      await Future.wait([stdoutDone.future, stderrDone.future]);
    }

    timer?.cancel();
    cancelToken?.removeListener(onCancel);
    sw.stop();

    final stdoutStr = utf8.decode(stdoutBuf.takeBytes(), allowMalformed: true);
    final stderrStr = cancelled
        ? 'Cancelled'
        : timedOut
        ? 'Timed out'
        : utf8.decode(stderrBuf.takeBytes(), allowMalformed: true);

    onCommandLogged?.call(
      CommandLogEntry(
        timestamp: DateTime.now(),
        commandLine: displayCmd,
        exitCode: exitCode,
        stdout: stdoutStr,
        stderr: stderrStr,
        duration: sw.elapsed,
        workingDirectory: workingDirectory,
      ),
    );

    return CommandResult(
      exitCode: exitCode,
      stdout: stdoutStr,
      stderr: stderrStr,
      commandLine: displayCmd,
      duration: sw.elapsed,
      cancelled: cancelled,
      timedOut: timedOut,
    );
  }
}
