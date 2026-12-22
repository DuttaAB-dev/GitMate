import 'dart:convert';

import 'package:smart_vcs_kit/smart_vcs_kit.dart';

import '../hosting_provider.dart';
import '../hosting_runner.dart';
import '../remote_url.dart';

/// GitLab hosting provider backed by the official `glab` CLI.
///
/// Uses `glab api` for list/detail reads (stable JSON) and `glab mr` /
/// `glab auth` subcommands for actions. Self-managed hosts are passed via
/// `--hostname` (for auth commands) and `GITLAB_HOST` (for API and MR
/// commands).
class GlabProvider implements HostingProvider {
  GlabProvider({
    CommandRunner? commandRunner,
    String? customExecutablePath,
    List<String> selfManagedHosts = const [],
    void Function(CommandLogEntry entry)? onCommandLogged,
  }) : _selfManagedHosts = List<String>.from(selfManagedHosts),
       _runner = HostingRunner(
         executableName: 'glab',
         runner: commandRunner,
         customExecutablePath: customExecutablePath,
         onCommandLogged: onCommandLogged,
       );

  final HostingRunner _runner;
  List<String> _selfManagedHosts;

  @override
  String get id => 'gitlab';

  @override
  String get displayName => 'GitLab';

  @override
  String get cliName => 'glab';

  @override
  String get defaultHost => 'gitlab.com';

  @override
  ProviderCapabilities get capabilities => const ProviderCapabilities(
    pullRequests: true,
    issues: true,
    ci: true,
    repoList: true,
    createRepo: false,
    changeRequestNoun: 'Merge Request',
    changeRequestShortNoun: 'MR',
  );

  @override
  List<String> get selfManagedHosts => List.unmodifiable(_selfManagedHosts);

  @override
  set selfManagedHosts(List<String> hosts) {
    _selfManagedHosts = [
      for (final h in hosts)
        if (h.trim().isNotEmpty) h.trim().toLowerCase(),
    ];
  }

  @override
  String? get customExecutablePath => _runner.customExecutablePath;

  @override
  set customExecutablePath(String? path) {
    _runner.customExecutablePath =
        (path == null || path.trim().isEmpty) ? null : path.trim();
  }

  @override
  bool handlesHost(String host) {
    final h = host.trim().toLowerCase();
    return h == defaultHost ||
        h.endsWith('.gitlab.com') ||
        _selfManagedHosts.contains(h);
  }

  Map<String, String>? _hostEnv(String host) {
    final h = host.trim();
    if (h.isEmpty || h.toLowerCase() == defaultHost) return null;
    return {'GITLAB_HOST': h};
  }

  String _encodedProject(RepoRef repo) => Uri.encodeComponent(repo.fullName);

  @override
  Future<CliAvailability> checkCli() async {
    try {
      final res = await _runner.run(const ['--version']);
      final firstLine = res.stdout
          .split('\n')
          .map((l) => l.trim())
          .firstWhere((l) => l.isNotEmpty, orElse: () => '');
      return CliAvailability(
        installed: true,
        version: firstLine.isEmpty ? null : firstLine,
        executablePath: customExecutablePath ?? 'glab',
      );
    } catch (_) {
      return const CliAvailability(
        installed: false,
        installHint:
            'Install GitLab CLI (`glab`): https://gitlab.com/gitlab-org/cli\n'
            '• Fedora: sudo dnf install glab\n'
            '• Ubuntu/Debian: sudo apt install glab\n'
            '• macOS: brew install glab\n'
            '• Windows: winget install --id GLab.GLab',
      );
    }
  }

  @override
  Future<AuthStatus> authStatus(String host) async {
    final target = host.trim().isEmpty ? defaultHost : host.trim();
    try {
      final res = await _runner.run(
        ['auth', 'status', '--hostname', target],
        allowedExitCodes: const {0, 1},
      );
      final combined = '${res.stdout}\n${res.stderr}';
      if (res.exitCode != 0) {
        return AuthStatus(
          host: target,
          authenticated: false,
          error: combined.trim(),
        );
      }
      final userMatch = RegExp(
        r'Logged in to \S+ (?:as |account )(\S+)',
        caseSensitive: false,
      ).firstMatch(combined);
      final username = userMatch?.group(1)?.replaceAll(RegExp(r'[,()]+$'), '');
      return AuthStatus(
        host: target,
        authenticated: true,
        username: username,
      );
    } on HostingException catch (e) {
      return AuthStatus(
        host: target,
        authenticated: false,
        error: e.message,
      );
    }
  }

  @override
  Future<void> loginWithToken(String host, String token) async {
    final target = host.trim().isEmpty ? defaultHost : host.trim();
    await _runner.run(
      ['auth', 'login', '--hostname', target, '--stdin'],
      stdin: '$token\n',
    );
  }

  @override
  Future<void> logout(String host) async {
    final target = host.trim().isEmpty ? defaultHost : host.trim();
    await _runner.run(
      ['auth', 'logout', '--hostname', target],
      stdin: 'y\n',
    );
  }

  @override
  Future<LoginSession> loginWeb(String host) {
    final target = host.trim().isEmpty ? defaultHost : host.trim();
    return _runner.startWebLogin([
      'auth',
      'login',
      '--hostname',
      target,
    ]);
  }

  @override
  Future<List<HostedRepo>> listRepos({String? owner, int limit = 100}) async {
    final clamped = limit.clamp(1, 100);
    final res = await _runner.run([
      'api',
      'projects?membership=true&per_page=$clamped&order_by=last_activity_at',
    ]);
    final decoded = jsonDecode(res.stdout) as List<dynamic>;
    final ownerFilter = owner?.trim().toLowerCase() ?? '';
    return [
      for (final item in decoded)
        if (item is Map<String, dynamic>)
          if (ownerFilter.isEmpty ||
              ((item['path_with_namespace'] as String?) ?? '')
                  .toLowerCase()
                  .startsWith('$ownerFilter/'))
            HostedRepo(
              name: (item['name'] as String?) ?? (item['path'] as String?) ?? '',
              fullName: (item['path_with_namespace'] as String?) ?? '',
              cloneUrl: (item['http_url_to_repo'] as String?) ?? '',
              sshUrl: item['ssh_url_to_repo'] as String?,
              description: (item['description'] as String?) ?? '',
              isPrivate: (item['visibility'] as String?) == 'private',
              updatedAt: item['last_activity_at'] is String
                  ? DateTime.tryParse(item['last_activity_at'] as String)
                  : null,
            ),
    ];
  }

  static String _gitlabCrState(CrState state) => switch (state) {
    CrState.open => 'opened',
    CrState.closed => 'closed',
    CrState.merged => 'merged',
    CrState.all => 'all',
  };

  static String _gitlabIssueState(IssueState state) => switch (state) {
    IssueState.open => 'opened',
    IssueState.closed => 'closed',
    IssueState.all => 'all',
  };

  static String _usernameOf(dynamic author) {
    if (author is Map<String, dynamic>) {
      return (author['username'] as String?) ??
          (author['name'] as String?) ??
          '';
    }
    if (author is String) return author;
    return '';
  }

  static ChangeRequest _parseMr(Map<String, dynamic> m) {
    final rawState = ((m['state'] as String?) ?? 'opened').toLowerCase();
    final state = rawState == 'opened' ? 'open' : rawState;
    return ChangeRequest(
      number: (m['iid'] as num?)?.toInt() ?? (m['id'] as num?)?.toInt() ?? 0,
      title: (m['title'] as String?) ?? '',
      author: _usernameOf(m['author']),
      headRef: (m['source_branch'] as String?) ?? '',
      baseRef: (m['target_branch'] as String?) ?? '',
      state: state,
      isDraft: (m['draft'] as bool?) ?? (m['work_in_progress'] as bool?) ?? false,
      url: m['web_url'] as String?,
      updatedAt: m['updated_at'] is String
          ? DateTime.tryParse(m['updated_at'] as String)
          : null,
      reviewDecision: m['detailed_merge_status'] as String?,
    );
  }

  static CiCheckState _parseJobState(String? status) {
    switch ((status ?? '').toLowerCase()) {
      case 'success':
        return CiCheckState.pass;
      case 'failed':
        return CiCheckState.fail;
      case 'pending':
      case 'running':
      case 'created':
      case 'waiting_for_resource':
      case 'preparing':
        return CiCheckState.pending;
      case 'skipped':
      case 'manual':
        return CiCheckState.skipped;
      case 'canceled':
      case 'cancelled':
        return CiCheckState.cancelled;
      default:
        return CiCheckState.unknown;
    }
  }

  @override
  Future<List<ChangeRequest>> listChangeRequests(
    RepoRef repo, {
    CrState state = CrState.open,
    String? author,
  }) async {
    final query = <String>[
      'state=${_gitlabCrState(state)}',
      'per_page=100',
      if (author != null && author.trim().isNotEmpty)
        'author_username=${Uri.encodeQueryComponent(author.trim())}',
    ].join('&');
    final res = await _runner.run(
      [
        'api',
        'projects/${_encodedProject(repo)}/merge_requests?$query',
      ],
      environment: _hostEnv(repo.host),
    );
    final decoded = jsonDecode(res.stdout) as List<dynamic>;
    return [
      for (final item in decoded)
        if (item is Map<String, dynamic>) _parseMr(item),
    ];
  }

  @override
  Future<ChangeRequestDetail> getChangeRequest(RepoRef repo, int number) async {
    final env = _hostEnv(repo.host);
    final proj = _encodedProject(repo);
    final res = await _runner.run(
      ['api', 'projects/$proj/merge_requests/$number'],
      environment: env,
    );
    final m = jsonDecode(res.stdout) as Map<String, dynamic>;
    final summary = _parseMr(m);

    final files = <String>[];
    try {
      final changesRes = await _runner.run(
        ['api', 'projects/$proj/merge_requests/$number/changes'],
        environment: env,
      );
      final changesMap = jsonDecode(changesRes.stdout) as Map<String, dynamic>;
      if (changesMap['changes'] is List) {
        for (final c in changesMap['changes'] as List) {
          if (c is Map<String, dynamic>) {
            final p = (c['new_path'] as String?) ?? (c['old_path'] as String?);
            if (p != null && p.isNotEmpty) files.add(p);
          }
        }
      }
    } catch (_) {
      // Non-fatal: MR detail still renders without file list.
    }

    final checks = <CiCheck>[];
    final headPipeline = m['head_pipeline'];
    if (headPipeline is Map<String, dynamic>) {
      final status = headPipeline['status'] as String?;
      checks.add(
        CiCheck(
          name: 'pipeline',
          state: _parseJobState(status),
          rawState: status ?? '',
          url: headPipeline['web_url'] as String?,
        ),
      );
    }

    return ChangeRequestDetail(
      summary: summary,
      body: (m['description'] as String?) ?? '',
      mergeable: m['merge_status'] as String?,
      files: files,
      checks: checks,
    );
  }

  @override
  Future<String> changeRequestDiff(RepoRef repo, int number) async {
    final res = await _runner.run(
      [
        'api',
        'projects/${_encodedProject(repo)}/merge_requests/$number/changes',
      ],
      environment: _hostEnv(repo.host),
    );
    final decoded = jsonDecode(res.stdout) as Map<String, dynamic>;
    final changes = decoded['changes'];
    if (changes is! List) return '';
    return changesToUnifiedDiff(changes);
  }

  /// Converts a GitLab `merge_requests/:iid/changes` `changes` array into a
  /// standard unified diff string consumable by [UnifiedDiffParser].
  static String changesToUnifiedDiff(List<dynamic> changes) {
    final buf = StringBuffer();
    for (final item in changes) {
      if (item is! Map<String, dynamic>) continue;
      final oldPath = (item['old_path'] as String?) ?? '';
      final newPath = (item['new_path'] as String?) ?? oldPath;
      final isNew = (item['new_file'] as bool?) ?? false;
      final isDeleted = (item['deleted_file'] as bool?) ?? false;
      final diff = (item['diff'] as String?) ?? '';
      if (oldPath.isEmpty && newPath.isEmpty) continue;

      buf.writeln('diff --git a/$oldPath b/$newPath');
      if (isNew) {
        buf.writeln('new file mode 100644');
        buf.writeln('--- /dev/null');
        buf.writeln('+++ b/$newPath');
      } else if (isDeleted) {
        buf.writeln('deleted file mode 100644');
        buf.writeln('--- a/$oldPath');
        buf.writeln('+++ /dev/null');
      } else {
        buf.writeln('--- a/$oldPath');
        buf.writeln('+++ b/$newPath');
      }
      if (diff.isNotEmpty) {
        buf.write(diff);
        if (!diff.endsWith('\n')) buf.writeln();
      }
    }
    return buf.toString();
  }

  @override
  Future<ChangeRequest> createChangeRequest(
    RepoRef repo,
    CreateCrRequest req,
  ) async {
    final args = <String>[
      'mr',
      'create',
      '--source-branch',
      req.headBranch,
      '--target-branch',
      req.baseBranch,
      '--title',
      req.title,
      '--description',
      req.body,
      '--yes',
      if (req.draft) '--draft',
    ];
    final res = await _runner.run(args, environment: _hostEnv(repo.host));
    final url = res.stdout
        .trim()
        .split('\n')
        .lastWhere((l) => l.trim().isNotEmpty, orElse: () => '');
    final numMatch = RegExp(r'/merge_requests/(\d+)').firstMatch(url);
    return ChangeRequest(
      number: numMatch != null ? int.parse(numMatch.group(1)!) : 0,
      title: req.title,
      author: '',
      headRef: req.headBranch,
      baseRef: req.baseBranch,
      state: 'open',
      isDraft: req.draft,
      url: url.isEmpty ? null : url,
    );
  }

  @override
  Future<void> checkoutChangeRequest(String repoPath, int number) async {
    await _runner.run(
      ['mr', 'checkout', '$number'],
      workingDirectory: repoPath,
    );
  }

  @override
  Future<void> mergeChangeRequest(
    RepoRef repo,
    int number,
    MergeMethod method, {
    bool deleteBranch = false,
  }) async {
    await _runner.run(
      [
        'mr',
        'merge',
        '$number',
        '--yes',
        if (method == MergeMethod.squash) '--squash',
        if (deleteBranch) '--remove-source-branch',
      ],
      environment: _hostEnv(repo.host),
    );
  }

  @override
  Future<void> review(
    RepoRef repo,
    int number,
    ReviewAction action, {
    String? body,
  }) async {
    final env = _hostEnv(repo.host);
    if (action == ReviewAction.approve) {
      await _runner.run(['mr', 'approve', '$number'], environment: env);
      if (body != null && body.trim().isNotEmpty) {
        await _runner.run(
          ['mr', 'note', '$number', '-m', body],
          environment: env,
        );
      }
      return;
    }
    await _runner.run(
      ['mr', 'note', '$number', '-m', body ?? ''],
      environment: env,
    );
  }

  @override
  Future<List<CiCheck>> checksForRef(RepoRef repo, String ref) async {
    final env = _hostEnv(repo.host);
    final proj = _encodedProject(repo);
    final pipRes = await _runner.run(
      [
        'api',
        'projects/$proj/pipelines?ref=${Uri.encodeQueryComponent(ref)}&per_page=1',
      ],
      environment: env,
      allowedExitCodes: const {0, 1},
    );
    if (pipRes.exitCode != 0 || pipRes.stdout.trim().isEmpty) return const [];
    try {
      final pipelines = jsonDecode(pipRes.stdout) as List<dynamic>;
      if (pipelines.isEmpty) return const [];
      final first = pipelines.first;
      if (first is! Map<String, dynamic>) return const [];
      final pipelineId = (first['id'] as num?)?.toInt();
      if (pipelineId == null) return const [];

      final jobsRes = await _runner.run(
        ['api', 'projects/$proj/pipelines/$pipelineId/jobs'],
        environment: env,
        allowedExitCodes: const {0, 1},
      );
      if (jobsRes.exitCode != 0 || jobsRes.stdout.trim().isEmpty) {
        final status = first['status'] as String?;
        return [
          CiCheck(
            name: 'pipeline',
            state: _parseJobState(status),
            rawState: status ?? '',
            url: first['web_url'] as String?,
          ),
        ];
      }
      final jobs = jsonDecode(jobsRes.stdout) as List<dynamic>;
      return [
        for (final j in jobs)
          if (j is Map<String, dynamic>)
            CiCheck(
              name: (j['name'] as String?) ?? 'job',
              state: _parseJobState(j['status'] as String?),
              rawState: (j['status'] as String?) ?? '',
              url: j['web_url'] as String?,
            ),
      ];
    } catch (_) {
      return const [];
    }
  }

  @override
  Future<List<Issue>> listIssues(
    RepoRef repo, {
    IssueState state = IssueState.open,
  }) async {
    final res = await _runner.run(
      [
        'api',
        'projects/${_encodedProject(repo)}/issues?state=${_gitlabIssueState(state)}&per_page=100',
      ],
      environment: _hostEnv(repo.host),
    );
    final decoded = jsonDecode(res.stdout) as List<dynamic>;
    return [
      for (final item in decoded)
        if (item is Map<String, dynamic>)
          Issue(
            number: (item['iid'] as num?)?.toInt() ??
                (item['id'] as num?)?.toInt() ??
                0,
            title: (item['title'] as String?) ?? '',
            state: ((item['state'] as String?) ?? 'opened').toLowerCase() ==
                    'opened'
                ? 'open'
                : ((item['state'] as String?) ?? 'closed').toLowerCase(),
            author: _usernameOf(item['author']),
            labels: [
              if (item['labels'] is List)
                for (final l in item['labels'] as List)
                  if (l is String) l,
            ],
            url: item['web_url'] as String?,
          ),
    ];
  }

  @override
  Uri webUrl(
    RepoRef repo, {
    String? branch,
    String? commit,
    String? path,
    int? line,
  }) {
    final base = 'https://${repo.hostWithPort}/${repo.fullName}';
    if (commit != null && commit.isNotEmpty) {
      return Uri.parse('$base/-/commit/$commit');
    }
    if (path != null && path.isNotEmpty) {
      final ref = (branch == null || branch.isEmpty) ? 'HEAD' : branch;
      final fragment = line != null ? '#L$line' : '';
      return Uri.parse(
        '$base/-/blob/${Uri.encodeComponent(ref)}/$path$fragment',
      );
    }
    if (branch != null && branch.isNotEmpty) {
      return Uri.parse('$base/-/tree/${Uri.encodeComponent(branch)}');
    }
    return Uri.parse(base);
  }
}
