import 'package:flutter_test/flutter_test.dart';
import 'package:smart_git_client/hosting/remote_url.dart';

void main() {
  group('RemoteUrl.tryParse', () {
    test('parses HTTPS URL with and without .git', () {
      final a = RemoteUrl.tryParse('https://github.com/octocat/hello-world.git')!;
      expect(a.protocol, 'https');
      expect(a.host, 'github.com');
      expect(a.port, isNull);
      expect(a.owner, 'octocat');
      expect(a.name, 'hello-world');
      expect(a.repoPath, 'octocat/hello-world');

      final b = RemoteUrl.tryParse('https://github.com/octocat/hello-world/')!;
      expect(b.repoPath, 'octocat/hello-world');
    });

    test('parses SCP-style SSH URL', () {
      final r = RemoteUrl.tryParse('git@github.com:smartvcs/smart-git.git')!;
      expect(r.protocol, 'ssh');
      expect(r.host, 'github.com');
      expect(r.owner, 'smartvcs');
      expect(r.name, 'smart-git');
    });

    test('parses ssh:// URL with custom port and GHE host', () {
      final r = RemoteUrl.tryParse(
        'ssh://git@git.company.internal:2222/platform/app.git',
      )!;
      expect(r.protocol, 'ssh');
      expect(r.host, 'git.company.internal');
      expect(r.port, 2222);
      expect(r.owner, 'platform');
      expect(r.name, 'app');
      expect(r.hostWithPort, 'git.company.internal:2222');
      expect(
        r.toRepoRef().ghRepoArg(),
        'git.company.internal:2222/platform/app',
      );
    });

    test('parses GitLab nested subgroups', () {
      final r = RemoteUrl.tryParse(
        'https://gitlab.example.com:8443/team/mobile/clients/app.git',
      )!;
      expect(r.host, 'gitlab.example.com');
      expect(r.port, 8443);
      expect(r.pathSegments, ['team', 'mobile', 'clients', 'app']);
      expect(r.owner, 'team/mobile/clients');
      expect(r.name, 'app');
    });

    test('parses GitHub default host ghRepoArg without host prefix', () {
      final r = RemoteUrl.tryParse('https://github.com/org/repo.git')!;
      expect(r.toRepoRef().ghRepoArg(), 'org/repo');
    });

    test('rejects empty or invalid URLs', () {
      expect(RemoteUrl.tryParse(''), isNull);
      expect(RemoteUrl.tryParse('not-a-url'), isNull);
    });
  });
}
