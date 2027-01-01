import 'dart:async';

import 'package:core_models/core_models.dart';
import 'package:core_networking/core_networking.dart';
import 'package:core_ui/core_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'digarr_api.dart';
import 'digarr_providers.dart';
import 'models/digarr_models.dart';
import 'widgets/digarr_recommendation_card.dart';
import 'widgets/digarr_scan_card.dart';

/// Digarr's pending recommendations with approve and reject, under a card
/// that shows and starts scans. Rendered inside the app's generic service
/// scaffold.
class DigarrHome extends ConsumerStatefulWidget {
  const DigarrHome({required this.instance, super.key});

  final Instance instance;

  @override
  ConsumerState<DigarrHome> createState() => _DigarrHomeState();
}

class _DigarrHomeState extends ConsumerState<DigarrHome> {
  bool _loadingMore = false;
  bool _startingScan = false;

  /// Set when a scan was started here, so one that ends before the first
  /// look at its status still refreshes the list.
  bool _expectingScan = false;

  Instance get _instance => widget.instance;

  @override
  void initState() {
    super.initState();
    // A failure keeps the list alive after the screen closes, and the rest
    // of it may be old by now.
    if (ref.exists(digarrPendingProvider(_instance))) {
      unawaited(Future<void>.microtask(_refreshQuietly));
    }
  }

  DigarrPendingNotifier get _pending =>
      ref.read(digarrPendingProvider(_instance).notifier);

  Future<void> _refresh() async {
    ref.invalidate(digarrScanStatusProvider(_instance));
    ref.invalidate(digarrPendingCountProvider(_instance));
    try {
      await _pending.refresh();
    } on Object catch (e) {
      // With nothing loaded the list's error view says so itself.
      if (mounted && ref.read(digarrPendingProvider(_instance)).hasValue) {
        _showError(e);
      }
    }
  }

  /// Refreshes without being asked to, so failures stay to be read.
  Future<void> _refreshQuietly() async {
    if (!mounted) return;
    ref.invalidate(digarrPendingCountProvider(_instance));
    try {
      await _pending.refresh(keepFailures: true);
    } on Object catch (e) {
      _showError(e);
    }
  }

  void _onScanStatus(
    AsyncValue<DigarrScanStatus>? before,
    AsyncValue<DigarrScanStatus> now,
  ) {
    if (now.isLoading || now.hasError) return;
    final DigarrScanStatus? scan = now.value;
    if (scan == null || scan.active) return;
    final bool wasActive = before?.value?.active ?? false;
    if (!wasActive && !_expectingScan) return;
    _expectingScan = false;
    unawaited(_refreshQuietly());
  }

  Future<void> _startScan() async {
    setState(() => _startingScan = true);
    try {
      final DigarrApi api = await ref.read(digarrApiProvider(_instance).future);
      final DigarrScanStart start = await api.startScan();
      if (!mounted) return;
      _expectingScan = true;
      ref.invalidate(digarrScanStatusProvider(_instance));
      _show(
        switch (start) {
          DigarrScanStart.started => 'Scan started.',
          DigarrScanStart.queued =>
            'Another scan is running. Yours starts after it.',
          DigarrScanStart.alreadyActive =>
            'Your scan is already running or queued.',
          DigarrScanStart.unconfirmed =>
            'Digarr did not confirm that a scan started.',
        },
      );
    } on Object catch (e) {
      _showError(e);
    } finally {
      if (mounted) setState(() => _startingScan = false);
    }
  }

  Future<void> _approve(DigarrRecommendation item) async {
    try {
      final DigarrApproval approval = await _pending.approve(item);
      // A failure is written on the card, which stays.
      if (approval.status == DigarrApprovalStatus.failed) return;
      _show(approval.describe(item));
    } on DigarrApprovalUnclear {
      _show(
        'It is not clear what became of ${item.title}. Check in Digarr.',
      );
      unawaited(_refreshQuietly());
    } on Object catch (e) {
      _showUnlessOnCard(item, e);
    }
  }

  Future<void> _reject(DigarrRecommendation item) async {
    try {
      await _pending.reject(item);
      _show('${item.title} was rejected.');
    } on Object catch (e) {
      _showUnlessOnCard(item, e);
    }
  }

  /// Shows why a decision on [item] did not go through, unless its card
  /// says so already.
  void _showUnlessOnCard(DigarrRecommendation item, Object error) {
    if (!mounted) return;
    final DigarrPending? data =
        ref.read(digarrPendingProvider(_instance)).value;
    if (data?.refusals.containsKey(item.id) ?? false) return;
    _showError(error);
  }

  Future<void> _loadMore() async {
    setState(() => _loadingMore = true);
    try {
      await _pending.loadMore();
    } on Object catch (e) {
      _showError(e);
    } finally {
      if (mounted) setState(() => _loadingMore = false);
    }
  }

  void _show(String message, {bool isError = false}) {
    if (!mounted) return;
    final ColorScheme cs = Theme.of(context).colorScheme;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            message,
            style: isError ? TextStyle(color: cs.onError) : null,
          ),
          backgroundColor: isError ? cs.error : null,
        ),
      );
  }

  void _showError(Object error) => _show(
        switch (error) {
          DigarrException(:final String message) => message,
          NetworkException(:final String message) => message,
          _ => error.toString(),
        },
        isError: true,
      );

  @override
  Widget build(BuildContext context) {
    ref.listen(digarrScanStatusProvider(_instance), _onScanStatus);
    final AsyncValue<DigarrPending> pending =
        ref.watch(digarrPendingProvider(_instance));
    final int? count = ref.watch(digarrPendingCountProvider(_instance)).value;

    return AsyncValueView<DigarrPending>(
      value: pending,
      onRetry: _refresh,
      data: (DigarrPending data) => EasyRefresh(
        onRefresh: _refresh,
        child: ListView.builder(
          padding: Insets.page,
          itemCount: data.items.length + 2,
          itemBuilder: (BuildContext context, int index) {
            if (index == 0) return _header(data, count);
            if (index == data.items.length + 1) return _footer(data);
            final DigarrRecommendation item = data.items[index - 1];
            return Padding(
              padding: const EdgeInsets.only(bottom: Insets.md),
              child: DigarrRecommendationCard(
                key: ValueKey<int>(item.id),
                item: item,
                busy: data.busy.contains(item.id),
                failure: data.failures[item.id],
                refusal: data.refusals[item.id],
                onApprove: () => _approve(item),
                onReject: () => _reject(item),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _header(DigarrPending data, int? count) {
    final ThemeData theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        DigarrScanCard(
          instance: _instance,
          starting: _startingScan,
          onStart: _startScan,
        ),
        const SizedBox(height: Insets.lg),
        if (data.items.isNotEmpty) ...<Widget>[
          Text(
            count == null ? 'Pending' : '$count pending',
            style: theme.textTheme.titleMedium
                ?.copyWith(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: Insets.xs),
          // What a plain approval does is Digarr's rule, and easy to get
          // wrong: an artist arrives with nothing monitored.
          Text(
            'Approving an artist adds it without monitoring any albums. '
            'Approving an album adds only that album.',
            style: theme.textTheme.bodySmall
                ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
          ),
          const SizedBox(height: Insets.md),
        ],
      ],
    );
  }

  Widget _footer(DigarrPending data) {
    if (data.needsPage) {
      return const Center(child: ExpressiveProgressIndicator());
    }
    if (data.items.isEmpty) {
      return const Padding(
        padding: EdgeInsets.only(top: 80),
        child: EmptyView(
          icon: Icons.library_music_outlined,
          title: 'Nothing to review',
          message: 'New recommendations show up here after a scan.',
        ),
      );
    }
    if (!data.hasMore) return const SizedBox.shrink();
    if (!data.canLoadMore) {
      return Text(
        'These are the best ${DigarrApi.maxPageSize}. '
        'Decide on some to see more.',
        textAlign: TextAlign.center,
        style: Theme.of(context).textTheme.bodySmall,
      );
    }
    return Center(
      child: _loadingMore
          ? const ExpressiveProgressIndicator()
          : TextButton.icon(
              onPressed: _loadMore,
              icon: const Icon(Icons.expand_more),
              label: const Text('Load more'),
            ),
    );
  }
}
