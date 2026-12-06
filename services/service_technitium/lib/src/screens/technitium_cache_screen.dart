import 'package:core_models/core_models.dart';
import 'package:core_ui/core_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/technitium_cache.dart';
import '../models/technitium_settings.dart';
import '../technitium_providers.dart';

/// DNS Cache management: TTL/prefetch configuration, cache browser, and flush.
class TechnitiumCacheScreen extends ConsumerStatefulWidget {
  const TechnitiumCacheScreen({
    required this.instance,
    super.key,
  });

  final Instance instance;

  @override
  ConsumerState<TechnitiumCacheScreen> createState() =>
      _TechnitiumCacheScreenState();
}

class _TechnitiumCacheScreenState extends ConsumerState<TechnitiumCacheScreen> {
  final TextEditingController _domainController = TextEditingController();
  final TextEditingController _maxEntriesController = TextEditingController();
  final TextEditingController _minTtlController = TextEditingController();
  final TextEditingController _maxTtlController = TextEditingController();
  final TextEditingController _negTtlController = TextEditingController();
  String _currentDomain = '';
  bool _hydrated = false;
  bool _saveCache = true;
  bool _serveStale = false;
  bool _saving = false;

  Instance get _instance => widget.instance;
  TechnitiumActions get _actions =>
      ref.read(technitiumActionsProvider(_instance));

  @override
  void dispose() {
    _domainController.dispose();
    _maxEntriesController.dispose();
    _minTtlController.dispose();
    _maxTtlController.dispose();
    _negTtlController.dispose();
    super.dispose();
  }

  void _hydrate(TechnitiumSettings s) {
    if (_hydrated) return;
    _hydrated = true;
    _saveCache = s.saveCache;
    _serveStale = s.serveStale;
    _maxEntriesController.text = '${s.cacheMaximumEntries}';
    _minTtlController.text = '${s.cacheMinimumRecordTtl}';
    _maxTtlController.text = '${s.cacheMaximumRecordTtl}';
    _negTtlController.text = '${s.cacheNegativeRecordTtl}';
  }

  Future<void> _saveSettings() async {
    setState(() => _saving = true);
    try {
      await _actions.updateSettings(<String, dynamic>{
        'saveCache': _saveCache,
        'serveStale': _serveStale,
        'cacheMaximumEntries':
            int.tryParse(_maxEntriesController.text.trim()) ?? 10000,
        'cacheMinimumRecordTtl':
            int.tryParse(_minTtlController.text.trim()) ?? 10,
        'cacheMaximumRecordTtl':
            int.tryParse(_maxTtlController.text.trim()) ?? 604800,
        'cacheNegativeRecordTtl':
            int.tryParse(_negTtlController.text.trim()) ?? 300,
      });
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Cache settings saved')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to save cache settings: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _flushCache() async {
    try {
      await _actions.flushDnsCache();
      ref.invalidate(technitiumCachedZonesProvider);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('DNS cache flushed')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to flush cache: $e')),
        );
      }
    }
  }

  Future<void> _deleteCachedZone(String domain) async {
    try {
      await _actions.deleteCachedZone(domain);
      ref.invalidate(technitiumCachedZonesProvider);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Deleted $domain from cache')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to delete cached zone: $e')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    final AsyncValue<TechnitiumSettings> settingsAsync =
        ref.watch(technitiumSettingsProvider(_instance));
    final AsyncValue<TechnitiumCacheBrowse> cacheAsync = ref.watch(
      technitiumCachedZonesProvider(
        (instance: _instance, domain: _currentDomain),
      ),
    );

    return Scaffold(
      appBar: AppBar(
        title: const Text('DNS Cache'),
        actions: <Widget>[
          IconButton(
            tooltip: 'Flush entire cache',
            icon: Icon(Icons.cleaning_services_outlined, color: cs.error),
            onPressed: _flushCache,
          ),
        ],
      ),
      body: EasyRefresh(
        onRefresh: () async {
          _hydrated = false;
          ref.invalidate(technitiumCachedZonesProvider);
          await _actions.refreshSettings();
        },
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(Insets.md),
          children: <Widget>[
            settingsAsync.when(
              data: (TechnitiumSettings settings) {
                _hydrate(settings);
                return Card(
                  child: Padding(
                    padding: const EdgeInsets.all(Insets.md),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          'Cache Configuration',
                          style: Theme.of(context).textTheme.titleSmall,
                        ),
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          title: const Text('Save Cache to Disk'),
                          value: _saveCache,
                          onChanged: (bool v) => setState(() => _saveCache = v),
                        ),
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          title: const Text('Serve Stale Records'),
                          value: _serveStale,
                          onChanged: (bool v) =>
                              setState(() => _serveStale = v),
                        ),
                        Row(
                          children: <Widget>[
                            Expanded(
                              child: TextField(
                                controller: _maxEntriesController,
                                keyboardType: TextInputType.number,
                                decoration: const InputDecoration(
                                  labelText: 'Max Entries',
                                ),
                              ),
                            ),
                            const SizedBox(width: Insets.sm),
                            Expanded(
                              child: TextField(
                                controller: _minTtlController,
                                keyboardType: TextInputType.number,
                                decoration: const InputDecoration(
                                  labelText: 'Min TTL (s)',
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: Insets.sm),
                        Row(
                          children: <Widget>[
                            Expanded(
                              child: TextField(
                                controller: _maxTtlController,
                                keyboardType: TextInputType.number,
                                decoration: const InputDecoration(
                                  labelText: 'Max TTL (s)',
                                ),
                              ),
                            ),
                            const SizedBox(width: Insets.sm),
                            Expanded(
                              child: TextField(
                                controller: _negTtlController,
                                keyboardType: TextInputType.number,
                                decoration: const InputDecoration(
                                  labelText: 'Negative TTL (s)',
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: Insets.md),
                        SizedBox(
                          width: double.infinity,
                          child: FilledButton.icon(
                            onPressed: _saving ? null : _saveSettings,
                            icon: const Icon(Icons.save_outlined),
                            label: const Text('Save Cache Settings'),
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
              loading: () => const Center(child: ExpressiveProgressIndicator()),
              error: (Object e, _) => Text('Failed to load settings: $e'),
            ),
            const SizedBox(height: Insets.md),
            TextField(
              controller: _domainController,
              decoration: InputDecoration(
                labelText: 'Browse cached domain',
                hintText: 'Leave empty for root zones',
                prefixIcon: const Icon(Icons.search),
                suffixIcon: IconButton(
                  icon: const Icon(Icons.arrow_forward),
                  onPressed: () => setState(
                    () => _currentDomain = _domainController.text.trim(),
                  ),
                ),
              ),
              onSubmitted: (String val) =>
                  setState(() => _currentDomain = val.trim()),
            ),
            const SizedBox(height: Insets.md),
            cacheAsync.when(
              data: (TechnitiumCacheBrowse browse) => Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  if (browse.zones.isNotEmpty) ...<Widget>[
                    Text(
                      'Cached Zones (${browse.zones.length})',
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                    const SizedBox(height: Insets.xs),
                    Card(
                      child: Column(
                        children: <Widget>[
                          for (final String z in browse.zones)
                            ListTile(
                              title: Text(z),
                              onTap: () {
                                _domainController.text = z;
                                setState(() => _currentDomain = z);
                              },
                              trailing: IconButton(
                                icon:
                                    Icon(Icons.delete_outline, color: cs.error),
                                onPressed: () => _deleteCachedZone(z),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                  if (browse.records.isNotEmpty) ...<Widget>[
                    const SizedBox(height: Insets.md),
                    Text(
                      'Cached Records (${browse.records.length})',
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                    const SizedBox(height: Insets.xs),
                    Card(
                      child: Column(
                        children: <Widget>[
                          for (final TechnitiumCacheRecord r in browse.records)
                            ListTile(
                              title: Text('${r.type} • ${r.name}'),
                              subtitle: Text('${r.value} (TTL ${r.ttl})'),
                            ),
                        ],
                      ),
                    ),
                  ],
                  if (browse.zones.isEmpty && browse.records.isEmpty)
                    Center(
                      child: Padding(
                        padding: const EdgeInsets.all(Insets.lg),
                        child: Text(
                          'No cached entries at "${_currentDomain.isEmpty ? 'root' : _currentDomain}"',
                          style:
                              Theme.of(context).textTheme.bodyMedium?.copyWith(
                                    color: cs.onSurfaceVariant,
                                  ),
                        ),
                      ),
                    ),
                ],
              ),
              loading: () => const Center(child: ExpressiveProgressIndicator()),
              error: (Object e, _) => Text('Failed to browse cache: $e'),
            ),
          ],
        ),
      ),
    );
  }
}
