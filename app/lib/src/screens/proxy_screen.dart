import 'package:core_models/core_models.dart';
import 'package:core_networking/core_networking.dart';
import 'package:core_profile/core_profile.dart';
import 'package:core_ui/core_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../proxy.dart';

/// Settings > Network > Proxy: a SOCKS5 or HTTP proxy that services with
/// "Use proxy" on send their external URL through.
class ProxyScreen extends ConsumerStatefulWidget {
  const ProxyScreen({super.key});

  @override
  ConsumerState<ProxyScreen> createState() => _ProxyScreenState();
}

class _ProxyScreenState extends ConsumerState<ProxyScreen> {
  final GlobalKey<FormState> _form = GlobalKey<FormState>();
  final TextEditingController _host = TextEditingController();
  final TextEditingController _port = TextEditingController();
  final TextEditingController _username = TextEditingController();
  final TextEditingController _password = TextEditingController();
  ProxyType _type = ProxyType.socks5;
  bool _busy = false;
  String? _error;
  String? _testResult;

  @override
  void initState() {
    super.initState();
    final ProxySettings? saved = ref.read(proxySettingsProvider);
    if (saved != null) {
      _type = saved.type;
      _host.text = saved.host;
      _port.text = '${saved.port}';
      _username.text = saved.username ?? '';
      _password.text = saved.password ?? '';
    }
  }

  @override
  void dispose() {
    _host.dispose();
    _port.dispose();
    _username.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() {
      _error = null;
      _testResult = null;
    });
    if (!_form.currentState!.validate()) return;
    final String username = _username.text;
    final ProxySettings settings = ProxySettings(
      type: _type,
      host: _host.text.trim(),
      port: int.parse(_port.text.trim()),
      username: username.isEmpty ? null : username,
      password: username.isEmpty ? null : _password.text,
    );
    final String? problem = settings.credentialsProblem;
    if (problem != null) {
      setState(() => _error = problem);
      return;
    }
    await _run(
      () => ref.read(proxySettingsProvider.notifier).save(settings),
      'Could not save the proxy. Try again.',
    );
  }

  Future<void> _remove() => _run(
        () => ref.read(proxySettingsProvider.notifier).remove(),
        'Could not remove the proxy. Try again.',
      );

  Future<void> _test() async {
    setState(() {
      _busy = true;
      _testResult = null;
    });
    final List<Instance> instances =
        ref.read(activeProfileProvider)?.instances ?? const <Instance>[];
    final String result =
        await ref.read(proxySettingsProvider.notifier).test(instances);
    if (mounted) {
      setState(() {
        _busy = false;
        _testResult = result;
      });
    }
  }

  Future<void> _run(Future<void> Function() action, String failure) async {
    setState(() {
      _busy = true;
      _error = null;
      _testResult = null;
    });
    try {
      await action();
    } on Object {
      _error = failure;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ProxySettings? saved = ref.watch(proxySettingsProvider);
    final ThemeData theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Proxy')),
      body: Form(
        key: _form,
        child: ListView(
          padding: Insets.pageH.add(const EdgeInsets.symmetric(vertical: 16)),
          children: <Widget>[
            const Text(
              "For services you reach through a local proxy, like TailSocks' "
              'SOCKS5 proxy for a tailnet while another app uses the VPN '
              'slot. Only the external URL of services with "Use proxy" on '
              'goes through it.',
            ),
            const SizedBox(height: Insets.lg),
            SegmentedButton<ProxyType>(
              segments: const <ButtonSegment<ProxyType>>[
                ButtonSegment<ProxyType>(
                  value: ProxyType.socks5,
                  label: Text('SOCKS5'),
                ),
                ButtonSegment<ProxyType>(
                  value: ProxyType.http,
                  label: Text('HTTP'),
                ),
              ],
              selected: <ProxyType>{_type},
              onSelectionChanged: (Set<ProxyType> s) =>
                  setState(() => _type = s.single),
            ),
            const SizedBox(height: Insets.md),
            TextFormField(
              controller: _host,
              decoration: const InputDecoration(
                border: OutlineInputBorder(),
                labelText: 'Host',
                hintText: '127.0.0.1',
              ),
              keyboardType: TextInputType.url,
              autocorrect: false,
              validator: (String? v) => ProxySettings(
                type: _type,
                host: (v ?? '').trim(),
                port: 1,
              ).hostProblem,
            ),
            const SizedBox(height: Insets.md),
            TextFormField(
              controller: _port,
              decoration: InputDecoration(
                border: const OutlineInputBorder(),
                labelText: 'Port',
                hintText: _type == ProxyType.socks5 ? '48115' : null,
              ),
              keyboardType: TextInputType.number,
              validator: (String? v) {
                final int? port = int.tryParse((v ?? '').trim());
                return port == null || port < 1 || port > 65535
                    ? 'Enter a port from 1 to 65535'
                    : null;
              },
            ),
            const SizedBox(height: Insets.md),
            TextFormField(
              controller: _username,
              decoration: const InputDecoration(
                border: OutlineInputBorder(),
                labelText: 'Username (optional)',
              ),
              autocorrect: false,
            ),
            const SizedBox(height: Insets.md),
            TextFormField(
              controller: _password,
              decoration: const InputDecoration(
                border: OutlineInputBorder(),
                labelText: 'Password',
              ),
              obscureText: true,
              autocorrect: false,
            ),
            const SizedBox(height: Insets.lg),
            Wrap(
              spacing: Insets.md,
              runSpacing: Insets.sm,
              children: <Widget>[
                FilledButton(
                  onPressed: _busy ? null : _save,
                  child: const Text('Save'),
                ),
                if (saved != null) ...<Widget>[
                  OutlinedButton(
                    onPressed: _busy ? null : _test,
                    child: const Text('Test proxy'),
                  ),
                  TextButton(
                    onPressed: _busy ? null : _remove,
                    child: const Text('Remove'),
                  ),
                ],
              ],
            ),
            if (_error != null) ...<Widget>[
              const SizedBox(height: Insets.md),
              Text(_error!, style: TextStyle(color: theme.colorScheme.error)),
            ],
            if (_testResult != null) ...<Widget>[
              const SizedBox(height: Insets.md),
              Text(_testResult!),
            ],
            const SizedBox(height: Insets.lg),
            Text(
              'Kept on this phone, not in profile exports. Turn on "Use '
              'proxy" on each service that needs it. If the proxy is not '
              'running, those services show as offline.',
              style: theme.textTheme.bodySmall,
            ),
          ],
        ),
      ),
    );
  }
}
