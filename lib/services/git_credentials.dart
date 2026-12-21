import 'dart:io';

import 'package:path/path.dart' as p;

import 'git_runner.dart';

/// Manages askpass helper scripts, credential storage, and SSH host keys.
class GitCredentials {
  GitCredentials({required this.supportDir});

  final String supportDir;

  String get askPassScriptPath =>
      p.join(supportDir, Platform.isWindows ? 'askpass.cmd' : 'askpass.sh');

  String get silentAskPassScriptPath => p.join(
    supportDir,
    Platform.isWindows ? 'askpass_silent.cmd' : 'askpass_silent.sh',
  );

  /// Generates the interactive and silent askpass scripts once under [supportDir].
  Future<void> ensureScripts() async {
    await Directory(supportDir).create(recursive: true);

    final askPass = File(askPassScriptPath);
    if (Platform.isWindows) {
      await askPass.writeAsString('''@echo off
echo %~1 | findstr /I "Username" >nul
if %errorlevel%==0 (
  echo %SMART_GIT_USER%
) else (
  echo %SMART_GIT_PASS%
)
''');
    } else {
      await askPass.writeAsString('''#!/bin/sh
case "\$1" in
  *Username*|*username*) printf '%s\\n' "\$SMART_GIT_USER" ;;
  *) printf '%s\\n' "\$SMART_GIT_PASS" ;;
esac
''');
      await Process.run('chmod', ['+x', askPass.path]);
    }

    final silent = File(silentAskPassScriptPath);
    if (Platform.isWindows) {
      await silent.writeAsString('@echo off\r\nexit /b 1\r\n');
    } else {
      await silent.writeAsString('#!/bin/sh\nexit 1\n');
      await Process.run('chmod', ['+x', silent.path]);
    }
  }

  /// Environment variables for retrying a user-initiated command with credentials.
  Map<String, String> authEnv({
    required String username,
    required String password,
  }) => {
    'GIT_ASKPASS': askPassScriptPath,
    'SSH_ASKPASS': askPassScriptPath,
    'SSH_ASKPASS_REQUIRE': 'force',
    'SMART_GIT_USER': username,
    'SMART_GIT_PASS': password,
  };

  /// Environment variables for background calls (auto-fetch) that must never prompt.
  Map<String, String> get nonInteractiveEnv => {
    'GIT_ASKPASS': silentAskPassScriptPath,
    'SSH_ASKPASS': silentAskPassScriptPath,
    'GIT_SSH_COMMAND': 'ssh -o BatchMode=yes',
    'GIT_TERMINAL_PROMPT': '0',
  };

  /// Stores credentials via `git credential approve`.
  Future<void> approve(
    GitRunner runner, {
    required String protocol,
    required String host,
    required String username,
    required String password,
    String? workingDirectory,
  }) async {
    final payload = 'protocol=$protocol\nhost=$host\nusername=$username\npassword=$password\n\n';
    await runner.run(
      const ['credential', 'approve'],
      workingDirectory: workingDirectory,
      stdin: payload,
    );
  }

  /// Forgets saved credentials for [host] via `git credential reject`.
  Future<void> reject(
    GitRunner runner, {
    required String protocol,
    required String host,
    String? workingDirectory,
  }) async {
    final payload = 'protocol=$protocol\nhost=$host\n\n';
    await runner.run(
      const ['credential', 'reject'],
      workingDirectory: workingDirectory,
      stdin: payload,
    );
  }

  /// Queries SSH host keys for [host] using `ssh-keyscan`.
  Future<String?> scanHostKey(String host, {int? port}) async {
    final args = <String>[
      if (port != null) ...['-p', '$port'],
      '-t',
      'ed25519,rsa',
      host,
    ];
    final res = await Process.run('ssh-keyscan', args);
    if (res.exitCode != 0) return null;
    final out = (res.stdout as String).trim();
    return out.isEmpty ? null : out;
  }

  /// Appends [knownHostsLine] to `~/.ssh/known_hosts`.
  Future<void> trustHostKey(String knownHostsLine) async {
    final home = Platform.environment['HOME'] ?? Platform.environment['USERPROFILE'];
    if (home == null || home.isEmpty) return;
    final sshDir = Directory(p.join(home, '.ssh'));
    await sshDir.create(recursive: true);
    final file = File(p.join(sshDir.path, 'known_hosts'));
    final line = knownHostsLine.endsWith('\n')
        ? knownHostsLine
        : '$knownHostsLine\n';
    await file.writeAsString(line, mode: FileMode.append);
  }
}
