import 'package:smart_vcs_kit/smart_vcs_kit.dart';

/// Parsed `git --version` output.
class GitVersion implements Comparable<GitVersion> {
  const GitVersion(this.major, this.minor, this.patch, {this.raw = ''});

  final int major;
  final int minor;
  final int patch;
  final String raw;

  /// Minimum supported Git version required for `switch`/`restore`,
  /// `--force-if-includes`, `sparse-checkout`, and porcelain v2 `--show-stash`.
  static const GitVersion minimumSupported = GitVersion(2, 30, 0);

  bool get isSupported => compareTo(minimumSupported) >= 0;

  static final RegExp _versionRegex = RegExp(
    r'git version (\d+)\.(\d+)(?:\.(\d+))?',
  );

  static GitVersion? parse(String output) {
    final match = _versionRegex.firstMatch(output);
    if (match == null) return null;
    final major = int.parse(match.group(1)!);
    final minor = int.parse(match.group(2)!);
    final patch = int.tryParse(match.group(3) ?? '0') ?? 0;
    return GitVersion(major, minor, patch, raw: output.trim());
  }

  @override
  int compareTo(GitVersion other) {
    if (major != other.major) return major.compareTo(other.major);
    if (minor != other.minor) return minor.compareTo(other.minor);
    return patch.compareTo(other.patch);
  }

  @override
  String toString() => '$major.$minor.$patch';
}

/// Resolves and checks the installed `git` binary.
class GitExecutable {
  const GitExecutable._();

  static String resolve({
    String? customPath,
    Map<String, String>? environment,
    bool Function(String path)? fileExists,
    bool? isWindowsOverride,
    bool? isMacOSOverride,
  }) {
    return SystemCommandRunner.resolveExecutable(
      executableName: 'git',
      customPath: customPath,
      environment: environment,
      fileExists: fileExists,
      isWindowsOverride: isWindowsOverride,
      isMacOSOverride: isMacOSOverride,
    );
  }

  static Future<GitVersion?> checkVersion(
    CommandRunner runner, {
    String? executablePath,
  }) async {
    final result = await runner.run(
      const ['--version'],
      executablePath: executablePath,
    );
    if (!result.isSuccess) return null;
    return GitVersion.parse(result.stdout);
  }
}
