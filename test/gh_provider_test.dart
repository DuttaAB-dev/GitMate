import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:smart_git_client/hosting/github/gh_provider.dart';
import 'package:smart_git_client/hosting/hosting_provider.dart';
import 'package:smart_git_client/hosting/provider_registry.dart';
import 'package:smart_git_client/hosting/remote_url.dart';
import 'package:smart_vcs_kit/smart_vcs_kit.dart';

class _RecordedCall {
  const _RecordedCall(this.args, {this.stdin, this.workingDirectory});
  final List<String> args;
  final String? stdin;
  final String? workingDirectory;
}

class _FakeCommandRunner extends CommandRunner {
  _FakeCommandRunner(this.handler);

  final CommandResult Function(
    List<String> args, {
    String? stdin,
    String? workingDirectory,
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
      _RecordedCall(args, stdin: stdin, workingDirectory: workingDirectory),
    );
    return handler(args, stdin: stdin, workingDirectory: workingDirectory);
  }
}

void main() {
  final repo = RemoteUrl.tryParse('https://github.com/octo/demo.git')!.toRepoRef();

  test('registry matches github.com and self-managed GHE hosts', () {
    final registry = ProviderRegistry();
    final gh = GhProvider(selfManagedHosts: ['git.corp.local']);
    registry.register(gh);

    expect(
      registry.providerFor(RemoteUrl.tryParse('git@github.com:a/b.git'))?.id,
      'github',
    );
    expect(
      registry
          .providerFor(RemoteUrl.tryParse('https://git.corp.local/team/x.git'))
          ?.id,
      'github',
    );
    expect(
      registry.providerFor(RemoteUrl.tryParse('https://bitbucket.org/a/b.git')),
      isNull,
    );
  });

  test('GhProvider parses CLI version, auth status, repos, PRs, detail, diff, checks, issues', () async {
    final fake = _FakeCommandRunner((args, {stdin, workingDirectory}) {
      CommandResult ok(String stdout, {int exitCode = 0, String stderr = ''}) =>
          CommandResult(
            commandLine: 'gh ${args.join(' ')}',
            stdout: stdout,
            stderr: stderr,
            exitCode: exitCode,
            duration: Duration.zero,
          );

      if (args.contains('--version')) {
        return ok('gh version 2.104.0 (2026-11-12)\n');
      }
      if (args.take(2).join(' ') == 'auth status') {
        return ok(
          '',
          stderr:
              'github.com\n  ✓ Logged in to github.com account octocat (keyring)\n',
        );
      }
      if (args.take(2).join(' ') == 'repo list') {
        return ok(
          jsonEncode([
            {
              'name': 'demo',
              'nameWithOwner': 'octo/demo',
              'url': 'https://github.com/octo/demo',
              'sshUrl': 'git@github.com:octo/demo.git',
              'description': 'Demo repository',
              'isPrivate': false,
              'updatedAt': '2026-12-01T10:00:00Z',
            },
          ]),
        );
      }
      if (args.take(2).join(' ') == 'pr list') {
        return ok(
          jsonEncode([
            {
              'number': 42,
              'title': 'Add green staging checkbox',
              'author': {'login': 'alice'},
              'headRefName': 'feat/green-check',
              'baseRefName': 'main',
              'state': 'OPEN',
              'isDraft': false,
              'url': 'https://github.com/octo/demo/pull/42',
              'updatedAt': '2026-12-10T12:00:00Z',
              'reviewDecision': 'APPROVED',
            },
          ]),
        );
      }
      if (args.take(2).join(' ') == 'pr view') {
        return ok(
          jsonEncode({
            'number': 42,
            'title': 'Add green staging checkbox',
            'body': 'Uses plus mark for Git staging.',
            'author': {'login': 'alice'},
            'state': 'OPEN',
            'isDraft': false,
            'headRefName': 'feat/green-check',
            'baseRefName': 'main',
            'url': 'https://github.com/octo/demo/pull/42',
            'mergeable': 'MERGEABLE',
            'files': [
              {'path': 'lib/stage.dart'},
            ],
            'commits': [
              {
                'oid': 'abcdef123456',
                'messageHeadline': 'Add StageCheckbox',
                'authors': [
                  {'login': 'alice'},
                ],
              },
            ],
            'comments': [
              {
                'author': {'login': 'bob'},
                'body': 'Looks crisp!',
                'createdAt': '2026-12-11T09:00:00Z',
              },
            ],
            'reviews': [
              {
                'author': {'login': 'bob'},
                'state': 'APPROVED',
                'body': 'Ship it',
                'submittedAt': '2026-12-11T09:05:00Z',
              },
            ],
            'statusCheckRollup': [
              {
                'name': 'flutter-test',
                'conclusion': 'SUCCESS',
                'detailsUrl': 'https://github.com/octo/demo/actions/runs/1',
              },
            ],
          }),
        );
      }
      if (args.take(2).join(' ') == 'pr diff') {
        return ok(
          'diff --git a/lib/stage.dart b/lib/stage.dart\n'
          '--- a/lib/stage.dart\n'
          '+++ b/lib/stage.dart\n'
          '@@ -1 +1 @@\n'
          '-old\n'
          '+new\n',
        );
      }
      if (args.take(2).join(' ') == 'pr create') {
        return ok('https://github.com/octo/demo/pull/43\n');
      }
      if (args.take(2).join(' ') == 'pr checks') {
        return ok(
          jsonEncode([
            {
              'name': 'ci',
              'state': 'IN_PROGRESS',
              'bucket': 'pending',
              'link': 'https://github.com/octo/demo/runs/2',
            },
          ]),
          exitCode: 8,
        );
      }
      if (args.first == 'api') {
        return ok(
          jsonEncode({
            'check_runs': [
              {
                'name': 'analyze',
                'conclusion': 'success',
                'html_url': 'https://github.com/octo/demo/runs/3',
              },
              {
                'name': 'linux-build',
                'conclusion': 'failure',
                'html_url': 'https://github.com/octo/demo/runs/4',
              },
            ],
          }),
        );
      }
      if (args.take(2).join(' ') == 'issue list') {
        return ok(
          jsonEncode([
            {
              'number': 7,
              'title': 'Support GitLab subgroups',
              'state': 'OPEN',
              'author': {'login': 'carol'},
              'labels': [
                {'name': 'enhancement'},
              ],
              'url': 'https://github.com/octo/demo/issues/7',
            },
          ]),
        );
      }
      return ok('');
    });

    final gh = GhProvider(commandRunner: fake);

    final cli = await gh.checkCli();
    expect(cli.installed, isTrue);
    expect(cli.version, contains('2.104.0'));

    final auth = await gh.authStatus('github.com');
    expect(auth.authenticated, isTrue);
    expect(auth.username, 'octocat');

    final repos = await gh.listRepos(limit: 50);
    expect(repos.single.fullName, 'octo/demo');

    final prs = await gh.listChangeRequests(repo, state: CrState.open);
    expect(prs.single.number, 42);
    expect(prs.single.author, 'alice');

    final detail = await gh.getChangeRequest(repo, 42);
    expect(detail.files, ['lib/stage.dart']);
    expect(detail.reviews.single.state, 'APPROVED');
    expect(detail.checks.single.state, CiCheckState.pass);

    final diff = await gh.changeRequestDiff(repo, 42);
    expect(UnifiedDiffParser.parse(diff), hasLength(1));

    final created = await gh.createChangeRequest(
      repo,
      const CreateCrRequest(
        baseBranch: 'main',
        headBranch: 'feat/new',
        title: 'My PR',
        body: 'Body text',
        draft: true,
      ),
    );
    expect(created.number, 43);
    expect(created.isDraft, isTrue);

    await gh.checkoutChangeRequest('/tmp/repo', 42);
    await gh.mergeChangeRequest(repo, 42, MergeMethod.squash, deleteBranch: true);
    await gh.review(repo, 42, ReviewAction.approve, body: 'LGTM');

    final prChecks = await gh.checksForPr(repo, 42);
    expect(prChecks.single.state, CiCheckState.pending);

    final refChecks = await gh.checksForRef(repo, 'abc123');
    expect(summarizeCiChecks(refChecks), CiCheckState.fail);

    final issues = await gh.listIssues(repo);
    expect(issues.single.labels, ['enhancement']);

    final prListCall = fake.calls.firstWhere(
      (c) => c.args.take(2).join(' ') == 'pr list',
    );
    expect(prListCall.args, containsAllInOrder(['--limit', '100']));
    final issueListCall = fake.calls.firstWhere(
      (c) => c.args.take(2).join(' ') == 'issue list',
    );
    expect(issueListCall.args, containsAllInOrder(['--limit', '100']));

    expect(
      gh.webUrl(repo, commit: 'deadbeef').toString(),
      'https://github.com/octo/demo/commit/deadbeef',
    );
    expect(
      gh.webUrl(repo, branch: 'main', path: 'lib/a.dart', line: 12).toString(),
      'https://github.com/octo/demo/blob/main/lib/a.dart#L12',
    );
  });

  test('checksForPr handles failing checks (exit 1), no checks reported, and real errors', () async {
    CommandResult res(int exitCode, String stdout, [String stderr = '']) =>
        CommandResult(
          commandLine: 'gh pr checks',
          stdout: stdout,
          stderr: stderr,
          exitCode: exitCode,
          duration: Duration.zero,
        );

    final failing = GhProvider(
      commandRunner: _FakeCommandRunner(
        (args, {stdin, workingDirectory}) => res(
          1,
          jsonEncode([
            {
              'name': 'tests',
              'state': 'FAILURE',
              'bucket': 'fail',
              'link': 'https://github.com/octo/demo/runs/9',
            },
          ]),
        ),
      ),
    );
    final checks = await failing.checksForPr(repo, 42);
    expect(checks, hasLength(1));
    expect(checks.single.state, CiCheckState.fail);

    final none = GhProvider(
      commandRunner: _FakeCommandRunner(
        (args, {stdin, workingDirectory}) =>
            res(1, '', 'no checks reported on the \'feat\' branch'),
      ),
    );
    expect(await none.checksForPr(repo, 42), isEmpty);

    final broken = GhProvider(
      commandRunner: _FakeCommandRunner(
        (args, {stdin, workingDirectory}) =>
            res(1, '', 'HTTP 404: Not Found'),
      ),
    );
    expect(
      () => broken.checksForPr(repo, 42),
      throwsA(isA<HostingException>()),
    );
  });
}
