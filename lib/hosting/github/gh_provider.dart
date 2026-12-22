import 'dart:convert';

import 'package:smart_vcs_kit/smart_vcs_kit.dart';

import '../hosting_provider.dart';
import '../hosting_runner.dart';
import '../remote_url.dart';

/// GitHub hosting provider backed by the official `gh` CLI.
class GhProvider implements HostingProvider {
  GhProvider({
    CommandRunner? commandRunner,
    String? customExecutablePath,
    List<String> selfManagedHosts = const [],
    void Function(CommandLogEntry entry)? onCommandLogged,
  }) : _selfManagedHosts = List<String>.from(selfManagedHosts),
       _runner = HostingRunner(
         executableName: 'gh',
         runner: commandRunner,
         customExecutablePath: customExecutablePath,
         onCommandLogged: onCommandLogged,
       );

  final HostingRunner _runner;
  List<String> _selfManagedHosts;

  @override
  String get id => 'github';

  @override
  String get displayName => 'GitHub';

  @override
  String get cliName => 'gh';

  @override
  String get defaultHost => 'github.com';

  @override
  ProviderCapabilities get capabilities => const ProviderCapabilities(
    pullRequests: true,
    issues: true,
    ci: true,
    repoList: true,
    createRepo: true,
    changeRequestNoun: 'Pull Request',
    changeRequestShortNoun: 'PR',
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
        h.endsWith('.github.com') ||
        _selfManagedHosts.contains(h);
  }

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
        executablePath: customExecutablePath ?? 'gh',
      );
    } catch (_) {
      return const CliAvailability(
        installed: false,
        installHint:
            'Install GitHub CLI (`gh`): https://cli.github.com\n'
            '• Fedora: sudo dnf install gh\n'
            '• Ubuntu/Debian: sudo apt install gh\n'
            '• macOS: brew install gh\n'
            '• Windows: winget install --id GitHub.cli',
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
        r'Logged in to \S+ (?:account |as )(\S+)',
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
      ['auth', 'login', '--hostname', target, '--with-token'],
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
      '--web',
      '--git-protocol',
      'https',
    ]);
  }

  @override
  Future<List<HostedRepo>> listRepos({String? owner, int limit = 100}) async {
    final args = <String>[
      'repo',
      'list',
      if (owner != null && owner.trim().isNotEmpty) owner.trim(),
      '--json',
      'name,nameWithOwner,url,sshUrl,description,isPrivate,updatedAt',
      '--limit',
      '$limit',
    ];
    final res = await _runner.run(args);
    final decoded = jsonDecode(res.stdout) as List<dynamic>;
    return [
      for (final item in decoded)
        if (item is Map<String, dynamic>)
          HostedRepo(
            name: (item['name'] as String?) ?? '',
            fullName: (item['nameWithOwner'] as String?) ?? '',
            cloneUrl: (item['url'] as String?) ?? '',
            sshUrl: item['sshUrl'] as String?,
            description: (item['description'] as String?) ?? '',
            isPrivate: (item['isPrivate'] as bool?) ?? false,
            updatedAt: item['updatedAt'] is String
                ? DateTime.tryParse(item['updatedAt'] as String)
                : null,
          ),
    ];
  }

  @override
  Future<List<ChangeRequest>> listChangeRequests(
    RepoRef repo, {
    CrState state = CrState.open,
    String? author,
  }) async {
    final args = <String>[
      'pr',
      'list',
      '-R',
      repo.ghRepoArg(defaultHost: defaultHost),
      '--state',
      state.name,
      if (author != null && author.trim().isNotEmpty) ...[
        '--author',
        author.trim(),
      ],
      '--json',
      'number,title,author,headRefName,baseRefName,state,isDraft,url,updatedAt,reviewDecision',
      '--limit',
      '100',
    ];
    final res = await _runner.run(args);
    final decoded = jsonDecode(res.stdout) as List<dynamic>;
    return [
      for (final item in decoded)
        if (item is Map<String, dynamic>) _parseCr(item),
    ];
  }

  static String _loginOf(dynamic author) {
    if (author is Map<String, dynamic>) {
      return (author['login'] as String?) ?? '';
    }
    if (author is String) return author;
    return '';
  }

  static ChangeRequest _parseCr(Map<String, dynamic> m) => ChangeRequest(
    number: (m['number'] as num?)?.toInt() ?? 0,
    title: (m['title'] as String?) ?? '',
    author: _loginOf(m['author']),
    headRef: (m['headRefName'] as String?) ?? '',
    baseRef: (m['baseRefName'] as String?) ?? '',
    state: ((m['state'] as String?) ?? 'OPEN').toLowerCase(),
    isDraft: (m['isDraft'] as bool?) ?? false,
    url: m['url'] as String?,
    updatedAt: m['updatedAt'] is String
        ? DateTime.tryParse(m['updatedAt'] as String)
        : null,
    reviewDecision: m['reviewDecision'] as String?,
  );

  static CiCheckState _parseCheckState(String? bucket, String? rawState) {
    final b = (bucket ?? '').toLowerCase();
    if (b == 'pass') return CiCheckState.pass;
    if (b == 'fail') return CiCheckState.fail;
    if (b == 'pending') return CiCheckState.pending;
    if (b == 'skipping') return CiCheckState.skipped;
    if (b == 'cancel') return CiCheckState.cancelled;

    final s = (rawState ?? '').toLowerCase();
    if (s == 'success' || s == 'completed') return CiCheckState.pass;
    if (s == 'failure' || s == 'error' || s == 'timed_out' || s == 'action_required') {
      return CiCheckState.fail;
    }
    if (s == 'pending' || s == 'in_progress' || s == 'queued' || s == 'waiting') {
      return CiCheckState.pending;
    }
    if (s == 'skipped' || s == 'neutral') return CiCheckState.skipped;
    if (s == 'cancelled') return CiCheckState.cancelled;
    return CiCheckState.unknown;
  }

  @override
  Future<ChangeRequestDetail> getChangeRequest(RepoRef repo, int number) async {
    final res = await _runner.run([
      'pr',
      'view',
      '$number',
      '-R',
      repo.ghRepoArg(defaultHost: defaultHost),
      '--json',
      'number,title,body,author,state,isDraft,headRefName,baseRefName,url,'
          'commits,files,comments,reviews,mergeable,statusCheckRollup',
    ]);
    final m = jsonDecode(res.stdout) as Map<String, dynamic>;
    final summary = _parseCr(m);

    final files = <String>[
      if (m['files'] is List)
        for (final f in m['files'] as List)
          if (f is Map<String, dynamic> && f['path'] is String)
            f['path'] as String,
    ];
    final commits = <ChangeRequestCommit>[
      if (m['commits'] is List)
        for (final c in m['commits'] as List)
          if (c is Map<String, dynamic>)
            ChangeRequestCommit(
              oid: (c['oid'] as String?) ?? '',
              headline: (c['messageHeadline'] as String?) ?? '',
              author: c['authors'] is List && (c['authors'] as List).isNotEmpty
                  ? _loginOf((c['authors'] as List).first)
                  : '',
            ),
    ];
    final comments = <ChangeRequestComment>[
      if (m['comments'] is List)
        for (final c in m['comments'] as List)
          if (c is Map<String, dynamic>)
            ChangeRequestComment(
              author: _loginOf(c['author']),
              body: (c['body'] as String?) ?? '',
              createdAt: c['createdAt'] is String
                  ? DateTime.tryParse(c['createdAt'] as String)
                  : null,
            ),
    ];
    final reviews = <ChangeRequestReview>[
      if (m['reviews'] is List)
        for (final r in m['reviews'] as List)
          if (r is Map<String, dynamic>)
            ChangeRequestReview(
              author: _loginOf(r['author']),
              state: (r['state'] as String?) ?? '',
              body: (r['body'] as String?) ?? '',
              submittedAt: r['submittedAt'] is String
                  ? DateTime.tryParse(r['submittedAt'] as String)
                  : null,
            ),
    ];
    final checks = <CiCheck>[
      if (m['statusCheckRollup'] is List)
        for (final c in m['statusCheckRollup'] as List)
          if (c is Map<String, dynamic>)
            CiCheck(
              name: (c['name'] as String?) ?? (c['context'] as String?) ?? 'check',
              state: _parseCheckState(
                null,
                (c['conclusion'] as String?) ??
                    (c['state'] as String?) ??
                    (c['status'] as String?),
              ),
              rawState: (c['conclusion'] as String?) ??
                  (c['state'] as String?) ??
                  (c['status'] as String?) ??
                  '',
              url: (c['detailsUrl'] as String?) ?? (c['targetUrl'] as String?),
            ),
    ];

    return ChangeRequestDetail(
      summary: summary,
      body: (m['body'] as String?) ?? '',
      mergeable: m['mergeable'] as String?,
      files: files,
      commits: commits,
      comments: comments,
      reviews: reviews,
      checks: checks,
    );
  }

  @override
  Future<String> changeRequestDiff(RepoRef repo, int number) async {
    final res = await _runner.run([
      'pr',
      'diff',
      '$number',
      '-R',
      repo.ghRepoArg(defaultHost: defaultHost),
    ]);
    return res.stdout;
  }

  @override
  Future<ChangeRequest> createChangeRequest(
    RepoRef repo,
    CreateCrRequest req,
  ) async {
    final args = <String>[
      'pr',
      'create',
      '-R',
      repo.ghRepoArg(defaultHost: defaultHost),
      '--base',
      req.baseBranch,
      '--head',
      req.headBranch,
      '--title',
      req.title,
      '--body-file',
      '-',
      if (req.draft) '--draft',
    ];
    final res = await _runner.run(args, stdin: req.body);
    final url = res.stdout.trim().split('\n').lastWhere(
      (l) => l.trim().isNotEmpty,
      orElse: () => '',
    );
    final numMatch = RegExp(r'/pull/(\d+)').firstMatch(url);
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
      ['pr', 'checkout', '$number'],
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
    final flag = switch (method) {
      MergeMethod.merge => '--merge',
      MergeMethod.squash => '--squash',
      MergeMethod.rebase => '--rebase',
    };
    await _runner.run([
      'pr',
      'merge',
      '$number',
      '-R',
      repo.ghRepoArg(defaultHost: defaultHost),
      flag,
      if (deleteBranch) '--delete-branch',
    ]);
  }

  @override
  Future<void> review(
    RepoRef repo,
    int number,
    ReviewAction action, {
    String? body,
  }) async {
    final flag = switch (action) {
      ReviewAction.approve => '--approve',
      ReviewAction.requestChanges => '--request-changes',
      ReviewAction.comment => '--comment',
    };
    await _runner.run(
      [
        'pr',
        'review',
        '$number',
        '-R',
        repo.ghRepoArg(defaultHost: defaultHost),
        flag,
        '--body-file',
        '-',
      ],
      stdin: body ?? '',
    );
  }

  @override
  Future<List<CiCheck>> checksForRef(RepoRef repo, String ref) async {
    final args = <String>[
      'api',
      if (repo.host.toLowerCase() != defaultHost) ...[
        '--hostname',
        repo.host,
      ],
      'repos/${repo.fullName}/commits/${Uri.encodeComponent(ref)}/check-runs',
    ];
    final res = await _runner.run(args, allowedExitCodes: const {0, 1});
    if (res.exitCode != 0 || res.stdout.trim().isEmpty) return const [];
    try {
      final decoded = jsonDecode(res.stdout) as Map<String, dynamic>;
      final runs = decoded['check_runs'];
      if (runs is! List) return const [];
      return [
        for (final r in runs)
          if (r is Map<String, dynamic>)
            CiCheck(
              name: (r['name'] as String?) ?? 'check',
              state: _parseCheckState(
                null,
                (r['conclusion'] as String?) ?? (r['status'] as String?),
              ),
              rawState:
                  (r['conclusion'] as String?) ?? (r['status'] as String?) ?? '',
              url: r['html_url'] as String?,
            ),
      ];
    } catch (_) {
      return const [];
    }
  }

  /// Queries `gh pr checks N --json name,state,link,bucket`
  /// (exit 0 = pass, 1 = failing or no checks reported, 8 = pending).
  Future<List<CiCheck>> checksForPr(RepoRef repo, int number) async {
    final res = await _runner.run(
      [
        'pr',
        'checks',
        '$number',
        '-R',
        repo.ghRepoArg(defaultHost: defaultHost),
        '--json',
        'name,state,link,bucket',
      ],
      allowedExitCodes: const {0, 1, 8},
    );
    if (res.stdout.trim().isEmpty) {
      if (res.exitCode == 1 &&
          !res.stderr.toLowerCase().contains('no checks reported')) {
        throw HostingException(
          message: res.stderr.trim().isEmpty
              ? 'gh pr checks failed (exit 1)'
              : res.stderr.trim(),
          exitCode: res.exitCode,
        );
      }
      return const [];
    }
    final decoded = jsonDecode(res.stdout) as List<dynamic>;
    return [
      for (final c in decoded)
        if (c is Map<String, dynamic>)
          CiCheck(
            name: (c['name'] as String?) ?? 'check',
            state: _parseCheckState(
              c['bucket'] as String?,
              c['state'] as String?,
            ),
            rawState: (c['state'] as String?) ?? '',
            url: c['link'] as String?,
          ),
    ];
  }

  @override
  Future<List<Issue>> listIssues(
    RepoRef repo, {
    IssueState state = IssueState.open,
  }) async {
    final res = await _runner.run([
      'issue',
      'list',
      '-R',
      repo.ghRepoArg(defaultHost: defaultHost),
      '--state',
      state.name,
      '--json',
      'number,title,state,author,labels,url',
      '--limit',
      '100',
    ]);
    final decoded = jsonDecode(res.stdout) as List<dynamic>;
    return [
      for (final item in decoded)
        if (item is Map<String, dynamic>)
          Issue(
            number: (item['number'] as num?)?.toInt() ?? 0,
            title: (item['title'] as String?) ?? '',
            state: ((item['state'] as String?) ?? 'OPEN').toLowerCase(),
            author: _loginOf(item['author']),
            labels: [
              if (item['labels'] is List)
                for (final l in item['labels'] as List)
                  if (l is Map<String, dynamic> && l['name'] is String)
                    l['name'] as String,
            ],
            url: item['url'] as String?,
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
      return Uri.parse('$base/commit/$commit');
    }
    if (path != null && path.isNotEmpty) {
      final ref = (branch == null || branch.isEmpty) ? 'HEAD' : branch;
      final fragment = line != null ? '#L$line' : '';
      return Uri.parse('$base/blob/${Uri.encodeComponent(ref)}/$path$fragment');
    }
    if (branch != null && branch.isNotEmpty) {
      return Uri.parse('$base/tree/${Uri.encodeComponent(branch)}');
    }
    return Uri.parse(base);
  }
}
