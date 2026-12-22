import 'dart:io';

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
           SystemCommandRunner(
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
