import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:smart_git_client/services/git_runner.dart';
import 'package:smart_vcs_kit/smart_vcs_kit.dart';

Future<void> _git(
  List<String> args, {
  required String workingDirectory,
}) async {
  final res = await Process.run(
    'git',
    ['-c', 'user.name=Test', '-c', 'user.email=t@e.st', ...args],
    workingDirectory: workingDirectory,
    environment: const {
      'GIT_CONFIG_GLOBAL': '/dev/null',
      'GIT_CONFIG_NOSYSTEM': '1',
    },
  );
  if (res.exitCode != 0) {
    throw StateError('git $args failed (${res.exitCode}): ${res.stderr}');
  }
}

void main() {
  test('cancelling a slow git push kills process group within 5s', () async {
    final tmp = await Directory.systemTemp.createTemp('git_cancel_test_');
    addTearDown(() => tmp.delete(recursive: true));

    final bareDir = Directory(p.join(tmp.path, 'remote.git'));
    final workDir = Directory(p.join(tmp.path, 'work'));
    await bareDir.create(recursive: true);
    await workDir.create(recursive: true);

    await _git(['init', '--bare', '-b', 'main'], workingDirectory: bareDir.path);
    await _git(['init', '-b', 'main'], workingDirectory: workDir.path);
    await _git(
      ['remote', 'add', 'origin', bareDir.path],
      workingDirectory: workDir.path,
    );

    final file = File(p.join(workDir.path, 'hello.txt'));
    await file.writeAsString('initial\n');
    await _git(['add', 'hello.txt'], workingDirectory: workDir.path);
    await _git(['commit', '-m', 'init'], workingDirectory: workDir.path);

    // Install a slow pre-receive hook that sleeps 30s.
    final hook = File(p.join(bareDir.path, 'hooks', 'pre-receive'));
    await hook.writeAsString('#!/bin/sh\nsleep 30\nexit 0\n');
    await Process.run('chmod', ['+x', hook.path]);

    final runner = GitRunner();
    final cancelToken = CommandCancelToken();

    final sw = Stopwatch()..start();
    final pushFuture = runner.runRemote(
      const ['push', '-u', 'origin', 'main'],
      workingDirectory: workDir.path,
      cancelToken: cancelToken,
    );

    await Future<void>.delayed(const Duration(milliseconds: 300));
    cancelToken.cancel();

    final result = await pushFuture.timeout(const Duration(seconds: 5));
    sw.stop();

    expect(result.cancelled, isTrue);
    expect(sw.elapsed, lessThan(const Duration(seconds: 5)));
  });
}
