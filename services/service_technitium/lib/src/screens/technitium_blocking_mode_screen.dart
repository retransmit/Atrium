import 'package:core_models/core_models.dart';
import 'package:core_ui/core_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/technitium_settings.dart';
import '../technitium_providers.dart';

/// Edit blocking type, custom blocking addresses, TTL, and bypass list.
class TechnitiumBlockingModeScreen extends ConsumerStatefulWidget {
  const TechnitiumBlockingModeScreen({
    required this.instance,
    super.key,
  });

  final Instance instance;

  @override
  ConsumerState<TechnitiumBlockingModeScreen> createState() =>
      _TechnitiumBlockingModeScreenState();
}

class _TechnitiumBlockingModeScreenState
    extends ConsumerState<TechnitiumBlockingModeScreen> {
  final TextEditingController _ttlController = TextEditingController();
  final TextEditingController _customAddrsController = TextEditingController();
  final TextEditingController _bypassController = TextEditingController();
  String? _blockingType;
  bool? _allowTxtReport;
  bool _initialized = false;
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

  Instance get _instance => widget.instance;
  TechnitiumActions get _actions =>
      ref.read(technitiumActionsProvider(_instance));

  @override
  void dispose() {
    _ttlController.dispose();
    _customAddrsController.dispose();
    _bypassController.dispose();
    super.dispose();
  }

  /// Seeds the form once, and only from a settled successful value.
  ///
  /// Riverpod keeps serving the previous value while a refresh is in flight,
  /// so seeding from a loading state would capture the *old* settings and then
  /// ignore the fresh ones - letting a later Save write the stale values back.
  void _syncFrom(AsyncValue<TechnitiumSettings> async) {
    if (_initialized) return;
    if (async is! AsyncData<TechnitiumSettings>) return;
    _initialized = true;
    _applySettings(async.value);
  }

  /// Writes [s] into the controls without touching [_initialized].
  void _applySettings(TechnitiumSettings s) {
    _blockingType = s.blockingType;
    _allowTxtReport = s.allowTxtBlockingReport;
    _ttlController.text = '${s.blockingAnswerTtl}';
    _customAddrsController.text = s.customBlockingAddresses.join(', ');
    _bypassController.text = s.blockingBypassList.join('\n');
  }

  /// Marks the form dirty from a control's change callback.
  void _markDirty() {
    _editGeneration++;
    if (_dirty) return;
    _dirty = true;
  }

  Future<void> _save() async {
    if (_saving || !_initialized) return;
    final int generation = _editGeneration;
    setState(() => _saving = true);
    try {
      final int ttl = int.tryParse(_ttlController.text.trim()) ?? 30;
      final List<String> customAddrs = _customAddrsController.text
          .split(RegExp(r'[,\r\n]+'))
          .map((String s) => s.trim())
          .where((String s) => s.isNotEmpty)
          .toList();
      final List<String> bypass = _bypassController.text
          .split(RegExp(r'[,\r\n]+'))
          .map((String s) => s.trim())
          .where((String s) => s.isNotEmpty)
          .toList();
      await _actions.updateSettings(<String, dynamic>{
        'blockingType': _blockingType ?? 'NxDomain',
        'blockingAnswerTtl': ttl,
        'allowTxtBlockingReport': _allowTxtReport ?? false,
        'customBlockingAddresses':
            customAddrs.isEmpty ? 'false' : customAddrs.join(','),
        'blockingBypassList': bypass.isEmpty ? 'false' : bypass.join(','),
      });
      if (mounted) {
        // These edits are now on the server, so a later refresh may adopt
        // whatever the server holds instead of being blocked by this flag -
        // but only if nothing was typed while the save was in flight.
        if (_editGeneration == generation) {
          setState(() => _dirty = false);
        }
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Blocking mode saved')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to save blocking mode: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme cs = theme.colorScheme;
    final AsyncValue<TechnitiumSettings> settingsAsync =
        ref.watch(technitiumSettingsProvider(_instance));
    // Seed before the AppBar reads `_initialized`; the body builds too late.
    _syncFrom(settingsAsync);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Blocking mode'),
        actions: <Widget>[
          TextButton(
            onPressed: _saving || !_initialized ? null : _save,
            child: _saving
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: ExpressiveProgressIndicator(strokeWidth: 2),
                  )
                : const Text('Save'),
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
                Material(
                  color: cs.surfaceContainerHigh,
                  borderRadius: BorderRadius.circular(20),
                  child: Padding(
                    padding: const EdgeInsets.all(Insets.lg),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          'Response Type',
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: Insets.sm),
                        Wrap(
                          spacing: Insets.xs,
                          runSpacing: Insets.xs,
                          children: <String>[
                            'NxDomain',
                            'AnyAddress',
                            'CustomAddress',
                          ].map((String type) {
                            return ChoiceChip(
                              label: Text(type),
                              selected: _blockingType == type,
                              onSelected: _refreshing
                                  ? null
                                  : (_) {
                                      _markDirty();
                                      setState(() => _blockingType = type);
                                    },
                            );
                          }).toList(),
                        ),
                        const SizedBox(height: Insets.md),
                        TextField(
                          controller: _ttlController,
                          enabled: !_refreshing,
                          onChanged: (_) => _markDirty(),
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                            border: OutlineInputBorder(),
                            labelText: 'Blocking Answer TTL (seconds)',
                          ),
                        ),
                        if (_blockingType == 'CustomAddress') ...<Widget>[
                          const SizedBox(height: Insets.md),
                          TextField(
                            controller: _customAddrsController,
                            enabled: !_refreshing,
                            onChanged: (_) => _markDirty(),
                            decoration: const InputDecoration(
                              border: OutlineInputBorder(),
                              labelText: 'Custom Blocking Addresses',
                              hintText: '127.0.0.1, ::1',
                            ),
                          ),
                        ],
                        const SizedBox(height: Insets.sm),
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          title: const Text('TXT Blocking Report'),
                          subtitle: const Text(
                            'Include blocking reason in TXT record for blocked queries',
                          ),
                          value: _allowTxtReport ?? false,
                          onChanged: _refreshing
                              ? null
                              : (bool v) {
                                  _markDirty();
                                  setState(() => _allowTxtReport = v);
                                },
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: Insets.md),
                Material(
                  color: cs.surfaceContainerHigh,
                  borderRadius: BorderRadius.circular(20),
                  child: Padding(
                    padding: const EdgeInsets.all(Insets.lg),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          'Blocking Bypass List',
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: Insets.xs),
                        Text(
                          'IP addresses, CIDR subnets, or domains exempted from blocking (one per line).',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(height: Insets.sm),
                        TextField(
                          controller: _bypassController,
                          enabled: !_refreshing,
                          onChanged: (_) => _markDirty(),
                          maxLines: 5,
                          decoration: const InputDecoration(
                            border: OutlineInputBorder(),
                            hintText: '192.168.1.50\n10.0.0.0/24',
                          ),
                        ),
                      ],
                    ),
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
              Center(child: Text('Failed to load settings: $e')),
            ],
          ),
        ),
      ),
    );
  }
}
