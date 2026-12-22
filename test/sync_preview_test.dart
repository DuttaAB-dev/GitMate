import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:smart_git_client/services/git_runner.dart';
import 'package:smart_git_client/services/git_service.dart';
import 'package:smart_git_client/services/git_service_advanced.dart';
import 'package:smart_git_client/ui/dialogs/sync_preview_dialog.dart';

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
  test('buildPushPreview & buildPullPreview detect commits, files, and conflicts',
      () async {
    final tmp = await Directory.systemTemp.createTemp('sync_preview_test_');
    addTearDown(() => tmp.delete(recursive: true));

    final bareDir = Directory(p.join(tmp.path, 'remote.git'));
    final repoA = Directory(p.join(tmp.path, 'repoA'));
    final repoB = Directory(p.join(tmp.path, 'repoB'));
    await bareDir.create(recursive: true);

    await _git(['init', '--bare', '-b', 'main'], workingDirectory: bareDir.path);
    await _git(['clone', bareDir.path, repoA.path], workingDirectory: tmp.path);
    await _git(['checkout', '-B', 'main'], workingDirectory: repoA.path);

    // Initial commit pushed from repoA.
    await File(p.join(repoA.path, 'shared.txt')).writeAsString('line 1\n');
    await _git(['add', 'shared.txt'], workingDirectory: repoA.path);
    await _git(['commit', '-m', 'initial commit'], workingDirectory: repoA.path);
    await _git(['push', '-u', 'origin', 'main'], workingDirectory: repoA.path);

    // Clone repoB and make a conflicting commit on shared.txt, push to remote.
    await _git(['clone', bareDir.path, repoB.path], workingDirectory: tmp.path);
    await File(p.join(repoB.path, 'shared.txt')).writeAsString('from B\n');
    await _git(['add', 'shared.txt'], workingDirectory: repoB.path);
    await _git(['commit', '-m', 'change from B'], workingDirectory: repoB.path);
    await _git(['push', 'origin', 'main'], workingDirectory: repoB.path);

    // Make a conflicting commit in repoA (not pushed yet).
    await File(p.join(repoA.path, 'shared.txt')).writeAsString('from A\n');
    await _git(['add', 'shared.txt'], workingDirectory: repoA.path);
    await _git(['commit', '-m', 'change from A'], workingDirectory: repoA.path);

    // Fetch in repoA so tracking ref sees repoB's commit.
    await _git(['fetch', 'origin'], workingDirectory: repoA.path);

    final service = GitService(runner: GitRunner());

    final pushPreview = await service.buildPushPreview(repoA.path);
    expect(pushPreview.localBranch, 'main');
    expect(pushPreview.remote, 'origin');
    expect(pushPreview.outgoingCommits.map((c) => c.subject), ['change from A']);
    expect(pushPreview.outgoingFiles.map((f) => f.path), ['shared.txt']);
    expect(pushPreview.hasRemoteAhead, isTrue);
    expect(
      pushPreview.remoteAheadCommits.map((c) => c.subject),
      ['change from B'],
    );

    final pullPreview = await service.buildPullPreview(
      repoA.path,
      pullMode: PullMode.ffOnly,
    );
    expect(pullPreview.incomingCommits.map((c) => c.subject), ['change from B']);
    expect(pullPreview.incomingFiles.map((f) => f.path), ['shared.txt']);
    expect(pullPreview.diverged, isTrue);
    expect(pullPreview.ffOnlyWillFail, isTrue);
    expect(pullPreview.predictedConflicts, contains('shared.txt'));
  });

  testWidgets('PullPreviewDialog renders commits, files, and conflict warning',
      (tester) async {
    const preview = PullPreview(
      localBranch: 'main',
      remote: 'origin',
      remoteBranch: 'main',
      pullMode: PullMode.ffOnly,
      incomingCommits: [
        SyncCommit(
          hash: 'abcdef123456',
          shortHash: 'abcdef1',
          author: 'Alice',
          subject: 'Fix conflict bug',
        ),
      ],
      incomingFiles: [SyncFileChange(status: 'M', path: 'lib/app.dart')],
      diverged: true,
      predictedConflicts: ['lib/app.dart'],
      overlappingLocalChanges: ['lib/app.dart'],
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (ctx) => Scaffold(
            body: TextButton(
              onPressed: () => showPullPreviewDialog(ctx, preview: preview),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();

    expect(find.text('Pull Preview'), findsOneWidget);
    expect(find.text('Fix conflict bug'), findsOneWidget);
    expect(find.text('lib/app.dart'), findsOneWidget);
    expect(find.textContaining('Predicted conflicts (1)'), findsOneWidget);
    expect(find.text('Stash & Pull'), findsOneWidget);
    expect(find.text("Don't ask again"), findsOneWidget);
  });
}
