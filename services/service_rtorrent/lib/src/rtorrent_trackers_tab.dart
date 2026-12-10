import 'dart:math';

import 'package:core_models/core_models.dart';
import 'package:core_ui/core_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'models/rtorrent_detail.dart';
import 'rtorrent_api.dart';
import 'rtorrent_format.dart';
import 'rtorrent_providers.dart';

/// The torrent's trackers with their health and last scrape, a switch for
/// each, and Add tracker. Counts come from optional commands, so on an older
/// rTorrent they read 0 and the announce line is left out. rTorrent cannot
/// remove a tracker, so none is offered.
class RtorrentTrackersTab extends ConsumerStatefulWidget {
  const RtorrentTrackersTab({
    required this.instance,
    required this.hash,
    required this.detail,
    required this.now,
    super.key,
  });

  final Instance instance;
  final String hash;
  final RtorrentDetail detail;

  /// Passed in so "Last announce" can be tested.
  final DateTime now;

  static String status(RtorrentTracker t) {
    if (!t.isEnabled) return 'Disabled';
    if (t.failures > 0) return 'Failing';
    if (t.successes > 0) return 'Working';
    return 'Not contacted';
  }

  @override
  ConsumerState<RtorrentTrackersTab> createState() =>
      _RtorrentTrackersTabState();
}

/// The highest tracker tier rTorrent accepts in `d.tracker.insert`.
const int _maxTier = 32;

class _RtorrentTrackersTabState extends ConsumerState<RtorrentTrackersTab> {
  /// Switches the user flipped, by index, with the value asked for. A switch
  /// shows that value until a fresh tracker list arrives, so it does not
  /// flip back while the list is being fetched again.
  final Map<int, bool> _pending = <int, bool>{};

  /// Switches whose call is still out; they cannot be flipped again yet.
  final Set<int> _inFlight = <int>{};

  @override
  void didUpdateWidget(RtorrentTrackersTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.detail, widget.detail)) {
      _pending.removeWhere((int i, bool _) => !_inFlight.contains(i));
    }
  }

  Future<bool> _try(Future<void> Function(RtorrentApi api) action) async {
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    try {
      final RtorrentApi api =
          await ref.read(rtorrentApiProvider(widget.instance).future);
      await action(api);
      return true;
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('Could not update: $e')));
      return false;
    } finally {
      if (mounted) {
        ref.invalidate(
          rtorrentDetailProvider(RtorrentDetailArgs(widget.instance, widget.hash)),
        );
      }
    }
  }

  Future<void> _toggle(int index, bool enabled) async {
    setState(() {
      _pending[index] = enabled;
      _inFlight.add(index);
    });
    final bool ok = await _try(
      (RtorrentApi api) =>
          api.setTrackerEnabled(widget.hash, index, enabled: enabled),
    );
    if (!mounted) return;
    setState(() {
      _inFlight.remove(index);
      // A refused change goes straight back to what the server has.
      if (!ok) _pending.remove(index);
    });
  }

  Future<void> _add() async {
    final String? url = await showDialog<String>(
      context: context,
      builder: (BuildContext context) => const _AddTrackerDialog(),
    );
    if (url == null || !mounted) return;
    final List<RtorrentTracker> trackers = widget.detail.trackers;
    // One tier after the highest, but rTorrent only takes tiers 0 to 32; past
    // that it joins the last one.
    final int group = trackers.isEmpty
        ? 0
        : min(
            _maxTier,
            trackers
                    .map((RtorrentTracker t) => t.group)
                    .reduce((int a, int b) => a > b ? a : b) +
                1,
          );
    await _try((RtorrentApi api) => api.addTracker(widget.hash, url, group));
  }

  @override
  Widget build(BuildContext context) {
    final Widget addButton = Center(
      child: OutlinedButton.icon(
        onPressed: _add,
        icon: const Icon(Icons.add_link),
        label: const Text('Add tracker'),
      ),
    );
    final List<RtorrentTracker> trackers = widget.detail.trackers;
    if (trackers.isEmpty) {
      return ListView(
        padding: const EdgeInsets.all(Insets.lg),
        children: <Widget>[
          const EmptyView(
            icon: Icons.dns_outlined,
            title: 'No trackers',
            message: 'This torrent announces to no trackers.',
          ),
          addButton,
        ],
      );
    }
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final TextStyle? meta =
        theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant);
    return ListView.separated(
      padding: const EdgeInsets.all(Insets.lg),
      itemCount: trackers.length + 1,
      separatorBuilder: (_, __) => const SizedBox(height: Insets.md),
      itemBuilder: (BuildContext context, int i) {
        if (i == trackers.length) return addButton;
        final RtorrentTracker t = trackers[i];
        final String s = RtorrentTrackersTab.status(t);
        final Color dot = switch (s) {
          'Working' => scheme.tertiary,
          'Failing' => scheme.error,
          _ => scheme.outline,
        };
        final bool? pending = _pending[i];
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(color: dot, shape: BoxShape.circle),
              ),
            ),
            const SizedBox(width: Insets.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(t.url, maxLines: 2, overflow: TextOverflow.ellipsis),
                  Text('$s · Tier ${t.group}', style: meta),
                  Text(
                    <String>[
                      '${t.seeds} seeds · ${t.leechers} leechers',
                      if (t.lastActivity > 0)
                        'Last announce ${rtFmtAgo(t.lastActivity, widget.now)} ago',
                    ].join(' · '),
                    style: meta,
                  ),
                ],
              ),
            ),
            const SizedBox(width: Insets.sm),
            Semantics(
              label: 'Enable ${t.url}',
              child: Switch(
                value: pending ?? t.isEnabled,
                // Held while its call is out, so a slow server cannot get the
                // same change twice.
                onChanged:
                    _inFlight.contains(i) ? null : (bool v) => _toggle(i, v),
              ),
            ),
          ],
        );
      },
    );
  }
}

/// Asks for a tracker URL; only http, https and udp trackers are accepted.
class _AddTrackerDialog extends StatefulWidget {
  const _AddTrackerDialog();

  @override
  State<_AddTrackerDialog> createState() => _AddTrackerDialogState();
}

class _AddTrackerDialogState extends State<_AddTrackerDialog> {
  final TextEditingController _url = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _url.dispose();
    super.dispose();
  }

  static bool _valid(String url) {
    final Uri? uri = Uri.tryParse(url);
    return uri != null &&
        const <String>{'http', 'https', 'udp'}.contains(uri.scheme) &&
        uri.host.isNotEmpty;
  }

  void _submit() {
    final String url = _url.text.trim();
    if (!_valid(url)) {
      setState(() => _error = 'Use an http, https or udp tracker URL.');
      return;
    }
    Navigator.of(context).pop(url);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('Add tracker'),
        content: TextField(
          controller: _url,
          autofocus: true,
          keyboardType: TextInputType.url,
          decoration: InputDecoration(
            border: const OutlineInputBorder(),
            labelText: 'Tracker URL',
            errorText: _error,
            errorMaxLines: 2,
          ),
          onSubmitted: (_) => _submit(),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(onPressed: _submit, child: const Text('Add')),
        ],
      );
}
