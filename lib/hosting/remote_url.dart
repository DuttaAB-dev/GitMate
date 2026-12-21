/// Parsed Git remote URL supporting HTTPS, HTTP, SSH, and SCP-like forms,
/// custom ports, self-managed hosts, and nested subgroups (e.g. GitLab).
class RemoteUrl {
  const RemoteUrl({
    required this.protocol,
    required this.host,
    this.port,
    required this.pathSegments,
    required this.raw,
  });

  final String protocol;
  final String host;
  final int? port;
  final List<String> pathSegments;
  final String raw;

  /// Top-level owner/namespace segment (for GitLab subgroups, join all except last).
  String get owner => pathSegments.length > 1
      ? pathSegments.sublist(0, pathSegments.length - 1).join('/')
      : '';

  /// Repository name without `.git` suffix.
  String get name => pathSegments.isNotEmpty ? pathSegments.last : '';

  /// Full namespace/repo path (e.g. `org/repo` or `group/sub/repo`).
  String get repoPath => pathSegments.join('/');

  /// Host including port when non-standard.
  String get hostWithPort => port == null ? host : '$host:$port';

  /// Parses `https://host[:port]/a/b(.git)`, `http://...`,
  /// `ssh://git@host[:port]/a/b(.git)`, `git://...`, or `git@host:a/b(.git)`.
  static RemoteUrl? tryParse(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;

    if (trimmed.contains('://')) {
      final uri = Uri.tryParse(trimmed);
      if (uri == null || uri.host.isEmpty) return null;
      final segments = _normalizeSegments(uri.pathSegments);
      if (segments.isEmpty) return null;
      return RemoteUrl(
        protocol: uri.scheme.toLowerCase(),
        host: uri.host.toLowerCase(),
        port: uri.hasPort ? uri.port : null,
        pathSegments: segments,
        raw: trimmed,
      );
    }

    // SCP-like syntax: [user@]host:path/to/repo(.git)
    final scp = RegExp(
      r'^(?:[^@/\s]+@)?([A-Za-z0-9.\-]+):(.+)$',
    ).firstMatch(trimmed);
    if (scp != null) {
      final host = scp.group(1)!.toLowerCase();
      final pathPart = scp.group(2)!;
      // Avoid mis-parsing Windows drive paths like `C:\foo\bar`.
      if (host.length == 1 && pathPart.startsWith('\\')) return null;
      final segments = _normalizeSegments(pathPart.split('/'));
      if (segments.isEmpty) return null;
      return RemoteUrl(
        protocol: 'ssh',
        host: host,
        pathSegments: segments,
        raw: trimmed,
      );
    }

    return null;
  }

  static List<String> _normalizeSegments(List<String> raw) {
    final cleaned = raw.where((s) => s.isNotEmpty).toList();
    if (cleaned.isEmpty) return const [];
    var last = cleaned.last;
    if (last.endsWith('.git')) {
      last = last.substring(0, last.length - 4);
    }
    if (last.isEmpty) {
      cleaned.removeLast();
    } else {
      cleaned[cleaned.length - 1] = last;
    }
    return List.unmodifiable(cleaned);
  }

  RepoRef toRepoRef() => RepoRef(
    host: host,
    port: port,
    owner: owner,
    name: name,
    pathSegments: pathSegments,
  );
}

/// Provider-agnostic repository reference.
class RepoRef {
  const RepoRef({
    required this.host,
    this.port,
    required this.owner,
    required this.name,
    List<String>? pathSegments,
  }) : pathSegments = pathSegments ?? const [];

  final String host;
  final int? port;
  final String owner;
  final String name;
  final List<String> pathSegments;

  String get fullName =>
      pathSegments.isNotEmpty ? pathSegments.join('/') : '$owner/$name';

  String get hostWithPort => port == null ? host : '$host:$port';

  /// Identifier passed to `-R` (`owner/repo` on default host,
  /// `host/owner/repo` on enterprise/self-managed hosts).
  String ghRepoArg({String defaultHost = 'github.com'}) =>
      host.toLowerCase() == defaultHost.toLowerCase()
      ? fullName
      : '$hostWithPort/$fullName';
}
