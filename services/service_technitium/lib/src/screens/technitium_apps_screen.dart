import 'package:core_models/core_models.dart';
import 'package:core_ui/core_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/technitium_app.dart';
import '../technitium_api.dart';
import '../technitium_errors.dart';
import '../technitium_providers.dart';
import '../widgets/technitium_dialogs.dart';

/// DNS Apps & App Store management screen.
class TechnitiumAppsScreen extends ConsumerWidget {
  const TechnitiumAppsScreen({
    required this.instance,
    super.key,
  });

  final Instance instance;

  Future<void> _editConfig(
    BuildContext context,
    WidgetRef ref,
    TechnitiumApp app,
  ) async {
    final TechnitiumApi api =
        await ref.read(technitiumApiProvider(instance).future);
    final TechnitiumActions actions =
        ref.read(technitiumActionsProvider(instance));

    // Never open the editor when the current config could not be read: saving
    // an empty box would overwrite the app's real configuration.
    final String initial;
    try {
      initial = await api.getAppConfig(app.name);
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Could not load config for ${app.name}: '
              '${describeTechnitiumError(e)}',
            ),
          ),
        );
      }
      return;
    }
    if (!context.mounted) return;

    final String? updated = await TechnitiumTextPromptDialog.show(
      context,
      title: '${app.name} Config',
      hintText: 'JSON configuration',
      initialValue: initial,
      maxLines: 10,
      trim: false,
      requireNonEmpty: false,
    );
    if (updated == null) return;
    try {
      await actions.setAppConfig(name: app.name, config: updated);
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Updated config for ${app.name}')),
        );
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Failed to update config for ${app.name}: '
              '${describeTechnitiumError(e)}',
            ),
          ),
        );
      }
    }
  }

  Future<void> _uninstallApp(
    BuildContext context,
    WidgetRef ref,
    TechnitiumApp app,
  ) async {
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        title: const Text('Uninstall DNS App?'),
        content: Text('Uninstall "${app.name}" from this Technitium server?'),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Uninstall'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await ref
          .read(technitiumActionsProvider(instance))
          .uninstallApp(app.name);
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Uninstalled ${app.name}')),
        );
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to uninstall ${app.name}: $e')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    final AsyncValue<List<TechnitiumApp>> appsAsync =
        ref.watch(technitiumAppsProvider(instance));
    final AsyncValue<List<TechnitiumStoreApp>> storeAsync =
        ref.watch(technitiumStoreAppsProvider(instance));
    final TechnitiumActions actions =
        ref.read(technitiumActionsProvider(instance));

    return Scaffold(
      appBar: AppBar(title: const Text('DNS Apps')),
      body: EasyRefresh(
        onRefresh: () async {
          ref.invalidate(technitiumAppsProvider(instance));
          ref.invalidate(technitiumStoreAppsProvider(instance));
        },
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(Insets.md),
          children: <Widget>[
            Text(
              'Installed Apps',
              style: Theme.of(context).textTheme.titleSmall?.copyWith(
                    color: cs.primary,
                    fontWeight: FontWeight.w600,
                  ),
            ),
            const SizedBox(height: Insets.xs),
            appsAsync.when(
              data: (List<TechnitiumApp> apps) {
                if (apps.isEmpty) {
                  return const Card(
                    child: ListTile(title: Text('No DNS apps installed')),
                  );
                }
                return Card(
                  child: Column(
                    children: <Widget>[
                      for (int i = 0; i < apps.length; i++) ...<Widget>[
                        if (i > 0) const Divider(height: 1),
                        ListTile(
                          title: Text(apps[i].name),
                          subtitle: Text('v${apps[i].version}'),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: <Widget>[
                              IconButton(
                                tooltip: 'Edit config',
                                icon: const Icon(Icons.tune),
                                onPressed: () =>
                                    _editConfig(context, ref, apps[i]),
                              ),
                              IconButton(
                                tooltip: 'Uninstall',
                                icon: Icon(
                                  Icons.delete_outline,
                                  color: cs.error,
                                ),
                                onPressed: () =>
                                    _uninstallApp(context, ref, apps[i]),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ],
                  ),
                );
              },
              loading: () => const Center(child: ExpressiveProgressIndicator()),
              error: (Object e, _) => Text('Failed to load apps: $e'),
            ),
            const SizedBox(height: Insets.lg),
            Text(
              'DNS App Store',
              style: Theme.of(context).textTheme.titleSmall?.copyWith(
                    color: cs.primary,
                    fontWeight: FontWeight.w600,
                  ),
            ),
            const SizedBox(height: Insets.xs),
            storeAsync.when(
              data: (List<TechnitiumStoreApp> storeApps) {
                if (storeApps.isEmpty) {
                  return const Card(
                    child: ListTile(title: Text('No store apps available')),
                  );
                }
                return Card(
                  child: Column(
                    children: <Widget>[
                      for (int i = 0; i < storeApps.length; i++) ...<Widget>[
                        if (i > 0) const Divider(height: 1),
                        ListTile(
                          title: Text(storeApps[i].name),
                          subtitle: Text(
                            '${storeApps[i].version} • ${storeApps[i].description}',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                          trailing: storeApps[i].installed &&
                                  !storeApps[i].updateAvailable
                              ? const Chip(label: Text('Installed'))
                              : FilledButton.tonal(
                                  onPressed: () => actions.installOrUpdateApp(
                                    name: storeApps[i].name,
                                    url: storeApps[i].url,
                                    update: storeApps[i].updateAvailable,
                                  ),
                                  child: Text(
                                    storeApps[i].updateAvailable
                                        ? 'Update'
                                        : 'Install',
                                  ),
                                ),
                        ),
                      ],
                    ],
                  ),
                );
              },
              loading: () => const Center(child: ExpressiveProgressIndicator()),
              error: (Object e, _) => Text('Failed to load store apps: $e'),
            ),
          ],
        ),
      ),
    );
  }
}
