import 'package:core_models/core_models.dart';
import 'package:core_ui/core_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/technitium_settings.dart';
import '../technitium_providers.dart';

/// DNS server settings: forwarders, protocol, recursion, and DNSSEC.
class TechnitiumDnsSettingsScreen extends ConsumerStatefulWidget {
  const TechnitiumDnsSettingsScreen({
    required this.instance,
    super.key,
  });

  final Instance instance;

  @override
  ConsumerState<TechnitiumDnsSettingsScreen> createState() =>
      _TechnitiumDnsSettingsScreenState();
}

class _TechnitiumDnsSettingsScreenState
    extends ConsumerState<TechnitiumDnsSettingsScreen> {
  final TextEditingController _forwardersController = TextEditingController();
  final TextEditingController _serverDomainController = TextEditingController();
  bool _hydrated = false;
  bool _saving = false;

  /// Incremented on every edit, so a save can tell whether the form changed
  /// again while the request was in flight.
  int _editGeneration = 0;

  /// True while the form holds edits that have not been saved.
  ///
  /// This tracks *unsaved* work, not "has ever been edited": it is cleared on a
  /// successful save, so a later pull-to-refresh can adopt server changes made
  /// by another client instead of being blocked forever by a stale flag.
  bool _dirty = false;
  bool _refreshing = false;
  String _forwarderProtocol = 'Udp';
  String _recursion = 'AllowOnlyForPrivateNetworks';
  bool _concurrentForwarding = false;
  bool _preferIPv6 = false;
  bool _qnameMinimization = true;
  bool _dnssecValidation = true;

  Instance get _instance => widget.instance;
  TechnitiumActions get _actions =>
      ref.read(technitiumActionsProvider(_instance));

  @override
  void dispose() {
    _forwardersController.dispose();
    _serverDomainController.dispose();
    super.dispose();
  }

  /// Seeds the form once, and only from a settled successful value.
  ///
  /// Riverpod keeps serving the previous value while a refresh is in flight,
  /// so seeding from a loading state would capture the *old* settings and then
  /// ignore the fresh ones - letting a later Save write the stale values back.
  void _hydrateFrom(AsyncValue<TechnitiumSettings> async) {
    if (_hydrated) return;
    if (async is! AsyncData<TechnitiumSettings>) return;
    _hydrated = true;
    _applySettings(async.value);
  }

  /// Writes [s] into the controllers and switches without touching [_hydrated].
  void _applySettings(TechnitiumSettings s) {
    _forwardersController.text = s.forwarders.join('\n');
    _serverDomainController.text = s.dnsServerDomain;
    _forwarderProtocol = s.forwarderProtocol;
    _recursion = s.recursion;
    _concurrentForwarding = s.concurrentForwarding;
    _preferIPv6 = s.preferIPv6;
    _qnameMinimization = s.qnameMinimization;
    _dnssecValidation = s.dnssecValidation;
  }

  /// Marks the form dirty from a control's change callback.
  void _markDirty() {
    _editGeneration++;
    if (_dirty) return;
    _dirty = true;
  }

  Future<void> _save() async {
    // Saving before the controllers are hydrated would post empty strings and
    // blank the server's domain and forwarders.
    if (_saving || !_hydrated) return;
    final int generation = _editGeneration;
    setState(() => _saving = true);
    try {
      // Split on newlines and commas only, so a `host (ip)` forwarder such as
      // `cloudflare-dns.com (1.1.1.1)` survives as one entry.
      final List<String> forwarders = _forwardersController.text
          .split(RegExp(r'[,\r\n]+'))
          .map((String s) => s.trim())
          .where((String s) => s.isNotEmpty)
          .toList();
      await _actions.updateSettings(<String, dynamic>{
        'dnsServerDomain': _serverDomainController.text.trim(),
        'forwarders': forwarders.join(','),
        'forwarderProtocol': _forwarderProtocol,
        'concurrentForwarding': _concurrentForwarding,
        'preferIPv6': _preferIPv6,
        'recursion': _recursion,
        'qnameMinimization': _qnameMinimization,
        'dnssecValidation': _dnssecValidation,
      });
      if (mounted) {
        // These edits are now on the server, so a later refresh may adopt
        // whatever the server holds instead of being blocked by this flag -
        // but only if nothing was typed while the save was in flight.
        if (_editGeneration == generation) {
          setState(() => _dirty = false);
        }
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('DNS settings saved')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to save DNS settings: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final AsyncValue<TechnitiumSettings> settingsAsync =
        ref.watch(technitiumSettingsProvider(_instance));
    // Hydrate here rather than in the body's `data` callback: the AppBar is
    // built first, so seeding from the body would leave Save disabled for one
    // frame and enabled-but-empty in the reverse case.
    _hydrateFrom(settingsAsync);

    return Scaffold(
      appBar: AppBar(
        title: const Text('DNS & Forwarders'),
        actions: <Widget>[
          TextButton.icon(
            onPressed: _saving || !_hydrated ? null : _save,
            icon: _saving
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: ExpressiveProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.save_outlined),
            label: const Text('Save'),
          ),
        ],
      ),
      body: EasyRefresh(
        onRefresh: () async {
          setState(() => _refreshing = true);
          try {
            await _actions.refreshSettings();
            if (!mounted) return;
            // Re-seed from what the refresh actually settled on, but never
            // clobber input the user typed while the refresh was in flight.
            if (_dirty) return;
            final AsyncValue<TechnitiumSettings> refreshed =
                ref.read(technitiumSettingsProvider(_instance));
            if (refreshed is AsyncData<TechnitiumSettings>) {
              setState(() => _applySettings(refreshed.value));
            }
          } finally {
            if (mounted) setState(() => _refreshing = false);
          }
        },
        child: settingsAsync.when(
          data: (TechnitiumSettings settings) {
            return ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.all(Insets.md),
              children: <Widget>[
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(Insets.md),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          'General',
                          style: Theme.of(context).textTheme.titleSmall,
                        ),
                        const SizedBox(height: Insets.sm),
                        TextField(
                          controller: _serverDomainController,
                          enabled: !_refreshing,
                          onChanged: (_) => _markDirty(),
                          decoration: const InputDecoration(
                            labelText: 'DNS Server Domain',
                            hintText: 'ns1.example.com',
                          ),
                        ),
                        const SizedBox(height: Insets.md),
                        DropdownButtonFormField<String>(
                          initialValue: _recursion,
                          decoration: const InputDecoration(
                            labelText: 'Recursion Policy',
                          ),
                          items: const <DropdownMenuItem<String>>[
                            DropdownMenuItem<String>(
                              value: 'Deny',
                              child: Text('Deny'),
                            ),
                            DropdownMenuItem<String>(
                              value: 'Allow',
                              child: Text('Allow'),
                            ),
                            DropdownMenuItem<String>(
                              value: 'AllowOnlyForPrivateNetworks',
                              child: Text('Allow Only For Private Networks'),
                            ),
                            DropdownMenuItem<String>(
                              value: 'UseSpecifiedNetworkACL',
                              child: Text('Use Specified Network ACL'),
                            ),
                          ],
                          onChanged: _refreshing
                              ? null
                              : (String? v) {
                                  if (v != null) {
                                    _markDirty();
                                    setState(() => _recursion = v);
                                  }
                                },
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: Insets.md),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(Insets.md),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          'Forwarders',
                          style: Theme.of(context).textTheme.titleSmall,
                        ),
                        const SizedBox(height: Insets.sm),
                        TextField(
                          controller: _forwardersController,
                          enabled: !_refreshing,
                          onChanged: (_) => _markDirty(),
                          maxLines: 4,
                          decoration: const InputDecoration(
                            labelText: 'Forwarder Addresses (one per line)',
                            hintText: '1.1.1.1\n9.9.9.9',
                          ),
                        ),
                        const SizedBox(height: Insets.md),
                        DropdownButtonFormField<String>(
                          initialValue: _forwarderProtocol,
                          decoration: const InputDecoration(
                            labelText: 'Forwarder Protocol',
                          ),
                          items: const <DropdownMenuItem<String>>[
                            DropdownMenuItem<String>(
                              value: 'Udp',
                              child: Text('UDP'),
                            ),
                            DropdownMenuItem<String>(
                              value: 'Tcp',
                              child: Text('TCP'),
                            ),
                            DropdownMenuItem<String>(
                              value: 'Tls',
                              child: Text('DNS-over-TLS (DoT)'),
                            ),
                            DropdownMenuItem<String>(
                              value: 'Https',
                              child: Text('DNS-over-HTTPS (DoH)'),
                            ),
                            DropdownMenuItem<String>(
                              value: 'Quic',
                              child: Text('DNS-over-QUIC (DoQ)'),
                            ),
                          ],
                          onChanged: _refreshing
                              ? null
                              : (String? v) {
                                  if (v != null) {
                                    _markDirty();
                                    setState(() => _forwarderProtocol = v);
                                  }
                                },
                        ),
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          title: const Text('Concurrent Forwarding'),
                          value: _concurrentForwarding,
                          onChanged: _refreshing
                              ? null
                              : (bool v) {
                                  _markDirty();
                                  setState(() => _concurrentForwarding = v);
                                },
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: Insets.md),
                Card(
                  child: Column(
                    children: <Widget>[
                      SwitchListTile(
                        title: const Text('DNSSEC Validation'),
                        subtitle: const Text(
                          'Validate DNSSEC signatures for recursive & forwarded queries',
                        ),
                        value: _dnssecValidation,
                        onChanged: _refreshing
                            ? null
                            : (bool v) {
                                _markDirty();
                                setState(() => _dnssecValidation = v);
                              },
                      ),
                      const Divider(height: 1),
                      SwitchListTile(
                        title: const Text('QNAME Minimization'),
                        subtitle: const Text(
                          'Send minimum query name to authoritative servers',
                        ),
                        value: _qnameMinimization,
                        onChanged: _refreshing
                            ? null
                            : (bool v) {
                                _markDirty();
                                setState(() => _qnameMinimization = v);
                              },
                      ),
                      const Divider(height: 1),
                      SwitchListTile(
                        title: const Text('Prefer IPv6'),
                        value: _preferIPv6,
                        onChanged: _refreshing
                            ? null
                            : (bool v) {
                                _markDirty();
                                setState(() => _preferIPv6 = v);
                              },
                      ),
                    ],
                  ),
                ),
              ],
            );
          },
          loading: () => const Center(child: ExpressiveProgressIndicator()),
          error: (Object e, _) => ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.all(Insets.lg),
            children: <Widget>[
              Text('Failed to load DNS settings: $e'),
            ],
          ),
        ),
      ),
    );
  }
}
