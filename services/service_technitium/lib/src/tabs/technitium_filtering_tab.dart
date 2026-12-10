import 'package:core_models/core_models.dart';
import 'package:core_ui/core_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/technitium_blocked_zone.dart';
import '../models/technitium_settings.dart';
import '../screens/technitium_allowed_zones_screen.dart';
import '../screens/technitium_block_lists_screen.dart';
import '../screens/technitium_blocking_mode_screen.dart';
import '../technitium_providers.dart';
import 'technitium_blocked_zones_tab.dart';

/// Sectioned Filtering hub linking to Blocked Zones, Allowed Zones,
/// Block List URLs, and Blocking Mode & Bypass configuration.
class TechnitiumFilteringTab extends ConsumerWidget {
  const TechnitiumFilteringTab({
    required this.instance,
    super.key,
  });

  final Instance instance;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme cs = theme.colorScheme;
    final AsyncValue<TechnitiumSettings> settingsAsync =
        ref.watch(technitiumSettingsProvider(instance));
    final AsyncValue<List<TechnitiumBlockedZone>> blockedAsync =
        ref.watch(technitiumBlockedZonesProvider(instance));
    final AsyncValue<List<TechnitiumBlockedZone>> allowedAsync =
        ref.watch(technitiumAllowedZonesProvider(instance));
    final TechnitiumActions actions =
        ref.read(technitiumActionsProvider(instance));

    final TechnitiumSettings? settings = settingsAsync.asData?.value;
    final int? blockedCount = blockedAsync.asData?.value.length;
    final int? allowedCount = allowedAsync.asData?.value.length;

    return EasyRefresh(
      onRefresh: () async {
        ref.invalidate(technitiumAllowedZonesProvider(instance));
        await Future.wait(<Future<void>>[
          actions.refreshSettings(),
          actions.refreshBlockedZones(),
          ref.read(technitiumAllowedZonesProvider(instance).future),
        ]);
      },
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(
          Insets.md,
          Insets.sm,
          Insets.md,
          Insets.xl,
        ),
        children: <Widget>[
          if (settings != null) ...<Widget>[
            Card(
              color: settings.enableBlocking
                  ? cs.primaryContainer
                  : cs.surfaceContainerLow,
              child: SwitchListTile(
                secondary: Icon(
                  settings.enableBlocking
                      ? Icons.shield_rounded
                      : Icons.shield_outlined,
                  color: settings.enableBlocking
                      ? cs.onPrimaryContainer
                      : cs.onSurfaceVariant,
                ),
                title: Text(
                  settings.enableBlocking
                      ? 'DNS Blocking Enabled'
                      : 'DNS Blocking Disabled',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                    color: settings.enableBlocking
                        ? cs.onPrimaryContainer
                        : cs.onSurface,
                  ),
                ),
                subtitle: Text(
                  settings.enableBlocking
                      ? '${settings.blockLists.length} active block list(s)'
                      : 'Queries are not filtered by block lists',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: settings.enableBlocking
                        ? cs.onPrimaryContainer
                        : cs.onSurfaceVariant,
                  ),
                ),
                value: settings.enableBlocking,
                onChanged: (bool value) =>
                    actions.setProtection(enabled: value),
              ),
            ),
            const SizedBox(height: Insets.md),
          ],
          const _Heading('Zones'),
          Card(
            child: Column(
              children: <Widget>[
                ListTile(
                  leading: Icon(Icons.block_rounded, color: cs.error),
                  title: const Text('Blocked zones'),
                  subtitle: Text(
                    blockedCount != null
                        ? '$blockedCount custom blocked domain(s)'
                        : 'Custom blacklist & import',
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => pushScreen<void>(
                    context,
                    TechnitiumBlockedZonesTab(instance: instance),
                  ),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: Icon(Icons.check_circle_outline, color: cs.primary),
                  title: const Text('Allowed zones'),
                  subtitle: Text(
                    allowedCount != null
                        ? '$allowedCount custom allowed domain(s)'
                        : 'Custom whitelist & import',
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => pushScreen<void>(
                    context,
                    TechnitiumAllowedZonesScreen(instance: instance),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: Insets.md),
          const _Heading('Block lists & policy'),
          Card(
            child: Column(
              children: <Widget>[
                ListTile(
                  leading: Icon(Icons.list_alt_rounded, color: cs.secondary),
                  title: const Text('Block list URLs'),
                  subtitle: Text(
                    settings != null
                        ? '${settings.blockLists.length} list(s) • update every ${settings.blockListUpdateIntervalHours}h'
                        : 'Manage block list subscriptions',
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => pushScreen<void>(
                    context,
                    TechnitiumBlockListsScreen(instance: instance),
                  ),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: Icon(Icons.tune_rounded, color: cs.tertiary),
                  title: const Text('Blocking mode & bypass'),
                  subtitle: Text(
                    settings != null
                        ? 'Mode: ${settings.blockingType} • ${settings.blockingBypassList.length} bypass entries'
                        : 'NxDomain, AnyAddress, CustomAddress, bypass list',
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => pushScreen<void>(
                    context,
                    TechnitiumBlockingModeScreen(instance: instance),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Heading extends StatelessWidget {
  const _Heading(this.title);
  final String title;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        Insets.xs,
        Insets.xs,
        Insets.xs,
        Insets.xs,
      ),
      child: Text(
        title,
        style: theme.textTheme.labelLarge?.copyWith(
          color: theme.colorScheme.primary,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}
