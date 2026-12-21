import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:smart_vcs_kit/smart_vcs_kit.dart';

import 'hosting_provider.dart';

/// Wraps a kit [CommandRunner] with non-interactive environment defaults for
/// hosting CLIs (`gh`, `glab`).
class HostingRunner {
  HostingRunner({
    required this.executableName,
    CommandRunner? runner,
    this.customExecutablePath,
    this.onCommandLogged,
  }) : _runner =
           runner ??
           SystemCommandRunner(
             executableName: executableName,
             onCommandLogged: onCommandLogged,
           );

  final String executableName;
  final CommandRunner _runner;
  final void Function(CommandLogEntry entry)? onCommandLogged;
  String? customExecutablePath;

  static const Map<String, String> defaultEnv = {
    'GH_PROMPT_DISABLED': '1',
    'GH_NO_UPDATE_NOTIFIER': '1',
    'NO_COLOR': '1',
    'GLAB_NO_PROMPT': '1',
    'CLICOLOR': '0',
  };

  Future<CommandResult> run(
    List<String> args, {
    String? workingDirectory,
    String? stdin,
    Map<String, String>? environment,
    Set<int> allowedExitCodes = const {0},
    CommandCancelToken? cancelToken,
    Duration? timeout,
  }) async {
    final env = <String, String>{...defaultEnv, ...?environment};
    try {
      final res = await _runner.run(
        args,
        workingDirectory: workingDirectory,
        environment: env,
        stdin: stdin,
        cancelToken: cancelToken,
        timeout: timeout,
        executablePath: customExecutablePath,
      );
      if (!allowedExitCodes.contains(res.exitCode)) {
        throw classifyError(res.stderr, res.stdout, res.exitCode);
      }
      return res;
    } on ProcessException catch (e) {
      throw HostingException(
        message: '$executableName CLI is not installed or not executable: ${e.message}',
        isCliMissing: true,
      );
    }
  }

  HostingException classifyError(String stderr, String stdout, int exitCode) {
    final lower = '$stderr\n$stdout'.toLowerCase();
    final offline = lower.contains('could not resolve host') ||
        lower.contains('connection refused') ||
        lower.contains('network is unreachable') ||
        lower.contains('no route to host') ||
        lower.contains('timed out') ||
        lower.contains('error connecting to');
    final auth = !offline &&
        (lower.contains('not logged in') ||
            lower.contains('authentication') ||
            lower.contains('401') ||
            lower.contains('403') ||
            lower.contains('bad credentials') ||
            lower.contains('gh auth login') ||
            lower.contains('glab auth login'));
    final msg = stderr.trim().isNotEmpty
        ? stderr.trim()
        : (stdout.trim().isNotEmpty
              ? stdout.trim()
              : '$executableName exited with code $exitCode.');
    return HostingException(
      message: offline ? 'Remote unreachable.\n$msg' : msg,
      stderr: stderr,
      exitCode: exitCode,
      isOffline: offline,
      isAuthError: auth,
    );
  }

  /// Starts an interactive process (used for `gh auth login --web`).
  Future<LoginSession> startWebLogin(List<String> args) async {
    final exe = (customExecutablePath != null &&
            customExecutablePath!.trim().isNotEmpty)
        ? customExecutablePath!.trim()
        : executableName;
    final proc = await Process.start(exe, args, environment: defaultEnv);

    final codeCompleter = Completer<String?>();
    final urlCompleter = Completer<Uri?>();
    final codeRe = RegExp(r'one-time code:\s*([A-Z0-9]{4}-[A-Z0-9]{4})', caseSensitive: false);
    final urlRe = RegExp(r'(https://\S+)');

    void inspect(String line) {
      if (!codeCompleter.isCompleted) {
        final cm = codeRe.firstMatch(line);
        if (cm != null) codeCompleter.complete(cm.group(1));
      }
      if (!urlCompleter.isCompleted) {
        final um = urlRe.firstMatch(line);
        if (um != null) {
          final parsed = Uri.tryParse(um.group(1)!);
          if (parsed != null) urlCompleter.complete(parsed);
        }
      }
    }

    final stderrBuf = StringBuffer();
    proc.stdout
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen(inspect);
    proc.stderr
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen((l) {
          stderrBuf.writeln(l);
          inspect(l);
        });

    // Press Enter immediately so `gh auth login --web` proceeds to open/print.
    proc.stdin.writeln();
    await proc.stdin.flush();

    final done = proc.exitCode.then((code) {
      if (!codeCompleter.isCompleted) codeCompleter.complete(null);
      if (!urlCompleter.isCompleted) urlCompleter.complete(null);
      if (code != 0) {
        throw classifyError(stderrBuf.toString(), '', code);
      }
    });

    return LoginSession(
      oneTimeCode: codeCompleter.future,
      verificationUrl: urlCompleter.future,
      done: done,
      cancel: () async {
        proc.kill();
      },
    );
  }
}
