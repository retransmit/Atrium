import 'package:core_models/core_models.dart';
import 'package:core_router/core_router.dart';
import 'package:core_ui/core_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:service_bookorbit/service_bookorbit.dart';

import '../dashboard_widget_card.dart';
import '../dashboard_widget_kind.dart';

/// One request on the widget, paired with the instance it came from.
class _Entry {
  const _Entry(this.instance, this.request);

  final Instance instance;
  final BookOrbitRequest request;
}

/// When the request was filed. The schema stamps every row, but a malformed
/// one must not take the whole board down.
DateTime _filedAt(_Entry entry) =>
    entry.request.createdAt ??
    entry.request.updatedAt ??
    DateTime(1970);

/// When a download landed: the completion stamp where the server sends
/// one, falling back to the grab, the last update, then the filing time.
DateTime _landedAt(_Entry entry) =>
    entry.request.completedAt ??
    entry.request.grabbedAt ??
    entry.request.updatedAt ??
    _filedAt(entry);

String _relativeTime(DateTime at) {
  final Duration delta = DateTime.now().difference(at);
  if (delta.isNegative || delta.inMinutes < 1) return 'just now';
  if (delta.inHours < 1) return '${delta.inMinutes}m ago';
  if (delta.inDays < 1) return '${delta.inHours}h ago';
  if (delta.inDays < 30) return '${delta.inDays}d ago';
  final String month = at.month.toString().padLeft(2, '0');
  final String day = at.day.toString().padLeft(2, '0');
  return '${at.year}-$month-$day';
}

/// Recent book requests and recently landed downloads across every
/// BookOrbit instance: what was asked for lately, and what arrived lately.
class DashboardBookOrbitWidget extends ConsumerWidget {
  const DashboardBookOrbitWidget({required this.instances, super.key});

  final List<Instance> instances;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final List<_Entry> entries = <_Entry>[];
    bool anyLoading = false;
    bool anyError = false;

    for (final Instance i in instances) {
      final AsyncValue<BookOrbitRequestPage> page =
          ref.watch(bookorbitRecentActivityProvider(i));
      anyLoading |= page.isLoading && !page.hasValue;
      anyError |= page.hasError;
      for (final BookOrbitRequest r
          in page.value?.items ?? const <BookOrbitRequest>[]) {
        entries.add(_Entry(i, r));
      }
    }

    final List<_Entry> recent = <_Entry>[...entries]
      ..sort((_Entry a, _Entry b) => _filedAt(b).compareTo(_filedAt(a)));
    final List<_Entry> landed = <_Entry>[
      for (final _Entry e in entries)
        if (e.request.status == 'available') e,
    ]..sort((_Entry a, _Entry b) => _landedAt(b).compareTo(_landedAt(a)));

    Widget body;
    if (entries.isEmpty && anyLoading) {
      body = const Center(
        child: Padding(
          padding: EdgeInsets.all(Insets.sm),
          child: SizedBox(
            width: 22,
            height: 22,
            child: CircularProgressIndicator(strokeWidth: 2.5),
          ),
        ),
      );
    } else if (entries.isEmpty && anyError) {
      body = DashboardErrorRow(
        onRetry: () {
          for (final Instance i in instances) {
            ref.invalidate(bookorbitRecentActivityProvider(i));
          }
        },
      );
    } else if (entries.isEmpty) {
      body = const DashboardIdleRow(text: 'No book requests yet');
    } else {
      body = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          const _SectionLabel(text: 'Recent requests'),
          const SizedBox(height: Insets.sm),
          _EntryRows(
            entries: recent.take(3).toList(),
            total: recent.length,
            emptyText: 'No book requests yet',
          ),
          const Divider(height: Insets.lg),
          const _SectionLabel(text: 'Recent downloads'),
          const SizedBox(height: Insets.sm),
          _EntryRows(
            entries: landed.take(3).toList(),
            total: landed.length,
            emptyText: 'Nothing downloaded yet',
          ),
        ],
      );
    }

    return DashboardWidgetCard(
      kind: DashboardWidgetKind.bookorbit,
      accent: ServiceVisuals.accent(ServiceKind.bookorbit),
      onTap: instances.length == 1
          ? () => context.go(
                AtriumRoutes.servicePath(
                  instances.first.kind.name,
                  instances.first.id,
                ),
              )
          : null,
      child: body,
    );
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    return Text(
      text,
      style: Theme.of(context).textTheme.labelMedium?.copyWith(
        fontWeight: FontWeight.bold,
        color: cs.onSurfaceVariant,
      ),
    );
  }
}

/// Up to three rows, then a "+N more" hint the way the requests widget does.
class _EntryRows extends StatelessWidget {
  const _EntryRows({
    required this.entries,
    required this.total,
    required this.emptyText,
  });

  final List<_Entry> entries;
  final int total;
  final String emptyText;

  @override
  Widget build(BuildContext context) {
    if (entries.isEmpty) {
      return DashboardIdleRow(text: emptyText);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        for (int j = 0; j < entries.length; j++) ...<Widget>[
          if (j > 0) const SizedBox(height: Insets.sm),
          _EntryRow(entry: entries[j]),
        ],
        if (total > entries.length)
          Padding(
            padding: const EdgeInsets.only(top: Insets.sm),
            child: DashboardIdleRow(text: '+${total - entries.length} more'),
          ),
      ],
    );
  }
}

/// One request row: its format icon, the title, and where it stands with
/// how long ago. Tapping it opens the instance.
class _EntryRow extends StatelessWidget {
  const _EntryRow({required this.entry});

  final _Entry entry;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme cs = theme.colorScheme;
    final BookOrbitRequest request = entry.request;
    final (Color color, IconData icon) = bookorbitStatusStyle(request.status);
    final DateTime at =
        request.status == 'available' ? _landedAt(entry) : _filedAt(entry);

    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: () => context.go(
        AtriumRoutes.servicePath(entry.instance.kind.name, entry.instance.id),
      ),
      child: Row(
        children: <Widget>[
          Container(
            width: 32,
            height: 32,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(
              request.isAudiobook ? Icons.headphones : Icons.menu_book,
              size: 16,
              color: color,
            ),
          ),
          const SizedBox(width: Insets.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  request.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodyMedium
                      ?.copyWith(fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 2),
                Row(
                  children: <Widget>[
                    Flexible(
                      child: Text(
                        bookorbitStatusLabel(request.status),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: color,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    const SizedBox(width: Insets.sm),
                    Text(
                      _relativeTime(at),
                      style: theme.textTheme.labelSmall
                          ?.copyWith(color: cs.onSurfaceVariant),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
