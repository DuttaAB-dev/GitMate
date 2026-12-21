import 'hosting_provider.dart';
import 'remote_url.dart';

/// Registry mapping parsed [RemoteUrl] hosts to [HostingProvider] instances.
class ProviderRegistry {
  final List<HostingProvider> _providers = [];

  List<HostingProvider> get providers => List.unmodifiable(_providers);

  void register(HostingProvider provider) {
    _providers.removeWhere((p) => p.id == provider.id);
    _providers.add(provider);
  }

  HostingProvider? byId(String id) {
    for (final p in _providers) {
      if (p.id == id) return p;
    }
    return null;
  }

  HostingProvider? providerForHost(String host) {
    final normalized = host.trim().toLowerCase();
    for (final p in _providers) {
      if (p.handlesHost(normalized)) return p;
    }
    return null;
  }

  HostingProvider? providerFor(RemoteUrl? url) {
    if (url == null) return null;
    return providerForHost(url.host);
  }
}
