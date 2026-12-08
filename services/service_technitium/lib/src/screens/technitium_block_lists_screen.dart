import 'package:core_models/core_models.dart';
import 'package:core_ui/core_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/technitium_settings.dart';
import '../technitium_providers.dart';
import '../widgets/technitium_dialogs.dart';

/// Manage blocklist URLs, update interval, and force updates.
class TechnitiumBlockListsScreen extends ConsumerStatefulWidget {
  const TechnitiumBlockListsScreen({
    required this.instance,
    super.key,
  });

  final Instance instance;

  @override
  ConsumerState<TechnitiumBlockListsScreen> createState() =>
      _TechnitiumBlockListsScreenState();
}

class _TechnitiumBlockListsScreenState
    extends ConsumerState<TechnitiumBlockListsScreen> {
  bool _saving = false;
  bool _updating = false;

  /// Preset update intervals, in hours.
  static const List<int> _intervalPresets = <int>[1, 6, 12, 24, 48, 168];

  /// Presets plus the server's current value.
  ///
  /// Technitium accepts any value from 0 to 168, so a stored `0` (disabled) or
  /// `2` is valid but absent from the presets. `DropdownButton` asserts when
  /// its `value` has no matching item, so the current value must be included.
  static List<int> _intervalChoices(int current) {
    if (_intervalPresets.contains(current)) return _intervalPresets;
    return <int>[..._intervalPresets, current]..sort();
  }

  Instance get _instance => widget.instance;
  TechnitiumActions get _actions =>
      ref.read(technitiumActionsProvider(_instance));

  /// Waits for the post-save settings reload to land.
  ///
  /// `updateSettings` invalidates the provider but does not await the reload,
  /// so Riverpod keeps serving the previous value. Clearing the busy flag
  /// before the fresh settings arrive lets a second edit build on that stale
  /// snapshot and undo the first one.
  Future<void> _awaitSettingsReload() async {
    try {
      await ref.read(technitiumSettingsProvider(_instance).future);
    } on Object {
      // Surfaced through the provider's error state.
    }
  }

  Future<void> _saveUrls(List<String> urls, int intervalHours) async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      await _actions.updateSettings(<String, dynamic>{
        'blockListUrls': urls.isEmpty ? 'false' : urls.join(','),
        'blockListUpdateIntervalHours': intervalHours,
      });
      await _awaitSettingsReload();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Block lists updated')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to update block lists: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _addUrl(TechnitiumSettings settings) async {
    final String? url = await TechnitiumTextPromptDialog.show(
      context,
      title: 'Add Block List URL',
      actionLabel: 'Add',
      labelText: 'Block list URL',
      hintText: 'https://big.oisd.nl/',
      keyboardType: TextInputType.url,
    );
    if (url == null || url.isEmpty) return;
    final List<String> updated = <String>[...settings.blockLists, url];
    await _saveUrls(updated, settings.blockListUpdateIntervalHours);
  }

  Future<void> _forceUpdate() async {
    if (_updating) return;
    setState(() => _updating = true);
    try {
      await _actions.forceUpdateBlockLists();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Block lists update triggered')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to update block lists: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _updating = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme cs = theme.colorScheme;
    final AsyncValue<TechnitiumSettings> settingsAsync =
        ref.watch(technitiumSettingsProvider(_instance));

    return Scaffold(
      appBar: AppBar(
        title: const Text('Block lists'),
        actions: <Widget>[
          IconButton(
            tooltip: 'Force update block lists',
            onPressed: _updating ? null : _forceUpdate,
            icon: _updating
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: ExpressiveProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.sync_rounded),
          ),
        ],
      ),
      body: EasyRefresh(
        onRefresh: _actions.refreshSettings,
        child: settingsAsync.when(
          data: (TechnitiumSettings settings) => ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.all(Insets.md),
            children: <Widget>[
              Material(
                color: cs.surfaceContainerHigh,
                borderRadius: BorderRadius.circular(20),
                child: Padding(
                  padding: const EdgeInsets.all(Insets.md),
                  child: Row(
                    children: <Widget>[
                      Expanded(
                        child: Text(
                          'Auto-update interval',
                          style: theme.textTheme.titleSmall,
                        ),
                      ),
                      DropdownButton<int>(
                        value: settings.blockListUpdateIntervalHours,
                        underline: const SizedBox.shrink(),
                        items: _intervalChoices(
                          settings.blockListUpdateIntervalHours,
                        )
                            .map(
                              (int h) => DropdownMenuItem<int>(
                                value: h,
                                child: Text(
                                  h == 0 ? 'Disabled' : '$h hours',
                                ),
                              ),
                            )
                            .toList(),
                        onChanged: _saving
                            ? null
                            : (int? v) {
                                if (v != null) {
                                  _saveUrls(settings.blockLists, v);
                                }
                              },
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: Insets.md),
              if (settings.blockLists.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: Insets.xl),
                  child: Center(
                    child: Text(
                      'No block list URLs configured',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                  ),
                )
              else
                Material(
                  color: cs.surfaceContainerHigh,
                  borderRadius: BorderRadius.circular(20),
                  child: Column(
                    children: <Widget>[
                      for (int i = 0; i < settings.blockLists.length; i++) ...[
                        if (i > 0) const Divider(height: 1),
                        ListTile(
                          leading: Icon(Icons.link_rounded, color: cs.primary),
                          title: Text(
                            settings.blockLists[i],
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                          trailing: IconButton(
                            icon: Icon(Icons.delete_outline, color: cs.error),
                            onPressed: _saving
                                ? null
                                : () {
                                    final List<String> next =
                                        List<String>.from(settings.blockLists)
                                          ..removeAt(i);
                                    _saveUrls(
                                      next,
                                      settings.blockListUpdateIntervalHours,
                                    );
                                  },
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
            ],
          ),
          loading: () => const Center(child: ExpressiveProgressIndicator()),
          error: (Object e, _) => ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.all(Insets.lg),
            children: <Widget>[
              Center(
                child: Column(
                  children: <Widget>[
                    Text('Failed to load block lists: $e'),
                    const SizedBox(height: Insets.md),
                    OutlinedButton.icon(
                      onPressed: () =>
                          ref.invalidate(technitiumSettingsProvider(_instance)),
                      icon: const Icon(Icons.refresh),
                      label: const Text('Retry'),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
      floatingActionButton: settingsAsync.hasValue
          ? FloatingActionButton.extended(
              heroTag: 'technitium-add-blocklist',
              onPressed:
                  _saving ? null : () => _addUrl(settingsAsync.requireValue),
              icon: const Icon(Icons.add),
              label: const Text('Add URL'),
            )
          : null,
    );
  }
}
