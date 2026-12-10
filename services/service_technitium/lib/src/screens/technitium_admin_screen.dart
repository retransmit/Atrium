import 'package:core_models/core_models.dart';
import 'package:core_ui/core_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/technitium_admin.dart';
import '../models/technitium_settings.dart';
import '../technitium_providers.dart';

/// Server Admin screen: version/updates, cluster status, active sessions, and stats reset.
class TechnitiumAdminScreen extends ConsumerWidget {
  const TechnitiumAdminScreen({
    required this.instance,
    super.key,
  });

  final Instance instance;

  Future<void> _revokeSession(
    BuildContext context,
    WidgetRef ref,
    TechnitiumSessionInfo session,
  ) async {
    final String label = session.tokenName.isNotEmpty
        ? '${session.username} (${session.tokenName})'
        : session.username;
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        title: const Text('Revoke Session?'),
        content: Text(
          'Revoke active session/token for $label? '
          'Any client using it will lose access.',
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Revoke'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await ref
          .read(technitiumActionsProvider(instance))
          .deleteSession(session.partialToken);
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Revoked session for $label')),
        );
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to revoke session: $e')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    final AsyncValue<TechnitiumSettings> settingsAsync =
        ref.watch(technitiumSettingsProvider(instance));
    final AsyncValue<TechnitiumUpdateInfo> updateAsync =
        ref.watch(technitiumUpdateCheckProvider(instance));
    final AsyncValue<TechnitiumClusterState> clusterAsync =
        ref.watch(technitiumClusterStateProvider(instance));
    final AsyncValue<List<TechnitiumSessionInfo>> sessionsAsync =
        ref.watch(technitiumSessionsProvider(instance));
    final TechnitiumActions actions =
        ref.read(technitiumActionsProvider(instance));

    return Scaffold(
      appBar: AppBar(title: const Text('Server & Admin')),
      body: EasyRefresh(
        onRefresh: () async {
          ref.invalidate(technitiumUpdateCheckProvider(instance));
          ref.invalidate(technitiumClusterStateProvider(instance));
          ref.invalidate(technitiumSessionsProvider(instance));
          await actions.refreshSettings();
        },
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(Insets.md),
          children: <Widget>[
            Card(
              child: Column(
                children: <Widget>[
                  settingsAsync.maybeWhen(
                    data: (TechnitiumSettings s) => ListTile(
                      leading: const Icon(Icons.dns_outlined),
                      title: Text(
                        s.dnsServerDomain.isNotEmpty
                            ? s.dnsServerDomain
                            : 'Technitium DNS Server',
                      ),
                      subtitle: Text(
                        s.version.isNotEmpty
                            ? 'Version ${s.version}'
                            : 'Connected',
                      ),
                    ),
                    orElse: () => const SizedBox.shrink(),
                  ),
                  updateAsync.when(
                    data: (TechnitiumUpdateInfo u) => ListTile(
                      leading: Icon(
                        u.updateAvailable
                            ? Icons.system_update_alt
                            : Icons.check_circle_outline,
                        color: u.updateAvailable ? cs.primary : cs.secondary,
                      ),
                      title: Text(
                        u.updateAvailable
                            ? 'Update Available: ${u.updateVersion}'
                            : 'Up to Date (${u.currentVersion})',
                      ),
                      subtitle:
                          u.updateTitle.isNotEmpty ? Text(u.updateTitle) : null,
                    ),
                    loading: () => const ListTile(
                      title: Text('Checking for updates...'),
                    ),
                    error: (Object e, _) => ListTile(
                      title: Text('Update check failed: $e'),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: Insets.md),
            Text(
              'Cluster',
              style: Theme.of(context).textTheme.titleSmall?.copyWith(
                    color: cs.primary,
                    fontWeight: FontWeight.w600,
                  ),
            ),
            const SizedBox(height: Insets.xs),
            clusterAsync.when(
              data: (TechnitiumClusterState c) => Card(
                child: Column(
                  children: <Widget>[
                    ListTile(
                      title: Text(
                        c.clusterInitialized
                            ? 'Cluster: ${c.clusterDomain}'
                            : 'Standalone Server (No Cluster)',
                      ),
                      subtitle: Text('${c.nodes.length} node(s)'),
                      trailing: c.clusterInitialized
                          ? TextButton(
                              onPressed: actions.resyncCluster,
                              child: const Text('Resync'),
                            )
                          : null,
                    ),
                    for (final TechnitiumClusterNode n in c.nodes)
                      ListTile(
                        dense: true,
                        title: Text('${n.name} (${n.type})'),
                        subtitle: Text('${n.state} • ${n.version}'),
                      ),
                  ],
                ),
              ),
              loading: () => const Center(child: ExpressiveProgressIndicator()),
              error: (Object e, _) => Text('Cluster status unavailable: $e'),
            ),
            const SizedBox(height: Insets.md),
            Text(
              'Active Sessions',
              style: Theme.of(context).textTheme.titleSmall?.copyWith(
                    color: cs.primary,
                    fontWeight: FontWeight.w600,
                  ),
            ),
            const SizedBox(height: Insets.xs),
            sessionsAsync.when(
              data: (List<TechnitiumSessionInfo> sessions) {
                if (sessions.isEmpty) {
                  return const Card(
                    child: ListTile(title: Text('No active sessions')),
                  );
                }
                return Card(
                  child: Column(
                    children: <Widget>[
                      for (int i = 0; i < sessions.length; i++) ...<Widget>[
                        if (i > 0) const Divider(height: 1),
                        ListTile(
                          title: Text(
                            sessions[i].tokenName.isNotEmpty
                                ? '${sessions[i].username} • ${sessions[i].tokenName}'
                                : sessions[i].username,
                          ),
                          subtitle: Text(
                            '${sessions[i].type} • ${sessions[i].lastSeenRemoteAddress}',
                          ),
                          trailing: sessions[i].isCurrentSession
                              ? const Chip(label: Text('Current'))
                              : IconButton(
                                  tooltip: 'Revoke session',
                                  icon: Icon(
                                    Icons.logout,
                                    color: cs.error,
                                  ),
                                  onPressed: () => _revokeSession(
                                    context,
                                    ref,
                                    sessions[i],
                                  ),
                                ),
                        ),
                      ],
                    ],
                  ),
                );
              },
              loading: () => const Center(child: ExpressiveProgressIndicator()),
              error: (Object e, _) => Text('Failed to load sessions: $e'),
            ),
            const SizedBox(height: Insets.lg),
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(foregroundColor: cs.error),
              onPressed: () async {
                final bool? ok = await showDialog<bool>(
                  context: context,
                  builder: (BuildContext ctx) => AlertDialog(
                    title: const Text('Clear All Statistics?'),
                    content: const Text(
                      'This permanently deletes all dashboard query statistics.',
                    ),
                    actions: <Widget>[
                      TextButton(
                        onPressed: () => Navigator.of(ctx).pop(false),
                        child: const Text('Cancel'),
                      ),
                      FilledButton(
                        onPressed: () => Navigator.of(ctx).pop(true),
                        child: const Text('Clear'),
                      ),
                    ],
                  ),
                );
                if (ok == true) {
                  await actions.deleteAllStats();
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('Cleared all statistics')),
                    );
                  }
                }
              },
              icon: const Icon(Icons.delete_forever_outlined),
              label: const Text('Clear All Statistics'),
            ),
          ],
        ),
      ),
    );
  }
}
