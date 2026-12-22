import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:smart_git_client/services/terminal_session.dart';

import 'support/fake_terminal.dart';

Future<void> _until(bool Function() done, {String? reason}) async {
  final deadline = DateTime.now().add(const Duration(seconds: 15));
  while (!done()) {
    if (DateTime.now().isAfter(deadline)) fail('Timed out: $reason');
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
}

void main() {
  group('real shell', () {
    late Directory dir;
    setUp(() {
      dir = Directory(
        Directory.systemTemp
            .createTempSync('term é space')
            .resolveSymbolicLinksSync(),
      );
    });
    tearDown(() => dir.deleteSync(recursive: true));

    test('opens in the repository root, runs a command and exits', () async {
      var settled = 0;
      final t = RepoTerminal(
        workingDirectory: dir.path,
        onCommandSettled: () {
          settled++;
          return true;
        },
      );
      addTearDown(t.dispose);
      await t.ensureStarted();
      expect(t.status, TerminalStatus.running, reason: t.error);

      // A relative path proves the working directory on every platform.
      t.terminal.textInput('echo ok > marker.txt');
      t.terminal.textInput('\r');
      final marker = File('${dir.path}/marker.txt');
      await _until(marker.existsSync, reason: 'marker.txt in the repo root');
      await _until(() => settled > 0, reason: 'command settled');

      t.terminal.textInput('exit 3');
      t.terminal.textInput('\r');
      await _until(
        () => t.status == TerminalStatus.exited,
        reason: 'shell exit',
      );
      expect(t.exitCode, 3);

      await t.restart();
      expect(t.status, TerminalStatus.running, reason: t.error);
    });

    test('knows when a command is running', () async {
      final t = RepoTerminal(workingDirectory: dir.path);
      addTearDown(t.dispose);
      await t.ensureStarted();
      await _until(() => !t.isBusy, reason: 'idle prompt');
      t.terminal.textInput('sleep 30\r');
      await _until(() => t.isBusy, reason: 'sleep running');
      t.terminal.textInput('\x03');
      await _until(() => !t.isBusy, reason: 'Ctrl+C stopped it');
    }, skip: Platform.isWindows ? 'Unix commands' : false);

    test('a missing directory is reported, not thrown', () async {
      final t = RepoTerminal(workingDirectory: '${dir.path}/gone');
      addTearDown(t.dispose);
      await t.ensureStarted();
      expect(t.status, TerminalStatus.failed);
      expect(t.error, isNotEmpty);
    });
  });

  group('environment', () {
    test('drops AppImage entries and keeps the user\'s', () {
      final env = terminalEnvironment({
        'APPDIR': '/tmp/.mount_x',
        'APPIMAGE': '/home/u/app.AppImage',
        'LD_LIBRARY_PATH': '/tmp/.mount_x/usr/bin/lib',
        'PATH': '/tmp/.mount_x/usr/bin:/usr/bin:/bin',
        'XDG_DATA_DIRS': '/tmp/.mount_x/usr/share:/usr/share',
        'HOME': '/home/u',
      }, executablePath: '/tmp/.mount_x/usr/bin/smart_git_client');
      expect(env, isNot(contains('LD_LIBRARY_PATH')));
      expect(env, isNot(contains('APPDIR')));
      expect(env, isNot(contains('APPIMAGE')));
      expect(env['PATH'], '/usr/bin:/bin');
      expect(env['XDG_DATA_DIRS'], '/usr/share');
      expect(env['HOME'], '/home/u');
      expect(env['TERM'], 'xterm-256color');
    });

    test('an extracted AppImage without APPDIR is recognised', () {
      final env = terminalEnvironment({
        'LD_LIBRARY_PATH': '/x/squashfs-root/usr/bin/lib:/opt/lib',
      }, executablePath: '/x/squashfs-root/usr/bin/smart_git_client');
      expect(env['LD_LIBRARY_PATH'], '/opt/lib');
    });

    test('a normal install is left alone', () {
      final env = terminalEnvironment({
        'LD_LIBRARY_PATH': '/opt/lib',
        'PATH': '/usr/bin:/bin',
      }, executablePath: '/usr/bin/smart_git_client');
      expect(env['LD_LIBRARY_PATH'], '/opt/lib');
      expect(env['PATH'], '/usr/bin:/bin');
    });
  });

  group('session', () {
    test('starts once and decodes characters split across chunks', () async {
      final fakes = FakeTerminals();
      final t = RepoTerminal(workingDirectory: '/r', launcher: fakes.launch);
      addTearDown(t.dispose);
      await t.ensureStarted();
      await t.ensureStarted();
      expect(fakes.started, hasLength(1));
      expect(fakes.started.single.spec.workingDirectory, '/r');
      final bytes = utf8.encode('é');
      fakes.started.single.emit([bytes[0]]);
      fakes.started.single.emit([bytes[1]]);
      await pumpEventQueue();
      expect(t.terminal.buffer.lines[0].toString(), contains('é'));
    });

    test('closed while starting: the late shell is closed too', () async {
      final gate = Completer<void>();
      final fakes = FakeTerminals(gate: gate.future);
      final t = RepoTerminal(workingDirectory: '/r', launcher: fakes.launch);
      final starting = t.ensureStarted();
      t.dispose();
      gate.complete();
      await starting;
      expect(fakes.started.single.closed, isTrue);
    });

    test('settles only after the command is done, and retries', () async {
      final fakes = FakeTerminals();
      var calls = 0;
      final t = RepoTerminal(
        workingDirectory: '/r',
        launcher: fakes.launch,
        settleDelay: const Duration(milliseconds: 10),
        onCommandSettled: () => ++calls > 1,
      );
      addTearDown(t.dispose);
      await t.ensureStarted();
      final shell = fakes.started.single;
      shell.emit(utf8.encode(r'$ '));
      await Future<void>.delayed(const Duration(milliseconds: 40));
      expect(calls, 0, reason: 'a prompt alone is not a command');

      shell.busy = true;
      t.terminal.textInput('\r');
      await Future<void>.delayed(const Duration(milliseconds: 40));
      expect(calls, 0, reason: 'still running');

      shell.busy = false;
      shell.emit(utf8.encode(r'$ '));
      await Future<void>.delayed(const Duration(milliseconds: 80));
      expect(calls, 2, reason: 'refused once, accepted on retry');
    });
  });
}
