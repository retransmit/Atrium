import 'package:core_models/core_models.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'models/qbit_torrent.dart';
import 'qbittorrent_providers.dart';

class QbittorrentFilterDrawer extends ConsumerWidget {
  const QbittorrentFilterDrawer({required this.instance, super.key});
  final Instance instance;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final QbitFiltersConfig filters = ref.watch(qbitFiltersProvider(instance));
    final String? statusFilter = filters.status;
    final String? categoryFilter = filters.category;
    final String? tagFilter = filters.tag;
    final String? trackerFilter = filters.tracker;

    final AsyncValue<List<String>> categoriesAsync =
        ref.watch(qbitCategoriesProvider(instance));
    final AsyncValue<List<String>> tagsAsync =
        ref.watch(qbitTagsProvider(instance));
    final AsyncValue<List<QbitTorrent>> rawTorrentsAsync =
        ref.watch(qbitRawTorrentsProvider(instance));

    int getStatusCount(String status, List<QbitTorrent> torrents) {
      return torrents
          .where((QbitTorrent t) => qbitStatusMatches(status, t))
          .length;
    }

    int getCategoryCount(String category, List<QbitTorrent> torrents) {
      if (category == 'uncategorized') {
        return torrents.where((t) => t.category.isEmpty).length;
      }
      return torrents.where((t) => t.category == category).length;
    }

    int getTagCount(String tag, List<QbitTorrent> torrents) {
      return torrents.where((QbitTorrent t) => qbitTagMatches(tag, t)).length;
    }

    int getTrackerCount(String tracker, List<QbitTorrent> torrents) {
      return torrents
          .where((QbitTorrent t) => qbitTrackerMatches(tracker, t))
          .length;
    }

    /// Tracker hosts present in the current list, busiest first so the
    /// trackers holding most of the library stay near the top.
    List<String> trackerHosts(List<QbitTorrent> torrents) {
      final Map<String, int> counts = <String, int>{};
      for (final QbitTorrent t in torrents) {
        final String host = qbitTrackerHost(t.tracker);
        if (host.isEmpty) continue;
        counts[host] = (counts[host] ?? 0) + 1;
      }
      return counts.keys.toList()
        ..sort((String a, String b) {
          final int byCount = counts[b]!.compareTo(counts[a]!);
          return byCount != 0 ? byCount : a.compareTo(b);
        });
    }

    return Drawer(
      child: rawTorrentsAsync.when(
        data: (torrents) {
          return ListView(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(28, 24, 28, 16),
                child: Text(
                  'Filters',
                  style: Theme.of(context).textTheme.titleSmall,
                ),
              ),
              ExpansionTile(
                initiallyExpanded: true,
                title: const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 12.0),
                  child: Text('Status'),
                ),
                shape: const Border(),
                collapsedShape: const Border(),
                children: [
                  _FilterTile(
                    title: 'All',
                    count: torrents.length,
                    icon: Icons.filter_alt,
                    isSelected: statusFilter == null || statusFilter == 'all',
                    onTap: () {
                      ref
                          .read(qbitFiltersProvider(instance).notifier)
                          .setStatus('all');
                    },
                  ),
                  _FilterTile(
                    title: 'Active',
                    count: getStatusCount('active', torrents),
                    icon: Icons.sync,
                    isSelected: statusFilter == 'active',
                    onTap: () {
                      ref
                          .read(qbitFiltersProvider(instance).notifier)
                          .setStatus('active');
                    },
                  ),
                  _FilterTile(
                    title: 'Downloading',
                    count: getStatusCount('downloading', torrents),
                    icon: Icons.download,
                    isSelected: statusFilter == 'downloading',
                    onTap: () {
                      ref
                          .read(qbitFiltersProvider(instance).notifier)
                          .setStatus('downloading');
                    },
                  ),
                  _FilterTile(
                    title: 'Seeding',
                    count: getStatusCount('seeding', torrents),
                    icon: Icons.upload,
                    isSelected: statusFilter == 'seeding',
                    onTap: () {
                      ref
                          .read(qbitFiltersProvider(instance).notifier)
                          .setStatus('seeding');
                    },
                  ),
                  _FilterTile(
                    title: 'Stopped',
                    count: getStatusCount('stopped', torrents),
                    icon: Icons.stop,
                    isSelected: statusFilter == 'stopped',
                    onTap: () {
                      ref
                          .read(qbitFiltersProvider(instance).notifier)
                          .setStatus('stopped');
                    },
                  ),
                  _FilterTile(
                    title: 'Completed',
                    count: getStatusCount('completed', torrents),
                    icon: Icons.check,
                    isSelected: statusFilter == 'completed',
                    onTap: () {
                      ref
                          .read(qbitFiltersProvider(instance).notifier)
                          .setStatus('completed');
                    },
                  ),
                  _FilterTile(
                    title: 'Errored',
                    count: getStatusCount('errored', torrents),
                    icon: Icons.error_outline,
                    isSelected: statusFilter == 'errored',
                    onTap: () {
                      ref
                          .read(qbitFiltersProvider(instance).notifier)
                          .setStatus('errored');
                    },
                  ),
                ],
              ),
              ExpansionTile(
                initiallyExpanded: true,
                title: const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 12.0),
                  child: Text('Category'),
                ),
                shape: const Border(),
                collapsedShape: const Border(),
                children: [
                  _FilterTile(
                    title: 'All Categories',
                    count: torrents.length,
                    icon: Icons.folder_copy,
                    isSelected: categoryFilter == null,
                    onTap: () {
                      ref
                          .read(qbitFiltersProvider(instance).notifier)
                          .setCategory(null);
                    },
                  ),
                  _FilterTile(
                    title: 'Uncategorized',
                    count: getCategoryCount('uncategorized', torrents),
                    icon: Icons.folder_open,
                    isSelected: categoryFilter == 'uncategorized',
                    onTap: () {
                      ref
                          .read(qbitFiltersProvider(instance).notifier)
                          .setCategory('uncategorized');
                    },
                  ),
                  ...categoriesAsync.maybeWhen(
                    data: (categories) => categories.map(
                      (cat) => _FilterTile(
                        title: cat,
                        count: getCategoryCount(cat, torrents),
                        icon: Icons.folder,
                        isSelected: categoryFilter == cat,
                        onTap: () {
                          ref
                              .read(qbitFiltersProvider(instance).notifier)
                              .setCategory(cat);
                        },
                      ),
                    ),
                    orElse: () => [],
                  ),
                ],
              ),
              ExpansionTile(
                initiallyExpanded: true,
                title: const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 12.0),
                  child: Text('Tags'),
                ),
                shape: const Border(),
                collapsedShape: const Border(),
                children: [
                  _FilterTile(
                    title: 'All Tags',
                    count: torrents.length,
                    icon: Icons.sell,
                    isSelected: tagFilter == null,
                    onTap: () {
                      ref
                          .read(qbitFiltersProvider(instance).notifier)
                          .setTag(null);
                    },
                  ),
                  _FilterTile(
                    title: 'Untagged',
                    count: getTagCount('untagged', torrents),
                    icon: Icons.label_off,
                    isSelected: tagFilter == 'untagged',
                    onTap: () {
                      ref
                          .read(qbitFiltersProvider(instance).notifier)
                          .setTag('untagged');
                    },
                  ),
                  ...tagsAsync.maybeWhen(
                    data: (tags) => tags.map(
                      (tag) => _FilterTile(
                        title: tag,
                        count: getTagCount(tag, torrents),
                        icon: Icons.label,
                        isSelected: tagFilter == tag,
                        onTap: () {
                          ref
                              .read(qbitFiltersProvider(instance).notifier)
                              .setTag(tag);
                        },
                      ),
                    ),
                    orElse: () => [],
                  ),
                ],
              ),
              ExpansionTile(
                initiallyExpanded: true,
                title: const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 12.0),
                  child: Text('Trackers'),
                ),
                shape: const Border(),
                collapsedShape: const Border(),
                children: [
                  _FilterTile(
                    title: 'All Trackers',
                    count: torrents.length,
                    icon: Icons.dns,
                    isSelected: trackerFilter == null,
                    onTap: () {
                      ref
                          .read(qbitFiltersProvider(instance).notifier)
                          .setTracker(null);
                    },
                  ),
                  if (getTrackerCount('none', torrents) > 0)
                    _FilterTile(
                      title: 'No working tracker',
                      count: getTrackerCount('none', torrents),
                      icon: Icons.cloud_off,
                      isSelected: trackerFilter == 'none',
                      onTap: () {
                        ref
                            .read(qbitFiltersProvider(instance).notifier)
                            .setTracker('none');
                      },
                    ),
                  ...trackerHosts(torrents).map(
                    (String host) => _FilterTile(
                      title: host,
                      count: getTrackerCount(host, torrents),
                      icon: Icons.dns_outlined,
                      isSelected: trackerFilter == host,
                      onTap: () {
                        ref
                            .read(qbitFiltersProvider(instance).notifier)
                            .setTracker(host);
                      },
                    ),
                  ),
                ],
              ),
            ],
          );
        },
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, s) => Center(child: Text('Error: $e')),
      ),
    );
  }
}

class _FilterTile extends StatelessWidget {
  const _FilterTile({
    required this.title,
    required this.count,
    required this.icon,
    required this.isSelected,
    required this.onTap,
  });

  final String title;
  final int count;
  final IconData icon;
  final bool isSelected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12.0),
      child: ListTile(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(100)),
        leading: Icon(icon),
        title: Text(
          '$title ($count)',
          style: TextStyle(fontWeight: isSelected ? FontWeight.bold : null),
        ),
        onTap: onTap,
        selected: isSelected,
        selectedColor: Theme.of(context).colorScheme.onSecondaryContainer,
        selectedTileColor: Theme.of(context).colorScheme.secondaryContainer,
      ),
    );
  }
}
