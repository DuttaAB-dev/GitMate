import 'dart:async';

import 'remote_url.dart';

class HostingException implements Exception {
  const HostingException({
    required this.message,
    this.stderr = '',
    this.exitCode = 1,
    this.isOffline = false,
    this.isAuthError = false,
    this.isCliMissing = false,
  });

  final String message;
  final String stderr;
  final int exitCode;
  final bool isOffline;
  final bool isAuthError;
  final bool isCliMissing;

  @override
  String toString() => message;
}

class ProviderCapabilities {
  const ProviderCapabilities({
    this.pullRequests = true,
    this.issues = true,
    this.ci = true,
    this.repoList = true,
    this.createRepo = false,
    this.changeRequestNoun = 'Pull Request',
    this.changeRequestShortNoun = 'PR',
  });

  final bool pullRequests;
  final bool issues;
  final bool ci;
  final bool repoList;
  final bool createRepo;
  final String changeRequestNoun;
  final String changeRequestShortNoun;
}

class CliAvailability {
  const CliAvailability({
    required this.installed,
    this.version,
    this.executablePath,
    this.installHint,
  });

  final bool installed;
  final String? version;
  final String? executablePath;
  final String? installHint;
}

class AuthStatus {
  const AuthStatus({
    required this.host,
    required this.authenticated,
    this.username,
    this.error,
  });

  final String host;
  final bool authenticated;
  final String? username;
  final String? error;
}

/// Interactive browser/device login session (e.g. `gh auth login --web`).
class LoginSession {
  const LoginSession({
    required this.oneTimeCode,
    required this.verificationUrl,
    required this.done,
    required this.cancel,
  });

  final Future<String?> oneTimeCode;
  final Future<Uri?> verificationUrl;
  final Future<void> done;
  final Future<void> Function() cancel;
}

class HostedRepo {
  const HostedRepo({
    required this.name,
    required this.fullName,
    required this.cloneUrl,
    this.sshUrl,
    this.description = '',
    this.isPrivate = false,
    this.updatedAt,
  });

  final String name;
  final String fullName;
  final String cloneUrl;
  final String? sshUrl;
  final String description;
  final bool isPrivate;
  final DateTime? updatedAt;
}

enum CrState { open, closed, merged, all }

enum MergeMethod { merge, squash, rebase }

enum ReviewAction { approve, requestChanges, comment }

enum CiCheckState { pass, fail, pending, skipped, cancelled, unknown }

enum IssueState { open, closed, all }

class ChangeRequest {
  const ChangeRequest({
    required this.number,
    required this.title,
    required this.author,
    required this.headRef,
    required this.baseRef,
    required this.state,
    this.isDraft = false,
    this.url,
    this.updatedAt,
    this.reviewDecision,
  });

  final int number;
  final String title;
  final String author;
  final String headRef;
  final String baseRef;
  final String state;
  final bool isDraft;
  final String? url;
  final DateTime? updatedAt;
  final String? reviewDecision;
}

class ChangeRequestCommit {
  const ChangeRequestCommit({
    required this.oid,
    required this.headline,
    this.author = '',
  });

  final String oid;
  final String headline;
  final String author;
}

class ChangeRequestComment {
  const ChangeRequestComment({
    required this.author,
    required this.body,
    this.createdAt,
  });

  final String author;
  final String body;
  final DateTime? createdAt;
}

class ChangeRequestReview {
  const ChangeRequestReview({
    required this.author,
    required this.state,
    this.body = '',
    this.submittedAt,
  });

  final String author;
  final String state;
  final String body;
  final DateTime? submittedAt;
}

class CiCheck {
  const CiCheck({
    required this.name,
    required this.state,
    this.rawState = '',
    this.url,
  });

  final String name;
  final CiCheckState state;
  final String rawState;
  final String? url;
}

class ChangeRequestDetail {
  const ChangeRequestDetail({
    required this.summary,
    this.body = '',
    this.mergeable,
    this.files = const [],
    this.commits = const [],
    this.comments = const [],
    this.reviews = const [],
    this.checks = const [],
  });

  final ChangeRequest summary;
  final String body;
  final String? mergeable;
  final List<String> files;
  final List<ChangeRequestCommit> commits;
  final List<ChangeRequestComment> comments;
  final List<ChangeRequestReview> reviews;
  final List<CiCheck> checks;
}

class CreateCrRequest {
  const CreateCrRequest({
    required this.baseBranch,
    required this.headBranch,
    required this.title,
    this.body = '',
    this.draft = false,
  });

  final String baseBranch;
  final String headBranch;
  final String title;
  final String body;
  final bool draft;
}

class Issue {
  const Issue({
    required this.number,
    required this.title,
    required this.state,
    required this.author,
    this.labels = const [],
    this.url,
  });

  final int number;
  final String title;
  final String state;
  final String author;
  final List<String> labels;
  final String? url;
}

/// Abstract interface implemented by GitHub (`gh`), GitLab (`glab`), and
/// future hosting providers (Gitea, Bitbucket, Azure DevOps).
abstract class HostingProvider {
  String get id;
  String get displayName;
  String get cliName;
  String get defaultHost;
  ProviderCapabilities get capabilities;

  List<String> get selfManagedHosts;
  set selfManagedHosts(List<String> hosts);

  String? get customExecutablePath;
  set customExecutablePath(String? path);

  bool handlesHost(String host);

  Future<CliAvailability> checkCli();
  Future<AuthStatus> authStatus(String host);
  Future<void> loginWithToken(String host, String token);
  Future<void> logout(String host);
  Future<LoginSession> loginWeb(String host);

  Future<List<HostedRepo>> listRepos({String? owner, int limit = 100});
  Future<List<ChangeRequest>> listChangeRequests(
    RepoRef repo, {
    CrState state = CrState.open,
    String? author,
  });
  Future<ChangeRequestDetail> getChangeRequest(RepoRef repo, int number);
  Future<String> changeRequestDiff(RepoRef repo, int number);
  Future<ChangeRequest> createChangeRequest(RepoRef repo, CreateCrRequest req);
  Future<void> checkoutChangeRequest(String repoPath, int number);
  Future<void> mergeChangeRequest(
    RepoRef repo,
    int number,
    MergeMethod method, {
    bool deleteBranch = false,
  });
  Future<void> review(
    RepoRef repo,
    int number,
    ReviewAction action, {
    String? body,
  });
  Future<List<CiCheck>> checksForRef(RepoRef repo, String ref);
  Future<List<Issue>> listIssues(
    RepoRef repo, {
    IssueState state = IssueState.open,
  });
  Uri webUrl(
    RepoRef repo, {
    String? branch,
    String? commit,
    String? path,
    int? line,
  });
}

/// Summarizes a list of [CiCheck]s into one overall status dot state.
CiCheckState summarizeCiChecks(List<CiCheck> checks) {
  if (checks.isEmpty) return CiCheckState.unknown;
  if (checks.any((c) => c.state == CiCheckState.fail)) {
    return CiCheckState.fail;
  }
  if (checks.any((c) => c.state == CiCheckState.pending)) {
    return CiCheckState.pending;
  }
  if (checks.any((c) => c.state == CiCheckState.pass)) {
    return CiCheckState.pass;
  }
  return CiCheckState.skipped;
}
