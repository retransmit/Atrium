import 'package:core_models/core_models.dart';
import 'package:core_ui/core_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/technitium_dns_client.dart';
import '../technitium_providers.dart';

/// Interactive DNS Client lookup screen calling `/api/dnsClient/resolve`.
class TechnitiumDnsClientScreen extends ConsumerStatefulWidget {
  const TechnitiumDnsClientScreen({
    required this.instance,
    super.key,
  });

  final Instance instance;

  @override
  ConsumerState<TechnitiumDnsClientScreen> createState() =>
      _TechnitiumDnsClientScreenState();
}

class _TechnitiumDnsClientScreenState
    extends ConsumerState<TechnitiumDnsClientScreen> {
  final TextEditingController _domainController = TextEditingController();
  final TextEditingController _serverController = TextEditingController(
    text: 'this-server',
  );
  String _type = 'A';
  String _protocol = 'Udp';
  bool _dnssec = false;
  bool _loading = false;
  TechnitiumResolveResult? _result;
  String? _error;

  @override
  void dispose() {
    _domainController.dispose();
    _serverController.dispose();
    super.dispose();
  }

  Future<void> _resolve() async {
    final String domain = _domainController.text.trim();
    if (domain.isEmpty) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final TechnitiumResolveResult res = await ref
          .read(technitiumActionsProvider(widget.instance))
          .resolveQuery(
            server: _serverController.text.trim().isEmpty
                ? 'this-server'
                : _serverController.text.trim(),
            domain: domain,
            type: _type,
            protocol: _protocol,
            dnssec: _dnssec,
          );
      if (mounted) setState(() => _result = res);
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('DNS Client')),
      body: EasyRefresh(
        onRefresh: _resolve,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(Insets.md),
          children: <Widget>[
            Card(
              child: Padding(
                padding: const EdgeInsets.all(Insets.md),
                child: Column(
                  children: <Widget>[
                    TextField(
                      controller: _domainController,
                      decoration: const InputDecoration(
                        labelText: 'Domain Name',
                        hintText: 'example.com',
                      ),
                      onSubmitted: (_) => _resolve(),
                    ),
                    const SizedBox(height: Insets.sm),
                    TextField(
                      controller: _serverController,
                      decoration: const InputDecoration(
                        labelText: 'Server',
                        hintText: 'this-server or 1.1.1.1',
                      ),
                    ),
                    const SizedBox(height: Insets.sm),
                    Row(
                      children: <Widget>[
                        Expanded(
                          child: DropdownButtonFormField<String>(
                            initialValue: _type,
                            decoration:
                                const InputDecoration(labelText: 'Type'),
                            items: const <String>[
                              'A',
                              'AAAA',
                              'CNAME',
                              'MX',
                              'TXT',
                              'NS',
                              'PTR',
                              'SOA',
                              'SRV',
                              'ANY',
                            ]
                                .map(
                                  (String t) => DropdownMenuItem<String>(
                                    value: t,
                                    child: Text(t),
                                  ),
                                )
                                .toList(),
                            onChanged: (String? v) {
                              if (v != null) setState(() => _type = v);
                            },
                          ),
                        ),
                        const SizedBox(width: Insets.sm),
                        Expanded(
                          child: DropdownButtonFormField<String>(
                            initialValue: _protocol,
                            decoration: const InputDecoration(
                              labelText: 'Protocol',
                            ),
                            items: const <String>[
                              'Udp',
                              'Tcp',
                              'Tls',
                              'Https',
                              'Quic',
                            ]
                                .map(
                                  (String p) => DropdownMenuItem<String>(
                                    value: p,
                                    child: Text(p),
                                  ),
                                )
                                .toList(),
                            onChanged: (String? v) {
                              if (v != null) setState(() => _protocol = v);
                            },
                          ),
                        ),
                      ],
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('DNSSEC Validation'),
                      value: _dnssec,
                      onChanged: (bool v) => setState(() => _dnssec = v),
                    ),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton.icon(
                        onPressed: _loading ? null : _resolve,
                        icon: _loading
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: ExpressiveProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Icon(Icons.search),
                        label: const Text('Resolve'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            if (_error != null) ...<Widget>[
              const SizedBox(height: Insets.md),
              Card(
                color: cs.errorContainer,
                child: Padding(
                  padding: const EdgeInsets.all(Insets.md),
                  child: Text(
                    _error!,
                    style: TextStyle(color: cs.onErrorContainer),
                  ),
                ),
              ),
            ],
            if (_result != null) ...<Widget>[
              const SizedBox(height: Insets.md),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(Insets.md),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Wrap(
                        spacing: Insets.sm,
                        runSpacing: Insets.xs,
                        children: <Widget>[
                          Chip(label: Text('RCODE: ${_result!.rcode}')),
                          if (_result!.protocol.isNotEmpty)
                            Chip(label: Text(_result!.protocol)),
                          if (_result!.roundTripTime.isNotEmpty)
                            Chip(label: Text(_result!.roundTripTime)),
                        ],
                      ),
                      const SizedBox(height: Insets.sm),
                      if (_result!.answers.isEmpty)
                        const Text('No answer records returned.')
                      else
                        for (final TechnitiumResolveRecord r
                            in _result!.answers)
                          ListTile(
                            contentPadding: EdgeInsets.zero,
                            title: Text('${r.type} • ${r.name}'),
                            subtitle: Text('${r.rData} (TTL ${r.ttl})'),
                          ),
                    ],
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
