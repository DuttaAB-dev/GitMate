import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smart_git_client/services/git_runner.dart';
import 'package:smart_git_client/services/git_service.dart';
import 'package:smart_git_client/services/preferences_service.dart';
import 'package:smart_git_client/services/terminal_session.dart';
import 'package:smart_git_client/state/git_controller.dart';
import 'package:smart_vcs_kit/smart_vcs_kit.dart';
import 'package:xterm2/xterm.dart';

import 'support/fake_terminal.dart';

class _RepoRunner extends GitRunner {
  @override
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
  }) async => CommandResult(
    commandLine: args.join(' '),
    exitCode: 0,
    stdout: args.contains('--show-toplevel') ? workingDirectory! : '',
    stderr: '',
    duration: Duration.zero,
  );
}

String _text(Terminal t) => t.mainBuffer.getText().trimRight();

void main() {
  test('serialized output shows the same text and colours again', () {
    final from = Terminal(maxLines: 1000)..resize(20, 5);
    from.write(
      'plain \x1b[1;31mred\x1b[0m \x1b[48;2;1;2;3mrgb\x1b[0m 日本 é\r\n'
      '${'x' * 45}\r\n'
      '\r\n'
      'last',
    );
    final saved = serializeTerminal(from.mainBuffer);
    final to = Terminal(maxLines: 1000)..resize(60, 5);
    to.write(saved);
    expect(
      _text(to).split('\n').map((l) => l.trimRight()),
      ['plain red rgb 日本 é', 'x' * 45, '', 'last'],
      reason: 'wrapped lines are joined again',
    );
    final a = from.mainBuffer.lines[0], b = to.mainBuffer.lines[0];
    expect(b.getAttributes(6) & CellAttr.bold, isNot(0));
    expect(b.getForeground(6) & CellColor.valueMask, 1);
    expect(b.getBackground(10), a.getBackground(10));
    expect(b.getForeground(0), a.getForeground(0));
  });

  test('only the end of long output is kept', () {
    final t = Terminal(maxLines: 1000);
    for (var i = 0; i < 100; i++) {
      t.write('line $i\r\n');
    }
    final lines = serializeTerminal(t.mainBuffer, maxLines: 10).split('\r\n');
    expect(lines.first, 'line 90');
    expect(lines.last, 'line 99');
    expect(
      serializeTerminal(t.mainBuffer, maxLength: 30).split('\r\n').last,
      'line 99',
    );
  });

  test('a restored session brings back the terminal and its folder', () async {
    final root = Directory.systemTemp.createTempSync('sgc_term_');
    addTearDown(() => root.deleteSync(recursive: true));
    final sub = Directory('${root.path}/sub')..createSync();

    Future<(GitController, FakeTerminals)> launch(String? session) async {
      SharedPreferences.setMockInitialValues({
        'smart_git_last_session': ?session,
      });
      final shells = FakeTerminals();
      final c = GitController(
        gitService: GitService(runner: _RepoRunner()),
        prefs: await PreferencesService.create(),
        terminalLauncher: shells.launch,
      );
      addTearDown(c.dispose);
      return (c, shells);
    }

    String save(GitController c) =>
        jsonEncode(c.buildSessionSnapshot()!.toJson());

    var (c, shells) = await launch(null);
    await c.openRepository(root.path);
    c.selectPane(DockPane.terminal);
    var terminal = c.terminalFor(c.activeTab!);
    await terminal.ensureStarted();
    shells.started.single.emit(utf8.encode(r'$ '));
    await pumpEventQueue();
    expect(
      save(c),
      isNot(contains('terminalOutput')),
      reason: 'an unused prompt is not worth restoring',
    );
    terminal.terminal.textInput('make\r');
    shells.started.single
      ..emit(utf8.encode('make\r\nbuilt 7 files\r\n\$ '))
      ..currentDirectory = sub.path;
    await pumpEventQueue();
    var session = save(c);

    // Restoring twice without using it must not change what is kept.
    for (var i = 0; i < 2; i++) {
      (c, shells) = await launch(session);
      await c.restoreSession();
      expect(c.terminalExpanded, isTrue);
      expect(save(c), contains('built 7 files'), reason: 'not opened yet');
      terminal = c.terminalFor(c.activeTab!);
      await terminal.ensureStarted();
      final shell = shells.started.single;
      expect(shell.spec.workingDirectory, sub.path);
      expect(shell.input.toString(), isEmpty, reason: 'nothing is run again');
      shell.emit(utf8.encode(r'$ '));
      await pumpEventQueue();
      final text = _text(terminal.terminal);
      expect(text, contains('built 7 files'));
      expect('Session restored'.allMatches(text), hasLength(1));
      session = save(c);
    }

    // The folder is gone: the shell starts in the repository.
    sub.deleteSync();
    (c, shells) = await launch(session);
    await c.restoreSession();
    terminal = c.terminalFor(c.activeTab!);
    await terminal.ensureStarted();
    expect(shells.started.single.spec.workingDirectory, root.path);

    // Cleared contents stay gone.
    terminal.clear();
    expect(save(c), isNot(contains('built 7 files')));
  });

  test('a real shell reports its folder', () async {
    final dir = Directory.systemTemp.createTempSync('sgc_cwd_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final process = await launchPty(
      TerminalLaunchSpec(
        executable: '/bin/sh',
        arguments: const [],
        workingDirectory: '/',
        environment: const {'PATH': '/usr/bin:/bin'},
        columns: 80,
        rows: 24,
      ),
    );
    addTearDown(process.close);
    process.output.listen((_) {});
    process.write('cd ${dir.path}\r');
    final target = dir.resolveSymbolicLinksSync();
    for (var i = 0; i < 100 && process.currentDirectory != target; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    expect(process.currentDirectory, target);
  }, skip: !Platform.isLinux);
}
