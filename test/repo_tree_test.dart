import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:smart_git_client/models/git_models.dart';
import 'package:smart_git_client/services/git_service.dart';
import 'package:smart_git_client/state/git_controller.dart';
import 'package:smart_git_client/state/repo_tree.dart';

Future<void> _git(String cwd, List<String> args) async {
  final res = await Process.run(
    'git',
    args,
    workingDirectory: cwd,
    environment: {
      ...Platform.environment,
      'GIT_CONFIG_GLOBAL': '/dev/null',
      'GIT_CONFIG_NOSYSTEM': '1',
    },
  );
  expect(
    res.exitCode,
    0,
    reason: 'git ${args.join(' ')} failed: ${res.stderr}',
  );
}

void main() {
  test('directoryTree includes unchanged tracked folders with zero count',
      () async {
    final tmp = await Directory.systemTemp.createTemp('smart_git_tree_');
    addTearDown(() async {
      if (tmp.existsSync()) {
        await tmp.delete(recursive: true);
      }
    });

    final repoDir = tmp.path;
    await _git(repoDir, ['init', '-b', 'main']);
    await Directory(p.join(repoDir, 'docs')).create(recursive: true);
    await Directory(p.join(repoDir, 'lib')).create(recursive: true);
    await File(p.join(repoDir, 'docs', 'guide.md')).writeAsString('hello\n');
    await File(p.join(repoDir, 'lib', 'main.dart')).writeAsString('void main() {}\n');
    await _git(repoDir, ['add', '.']);
    await _git(repoDir, [
      '-c',
      'user.name=Test',
      '-c',
      'user.email=t@e.st',
      'commit',
      '-m',
      'initial',
    ]);

    // Modify lib/main.dart while leaving docs/ unchanged.
    await File(p.join(repoDir, 'lib', 'main.dart'))
        .writeAsString('void main() { print(1); }\n');

    final service = GitService();
    final trackedDirs = await service.trackedDirectories(repoDir);
    expect(trackedDirs, containsAll(['docs', 'lib']));

    final controller = GitController(gitService: service);
    addTearDown(controller.dispose);
    final tab = RepoTabState(repoRoot: repoDir);
    await controller.refreshTab(tab);

    final tree = tab.directoryTree;
    RepoTreeNode? findChild(String name) {
      for (final c in tree.children) {
        if (c.name == name) return c;
      }
      return null;
    }

    final docsNode = findChild('docs');
    final libNode = findChild('lib');
    expect(docsNode, isNotNull);
    expect(libNode, isNotNull);
    expect(docsNode!.dirtyCount, 0);
    expect(docsNode.conflictCount, 0);
    expect(docsNode.hasChanges, isFalse);
    expect(libNode!.dirtyCount, 1);

    // Selecting the unchanged folder shows no files under Changes filter.
    tab.filter = GitStatusFilter.changes;
    tab.selectedDirPath = 'docs';
    expect(tab.filteredFiles, isEmpty);
  });
}
