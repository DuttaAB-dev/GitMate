import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:smart_vcs_kit/smart_vcs_kit.dart';

import '../../services/git_runner.dart';
import '../../state/git_controller.dart';

/// Optional extra tab contributed to [CloneDialog] (e.g. GitHub/GitLab in Phase 14).
class CloneDialogTab {
  const CloneDialogTab({
    required this.label,
    required this.icon,
    required this.builder,
  });

  final String label;
  final IconData icon;
  final Widget Function(BuildContext context, ValueChanged<String> onPickUrl)
  builder;
}

class CloneDialog extends StatefulWidget {
  const CloneDialog({
    super.key,
    required this.controller,
    this.initialUrl,
    this.hostingTabs = const [],
  });

  final GitController controller;
  final String? initialUrl;
  final List<CloneDialogTab> hostingTabs;

  static Future<bool> show(
    BuildContext context, {
    required GitController controller,
    String? initialUrl,
    List<CloneDialogTab> hostingTabs = const [],
  }) async {
    final result = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => CloneDialog(
        controller: controller,
        initialUrl: initialUrl,
        hostingTabs: hostingTabs,
      ),
    );
    return result ?? false;
  }

  @override
  State<CloneDialog> createState() => _CloneDialogState();
}

class _CloneDialogState extends State<CloneDialog> {
  late final TextEditingController _urlCtrl;
  late final TextEditingController _destCtrl;
  final TextEditingController _branchCtrl = TextEditingController();
  final TextEditingController _depthCtrl = TextEditingController();
  bool _recurseSubmodules = false;
  bool _partialClone = false;
  bool _destManuallyEdited = false;
  bool _running = false;
  int _selectedTab = 0;
  GitProgress? _progress;
  String? _error;
  CommandCancelToken? _cancelToken;

  @override
  void initState() {
    super.initState();
    final initialUrl =
        widget.initialUrl ??
        (widget.controller.recentCloneUrls.isNotEmpty
            ? widget.controller.recentCloneUrls.first
            : '');
    _urlCtrl = TextEditingController(text: initialUrl);
    final defaultBase = widget.controller.defaultCloneDir;
    final initialName = _extractRepoName(initialUrl);
    _destCtrl = TextEditingController(
      text: (defaultBase != null && defaultBase.isNotEmpty)
          ? (initialName.isNotEmpty
                ? p.join(defaultBase, initialName)
                : defaultBase)
          : '',
    );
    _urlCtrl.addListener(_onUrlChanged);
  }

  @override
  void dispose() {
    _urlCtrl.removeListener(_onUrlChanged);
    _urlCtrl.dispose();
    _destCtrl.dispose();
    _branchCtrl.dispose();
    _depthCtrl.dispose();
    super.dispose();
  }

  static String _extractRepoName(String rawUrl) {
    var trimmed = rawUrl.trim();
    if (trimmed.isEmpty) return '';
    while (trimmed.endsWith('/') || trimmed.endsWith('\\')) {
      trimmed = trimmed.substring(0, trimmed.length - 1);
    }
    final scpColon = trimmed.indexOf(':');
    String lastSegment;
    if (!trimmed.contains('://') && scpColon > 0 && !trimmed.startsWith('/')) {
      final afterColon = trimmed.substring(scpColon + 1);
      final parts = afterColon.split('/').where((s) => s.isNotEmpty).toList();
      lastSegment = parts.isNotEmpty ? parts.last : '';
    } else {
      final uri = Uri.tryParse(trimmed);
      if (uri != null && uri.pathSegments.isNotEmpty) {
        lastSegment = uri.pathSegments.lastWhere(
          (s) => s.isNotEmpty,
          orElse: () => '',
        );
      } else {
        final parts = trimmed.split(RegExp(r'[/\\]'));
        lastSegment = parts.lastWhere((s) => s.isNotEmpty, orElse: () => '');
      }
    }
    if (lastSegment.endsWith('.git')) {
      lastSegment = lastSegment.substring(0, lastSegment.length - 4);
    }
    return lastSegment;
  }

  void _onUrlChanged() {
    if (_destManuallyEdited) return;
    final repoName = _extractRepoName(_urlCtrl.text);
    final base = widget.controller.defaultCloneDir;
    if (base != null && base.isNotEmpty && repoName.isNotEmpty) {
      _destCtrl.text = p.join(base, repoName);
    }
  }

  Future<void> _pickDirectory() async {
    final selected = await getDirectoryPath(
      confirmButtonText: 'Select Destination Folder',
    );
    if (selected == null) return;
    final repoName = _extractRepoName(_urlCtrl.text);
    setState(() {
      _destManuallyEdited = true;
      _destCtrl.text = repoName.isNotEmpty
          ? p.join(selected, repoName)
          : selected;
    });
  }

  Future<void> _cancelClone() async {
    _cancelToken?.cancel();
  }

  Future<void> _cleanupCancelledDir(String dest) async {
    final dir = Directory(dest);
    if (!await dir.exists()) return;
    if (!mounted) return;
    final delete = await showAppConfirmDialog(
      context,
      title: 'Clone Cancelled',
      message: 'Remove the incomplete directory created at:\n$dest?',
      confirmLabel: 'Remove Directory',
      destructive: true,
    );
    if (delete) {
      try {
        await dir.delete(recursive: true);
      } catch (_) {}
    }
  }

  Future<void> _clone() async {
    final url = _urlCtrl.text.trim();
    final dest = _destCtrl.text.trim();
    if (url.isEmpty || dest.isEmpty) {
      setState(
        () => _error = 'Repository URL and destination path are required.',
      );
      return;
    }

    int? depth;
    final depthText = _depthCtrl.text.trim();
    if (depthText.isNotEmpty) {
      depth = int.tryParse(depthText);
      if (depth == null || depth <= 0) {
        setState(() => _error = 'Shallow depth must be a positive integer.');
        return;
      }
    }

    final existedBefore = await Directory(dest).exists();
    final token = CommandCancelToken();
    setState(() {
      _running = true;
      _error = null;
      _progress = null;
      _cancelToken = token;
    });

    try {
      final result = await widget.controller.cloneRepository(
        url: url,
        targetDir: dest,
        branch: _branchCtrl.text.trim().isEmpty
            ? null
            : _branchCtrl.text.trim(),
        depth: depth,
        recurseSubmodules: _recurseSubmodules,
        filterBlobNone: _partialClone,
        cancelToken: token,
        onProgress: (progress) {
          if (mounted) setState(() => _progress = progress);
        },
      );

      if (result.cancelled) {
        if (!existedBefore) await _cleanupCancelledDir(dest);
        if (mounted) setState(() => _error = 'Clone cancelled.');
        return;
      }

      if (mounted) {
        Navigator.pop(context, true);
        DesktopUtils.showToast(context, 'Cloned to $dest');
      }
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) {
        setState(() {
          _running = false;
          _cancelToken = null;
        });
      }
    }
  }

  void _selectHostingUrl(String url) {
    setState(() {
      _selectedTab = 0;
      _urlCtrl.text = url;
    });
  }

  @override
  Widget build(BuildContext context) {
    final recents = widget.controller.recentCloneUrls;
    final hasTabs = widget.hostingTabs.isNotEmpty;
    final theme = Theme.of(context);

    return AppDialog(
      title: 'Clone Repository',
      subtitle: 'Clone a remote Git URL into a local folder.',
      icon: Icons.cloud_download_outlined,
      width: 600,
      busy: _running,
      dismissible: !_running,
      actions: [
        if (_running)
          TextButton(
            onPressed: _cancelClone,
            child: const Text('Cancel Clone'),
          )
        else
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
        FilledButton(
          onPressed: _running ? null : _clone,
          child: const Text('Clone'),
        ),
      ],
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (hasTabs) ...[
            AppTabStrip(
              tabs: [
                const AppTabItem('URL', icon: Icons.link),
                for (final t in widget.hostingTabs)
                  AppTabItem(t.label, icon: t.icon),
              ],
              selectedIndex: _selectedTab,
              onSelected: (i) => setState(() => _selectedTab = i),
            ),
            const SizedBox(height: 12),
          ],
          if (hasTabs && _selectedTab > 0)
            SizedBox(
              height: 320,
              child: widget.hostingTabs[_selectedTab - 1].builder(
                context,
                _selectHostingUrl,
              ),
            )
          else ...[
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _urlCtrl,
                    autofocus: true,
                    enabled: !_running,
                    style: AppTheme.monoStyle(fontSize: 12.5),
                    decoration: const InputDecoration(
                      labelText: 'Repository URL (https://, ssh://, git@, file://)',
                    ),
                  ),
                ),
                if (recents.isNotEmpty) ...[
                  const SizedBox(width: 6),
                  AppHistoryMenuButton(
                    tooltip: 'Recent clone URLs',
                    items: recents,
                    monospace: true,
                    onSelected: (u) => _urlCtrl.text = u,
                  ),
                ],
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _destCtrl,
                    enabled: !_running,
                    onChanged: (_) => _destManuallyEdited = true,
                    style: AppTheme.monoStyle(fontSize: 12.5),
                    decoration: const InputDecoration(
                      labelText: 'Local Destination Path',
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                OutlinedButton.icon(
                  icon: const Icon(Icons.folder_open, size: 16),
                  label: const Text('Browse'),
                  onPressed: _running ? null : _pickDirectory,
                ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _branchCtrl,
                    enabled: !_running,
                    style: AppTheme.monoStyle(fontSize: 12.5),
                    decoration: const InputDecoration(
                      labelText: 'Branch (optional)',
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                SizedBox(
                  width: 160,
                  child: TextField(
                    controller: _depthCtrl,
                    enabled: !_running,
                    keyboardType: TextInputType.number,
                    style: const TextStyle(fontSize: 13),
                    decoration: const InputDecoration(
                      labelText: 'Shallow depth',
                      hintText: 'Full',
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            AppSettingsGroup(
              title: 'Options',
              children: [
                AppCheckRow(
                  title: 'Recurse submodules',
                  subtitle: 'Runs --recurse-submodules after cloning.',
                  value: _recurseSubmodules,
                  onChanged: (v) => setState(() => _recurseSubmodules = v),
                ),
                AppCheckRow(
                  title: 'Partial clone (blobless)',
                  subtitle: 'Uses --filter=blob:none for faster large clones.',
                  value: _partialClone,
                  onChanged: (v) => setState(() => _partialClone = v),
                ),
              ],
            ),
          ],
          if (_running) ...[
            const SizedBox(height: 14),
            LinearProgressIndicator(
              value: _progress?.percent != null
                  ? (_progress!.percent! / 100.0).clamp(0.0, 1.0)
                  : null,
            ),
            const SizedBox(height: 6),
            Text(
              _progress?.rawLine ?? 'Starting git clone…',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: AppTheme.monoStyle(
                fontSize: 11,
                color: theme.textTheme.bodySmall?.color,
              ),
            ),
          ],
          if (_error != null) ...[
            const SizedBox(height: 12),
            AppInlineMessage(_error!),
          ],
        ],
      ),
    );
  }
}
