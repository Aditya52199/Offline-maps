import 'package:flutter/material.dart';
import '../../core/storage/offline_region_manager.dart';

class OfflineRegionsSheet extends StatefulWidget {
  const OfflineRegionsSheet({
    super.key,
    required this.manager,
    required this.activeRegionId,
  });

  final OfflineRegionManager manager;
  final String activeRegionId;

  @override
  State<OfflineRegionsSheet> createState() => _OfflineRegionsSheetState();
}

class _OfflineRegionsSheetState extends State<OfflineRegionsSheet> {
  List<OfflineRegion> _catalog = [];
  List<InstalledRegion> _installed = [];
  bool _loading = true;
  String? _error;
  String? _downloadingId;
  double? _downloadProgress;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final installed = await widget.manager.listInstalled();
      List<OfflineRegion> catalog = [];
      String? catalogError;
      try {
        catalog = await widget.manager.loadCatalog(refresh: true);
      } catch (error) {
        catalogError = 'Could not refresh available downloads: $error';
      }
      if (!mounted) return;
      setState(() {
        _catalog = catalog;
        _installed = installed;
        _error = catalogError;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error.toString();
        _loading = false;
      });
    }
  }

  Future<void> _download(OfflineRegion region) async {
    setState(() {
      _downloadingId = region.id;
      _downloadProgress = 0;
      _error = null;
    });
    try {
      final installed = await widget.manager.download(
        region,
        onProgress: (received, total) {
          if (!mounted) return;
          setState(() => _downloadProgress =
              total == null || total == 0 ? null : received / total);
        },
      );
      await _activate(installed);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = 'Could not download ${region.name}: $error';
        _downloadingId = null;
        _downloadProgress = null;
      });
    }
  }

  Future<void> _activate(InstalledRegion region) async {
    await widget.manager.activate(region);
    if (mounted) Navigator.of(context).pop(region);
  }

  Future<void> _remove(InstalledRegion region) async {
    try {
      await widget.manager.remove(region);
      if (!mounted) return;
      setState(() => _installed.removeWhere(
            (item) => item.id == region.id && item.version == region.version,
          ));
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    }
  }

  bool _isInstalled(String id) => _installed.any((region) => region.id == id);

  @override
  Widget build(BuildContext context) {
    final active = widget.activeRegionId;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
        child: SizedBox(
          height: MediaQuery.sizeOf(context).height * 0.72,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(children: [
                const Expanded(
                  child: Text('Offline regions',
                      style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
                ),
                IconButton(onPressed: _load, icon: const Icon(Icons.refresh),
                    tooltip: 'Refresh region list'),
              ]),
              const Text('Download map and road data together, then use them without internet.'),
              const SizedBox(height: 12),
              if (_downloadingId != null) ...[
                LinearProgressIndicator(value: _downloadProgress),
                const SizedBox(height: 8),
              ],
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(_error!, style: const TextStyle(color: Colors.red)),
                ),
              if (_loading)
                const Expanded(child: Center(child: CircularProgressIndicator()))
              else
                Expanded(
                  child: ListView(
                    children: [
                      for (final region in _installed)
                        _installedTile(region, active),
                      if (_catalog.isNotEmpty) ...[
                        const Padding(
                          padding: EdgeInsets.only(top: 16, bottom: 8),
                          child: Text('Available downloads',
                              style: TextStyle(fontWeight: FontWeight.bold)),
                        ),
                        for (final region in _catalog)
                          if (!_isInstalled(region.id))
                            _downloadTile(region)
                          else if (_installed
                                  .where((item) => item.id == region.id)
                                  .every((item) => item.version != region.version))
                            _downloadTile(region, isUpdate: true),
                      ] else if (OfflineRegionManager.catalogUrl.isEmpty)
                        const Padding(
                          padding: EdgeInsets.only(top: 16),
                          child: Text('No other regions are available to download yet.'),
                        ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _installedTile(InstalledRegion region, String activeId) {
    final isActive = '${region.id}@${region.version}' == activeId;
    return Card(
      child: ListTile(
        leading: Icon(region.isBundled ? Icons.offline_pin : Icons.map),
        title: Text(region.name),
        subtitle: Text(isActive ? 'Active region' : 'Available offline'),
        trailing: isActive
            ? const Icon(Icons.check_circle, color: Colors.green)
            : PopupMenuButton<String>(
                onSelected: (action) {
                  if (action == 'use') _activate(region);
                  if (action == 'remove') _remove(region);
                },
                itemBuilder: (_) => [
                  const PopupMenuItem(value: 'use', child: Text('Use this region')),
                if (!region.isBundled && !isActive)
                    const PopupMenuItem(value: 'remove', child: Text('Remove download')),
                ],
              ),
      ),
    );
  }

  Widget _downloadTile(OfflineRegion region, {bool isUpdate = false}) => Card(
        child: ListTile(
          leading: const Icon(Icons.download),
          title: Text(region.name),
          subtitle: Text(region.description.isEmpty
              ? 'Version ${region.version}'
              : '${region.description}\nVersion ${region.version}'),
          isThreeLine: region.description.isNotEmpty,
          trailing: _downloadingId == region.id
              ? const SizedBox.square(
                  dimension: 24,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : IconButton(
                  icon: const Icon(Icons.download_for_offline),
                  onPressed: _downloadingId == null ? () => _download(region) : null,
                  tooltip: isUpdate ? 'Download update and use' : 'Download and use',
                ),
        ),
      );
}
