import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smart_git_client/hosting/gitlab/glab_provider.dart';
import 'package:smart_git_client/hosting/remote_url.dart';
import 'package:smart_git_client/services/preferences_service.dart';
import 'package:smart_git_client/state/git_controller.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('GitController registers GhProvider and GlabProvider by default', () {
    final controller = GitController();
    expect(controller.hostingRegistry.byId('github'), isNotNull);
    final glab = controller.hostingRegistry.byId('gitlab');
    expect(glab, isA<GlabProvider>());
    expect(glab?.capabilities.changeRequestNoun, 'Merge Request');
    expect(glab?.capabilities.changeRequestShortNoun, 'MR');
    expect(glab?.displayName, 'GitLab');
  });

  test('registry resolves gitlab.com URL with subgroup to GlabProvider', () {
    final controller = GitController();
    final remote = RemoteUrl.tryParse(
      'https://gitlab.com/group/sub/repo.git',
    );
    expect(remote, isNotNull);
    expect(remote!.repoPath, 'group/sub/repo');

    final provider = controller.hostingRegistry.providerFor(remote);
    expect(provider, isA<GlabProvider>());
    expect(provider?.id, 'gitlab');
  });

  test('customGlabPath and gitlabHosts round-trip through prefs and resolve self-managed hosts', () async {
    final sp = await SharedPreferences.getInstance();
    final prefs = PreferencesService(sp);

    final c1 = GitController(prefs: prefs);
    await c1.setCustomGlabPath('/opt/bin/glab');
    await c1.setGitlabHosts(['git.corp.example', 'gitlab.internal.local']);

    expect(c1.customGlabPath, '/opt/bin/glab');
    expect(c1.gitlabHosts, ['git.corp.example', 'gitlab.internal.local']);
    expect(
      c1.hostingRegistry.byId('gitlab')?.customExecutablePath,
      '/opt/bin/glab',
    );
    expect(
      c1.hostingRegistry.byId('gitlab')?.selfManagedHosts,
      ['git.corp.example', 'gitlab.internal.local'],
    );

    // Construct a fresh controller from the same prefs to verify reload.
    final c2 = GitController(prefs: prefs);
    expect(c2.customGlabPath, '/opt/bin/glab');
    expect(c2.gitlabHosts, ['git.corp.example', 'gitlab.internal.local']);
    expect(
      c2.hostingRegistry.byId('gitlab')?.customExecutablePath,
      '/opt/bin/glab',
    );
    expect(
      c2.hostingRegistry.byId('gitlab')?.selfManagedHosts,
      ['git.corp.example', 'gitlab.internal.local'],
    );

    final selfManaged = RemoteUrl.tryParse(
      'git@git.corp.example:group/sub/repo.git',
    );
    expect(selfManaged, isNotNull);
    expect(selfManaged!.host, 'git.corp.example');
    expect(selfManaged.repoPath, 'group/sub/repo');

    final resolved = c2.hostingRegistry.providerFor(selfManaged);
    expect(resolved, isA<GlabProvider>());
    expect(resolved?.id, 'gitlab');
  });
}
