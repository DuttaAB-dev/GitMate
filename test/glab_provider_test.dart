import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:smart_git_client/hosting/gitlab/glab_provider.dart';
import 'package:smart_git_client/hosting/hosting_provider.dart';
import 'package:smart_git_client/hosting/provider_registry.dart';
import 'package:smart_git_client/hosting/remote_url.dart';
import 'package:smart_vcs_kit/smart_vcs_kit.dart';

class _RecordedCall {
  const _RecordedCall(
    this.args, {
    this.stdin,
    this.workingDirectory,
    this.environment,
  });
  final List<String> args;
  final String? stdin;
  final String? workingDirectory;
  final Map<String, String>? environment;
}

class _FakeCommandRunner extends CommandRunner {
  _FakeCommandRunner(this.handler);

  final CommandResult Function(
    List<String> args, {
    String? stdin,
    String? workingDirectory,
    Map<String, String>? environment,
  })
  handler;
  final List<_RecordedCall> calls = [];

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
    calls.add(
      _RecordedCall(
        args,
        stdin: stdin,
        workingDirectory: workingDirectory,
        environment: environment,
      ),
    );
    return handler(
      args,
      stdin: stdin,
      workingDirectory: workingDirectory,
      environment: environment,
    );
  }
}

void main() {
  final subgroupRepo = RemoteUrl.tryParse(
    'https://gitlab.com/acme/platform/mobile/smart-git.git',
  )!.toRepoRef();
  final selfManagedRepo = RemoteUrl.tryParse(
    'git@git.internal.example:group/sub/service.git',
  )!.toRepoRef();

  test('registry matches gitlab.com, subgroups, and self-managed hosts', () {
    final registry = ProviderRegistry();
    final glab = GlabProvider(selfManagedHosts: ['git.internal.example']);
    registry.register(glab);

    expect(
      registry
          .providerFor(RemoteUrl.tryParse('https://gitlab.com/a/b/c.git'))
          ?.id,
      'gitlab',
    );
    expect(
      registry
          .providerFor(
            RemoteUrl.tryParse('git@git.internal.example:team/sub/x.git'),
          )
          ?.id,
      'gitlab',
    );
    expect(
      registry.providerFor(RemoteUrl.tryParse('https://github.com/a/b.git')),
      isNull,
    );
    expect(glab.displayName, 'GitLab');
    expect(glab.capabilities.changeRequestNoun, 'Merge Request');
    expect(glab.capabilities.changeRequestShortNoun, 'MR');
    expect(subgroupRepo.fullName, 'acme/platform/mobile/smart-git');
    expect(subgroupRepo.owner, 'acme/platform/mobile');
    expect(subgroupRepo.name, 'smart-git');
  });

  test('GlabProvider parses CLI version, auth, repos, MRs, detail, diff, pipelines, issues', () async {
    final fake = _FakeCommandRunner((
      args, {
      stdin,
      workingDirectory,
      environment,
    }) {
      CommandResult ok(String stdout, {int exitCode = 0, String stderr = ''}) =>
          CommandResult(
            commandLine: 'glab ${args.join(' ')}',
            stdout: stdout,
            stderr: stderr,
            exitCode: exitCode,
            duration: Duration.zero,
          );

      if (args.contains('--version')) {
        return ok('glab version 1.50.0 (2026-10-01)\n');
      }
      if (args.take(2).join(' ') == 'auth status') {
        return ok(
          '',
          stderr: 'gitlab.com\n  ✓ Logged in to gitlab.com as alice (keyring)\n',
        );
      }
      if (args.first == 'api') {
        final path = args[1];
        if (path.startsWith('projects?membership=true')) {
          return ok(
            jsonEncode([
              {
                'name': 'smart-git',
                'path_with_namespace': 'acme/platform/mobile/smart-git',
                'http_url_to_repo':
                    'https://gitlab.com/acme/platform/mobile/smart-git.git',
                'ssh_url_to_repo':
                    'git@gitlab.com:acme/platform/mobile/smart-git.git',
                'description': 'Smart Git Client',
                'visibility': 'private',
                'last_activity_at': '2026-12-01T10:00:00Z',
              },
              {
                'name': 'other',
                'path_with_namespace': 'other/repo',
                'http_url_to_repo': 'https://gitlab.com/other/repo.git',
                'visibility': 'public',
              },
            ]),
          );
        }
        if (path.contains('/merge_requests?')) {
          return ok(
            jsonEncode([
              {
                'iid': 17,
                'title': 'Support subgroup MRs',
                'author': {'username': 'alice'},
                'source_branch': 'feat/subgroups',
                'target_branch': 'main',
                'state': 'opened',
                'draft': true,
                'web_url':
                    'https://gitlab.com/acme/platform/mobile/smart-git/-/merge_requests/17',
                'updated_at': '2026-12-10T12:00:00Z',
                'detailed_merge_status': 'mergeable',
              },
            ]),
          );
        }
        if (path.endsWith('/merge_requests/17/changes')) {
          return ok(
            jsonEncode({
              'changes': [
                {
                  'old_path': 'lib/stage.dart',
                  'new_path': 'lib/stage.dart',
                  'new_file': false,
                  'deleted_file': false,
                  'diff': '@@ -1,2 +1,2 @@\n-old\n+new\n context\n',
                },
              ],
            }),
          );
        }
        if (path.endsWith('/merge_requests/17')) {
          return ok(
            jsonEncode({
              'iid': 17,
              'title': 'Support subgroup MRs',
              'description': 'Handles nested namespaces.',
              'author': {'username': 'alice'},
              'source_branch': 'feat/subgroups',
              'target_branch': 'main',
              'state': 'opened',
              'draft': true,
              'merge_status': 'can_be_merged',
              'web_url':
                  'https://gitlab.com/acme/platform/mobile/smart-git/-/merge_requests/17',
              'head_pipeline': {
                'status': 'success',
                'web_url':
                    'https://gitlab.com/acme/platform/mobile/smart-git/-/pipelines/99',
              },
            }),
          );
        }
        if (path.contains('/pipelines?ref=')) {
          return ok(
            jsonEncode([
              {
                'id': 99,
                'status': 'failed',
                'web_url':
                    'https://gitlab.com/acme/platform/mobile/smart-git/-/pipelines/99',
              },
            ]),
          );
        }
        if (path.endsWith('/pipelines/99/jobs')) {
          return ok(
            jsonEncode([
              {
                'name': 'analyze',
                'status': 'success',
                'web_url':
                    'https://gitlab.com/acme/platform/mobile/smart-git/-/jobs/1',
              },
              {
                'name': 'test',
                'status': 'failed',
                'web_url':
                    'https://gitlab.com/acme/platform/mobile/smart-git/-/jobs/2',
              },
            ]),
          );
        }
        if (path.contains('/issues?')) {
          return ok(
            jsonEncode([
              {
                'iid': 5,
                'title': 'Add GitLab docs',
                'state': 'opened',
                'author': {'username': 'bob'},
                'labels': ['docs', 'hosting'],
                'web_url':
                    'https://gitlab.com/acme/platform/mobile/smart-git/-/issues/5',
              },
            ]),
          );
        }
      }
      if (args.take(2).join(' ') == 'mr create') {
        return ok(
          'https://gitlab.com/acme/platform/mobile/smart-git/-/merge_requests/18\n',
        );
      }
      return ok('');
    });

    final glab = GlabProvider(
      commandRunner: fake,
      selfManagedHosts: ['git.internal.example'],
    );

    final cli = await glab.checkCli();
    expect(cli.installed, isTrue);
    expect(cli.version, contains('1.50.0'));

    final auth = await glab.authStatus('gitlab.com');
    expect(auth.authenticated, isTrue);
    expect(auth.username, 'alice');

    final repos = await glab.listRepos(owner: 'acme', limit: 50);
    expect(repos, hasLength(1));
    expect(repos.single.fullName, 'acme/platform/mobile/smart-git');
    expect(repos.single.isPrivate, isTrue);

    final mrs = await glab.listChangeRequests(subgroupRepo, state: CrState.open);
    expect(mrs.single.number, 17);
    expect(mrs.single.author, 'alice');
    expect(mrs.single.isDraft, isTrue);
    expect(mrs.single.state, 'open');

    final mrListCall = fake.calls.firstWhere(
      (c) => c.args.first == 'api' && c.args[1].contains('/merge_requests?'),
    );
    expect(
      mrListCall.args[1],
      contains('projects/acme%2Fplatform%2Fmobile%2Fsmart-git/merge_requests'),
    );

    final detail = await glab.getChangeRequest(subgroupRepo, 17);
    expect(detail.files, ['lib/stage.dart']);
    expect(detail.checks.single.state, CiCheckState.pass);

    final diff = await glab.changeRequestDiff(subgroupRepo, 17);
    final parsed = UnifiedDiffParser.parse(diff);
    expect(parsed, hasLength(1));

    final created = await glab.createChangeRequest(
      subgroupRepo,
      const CreateCrRequest(
        baseBranch: 'main',
        headBranch: 'feat/new',
        title: 'My MR',
        body: 'Body text',
        draft: true,
      ),
    );
    expect(created.number, 18);
    expect(created.isDraft, isTrue);

    await glab.checkoutChangeRequest('/tmp/repo', 17);
    await glab.mergeChangeRequest(
      selfManagedRepo,
      17,
      MergeMethod.squash,
      deleteBranch: true,
    );
    final mergeCall = fake.calls.firstWhere(
      (c) => c.args.take(2).join(' ') == 'mr merge',
    );
    expect(mergeCall.args, containsAll(['--yes', '--squash', '--remove-source-branch']));
    expect(mergeCall.environment?['GITLAB_HOST'], 'git.internal.example');

    await glab.review(subgroupRepo, 17, ReviewAction.approve, body: 'LGTM');
    final approveCall = fake.calls.firstWhere(
      (c) => c.args.take(2).join(' ') == 'mr approve',
    );
    expect(approveCall.args, contains('17'));
    final noteCall = fake.calls.firstWhere(
      (c) => c.args.take(2).join(' ') == 'mr note',
    );
    expect(noteCall.args, containsAll(['-m', 'LGTM']));

    final refChecks = await glab.checksForRef(subgroupRepo, 'main');
    expect(refChecks, hasLength(2));
    expect(summarizeCiChecks(refChecks), CiCheckState.fail);

    final issues = await glab.listIssues(subgroupRepo);
    expect(issues.single.labels, ['docs', 'hosting']);
    expect(issues.single.number, 5);

    expect(
      glab.webUrl(subgroupRepo, commit: 'deadbeef').toString(),
      'https://gitlab.com/acme/platform/mobile/smart-git/-/commit/deadbeef',
    );
    expect(
      glab
          .webUrl(subgroupRepo, branch: 'main', path: 'lib/a.dart', line: 12)
          .toString(),
      'https://gitlab.com/acme/platform/mobile/smart-git/-/blob/main/lib/a.dart#L12',
    );
  });
}
