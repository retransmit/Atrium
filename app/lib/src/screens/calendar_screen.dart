import 'package:clock/clock.dart';
import 'package:collection/collection.dart';
import 'package:core_models/core_models.dart';
import 'package:core_router/core_router.dart';
import 'package:go_router/go_router.dart';
import 'package:core_profile/core_profile.dart';
import '../preferences.dart';
import 'package:core_ui/core_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:service_lidarr/service_lidarr.dart';
import 'package:service_radarr/service_radarr.dart';
import 'package:service_silo/service_silo.dart';
import 'package:service_sonarr/service_sonarr.dart';

import '../arr_artwork.dart';
import 'calendar_groups.dart';

/// Aggregated calendar event representation.
sealed class CalendarEvent {
  const CalendarEvent(this.instance, {this.posterUrl, this.backdropUrl});
  final Instance instance;

  /// Artwork served by the instance itself, resolved when the event is built
  /// because that is where the API lives. Null renders a plain fallback.
  final String? posterUrl;
  final String? backdropUrl;

  String get title;
  DateTime get date;

  /// The instant the release airs when the event knows one, null when it
  /// knows only its day. [date] is the server's day - the grouping key -
  /// and carries no time of day; every other kind's [date] is already a
  /// precise instant, and a Silo episode whose air_at the server omits is
  /// the one kind that answers null here. Status, ordering, and the
  /// airtime all read this: a null is "unknown", never the day's midnight
  /// standing in for an instant.
  DateTime? get airInstant => date;
  bool get hasFile;
  bool get monitored;

  /// Series/movie name, for artwork-rich rows (the dashboard upcoming widget).
  String get primaryTitle;

  /// Episode code + name (or year marker), for artwork-rich rows.
  String get subtitle;
}

class RadarrCalendarEvent extends CalendarEvent {
  RadarrCalendarEvent(
    this.movie,
    super.instance,
    this.month, {
    super.posterUrl,
    super.backdropUrl,
  });
  final RadarrMovie movie;
  final DateTime month;

  @override
  String get title => movie.title;

  @override
  DateTime get date {
    final DateTime start = DateTime(month.year, month.month, 1);
    final DateTime end = DateTime(month.year, month.month + 1, 1)
        .subtract(const Duration(seconds: 1));

    final DateTime? digital = _parseDate(movie.digitalRelease);
    if (digital != null && digital.isAfter(start) && digital.isBefore(end)) {
      return digital;
    }
    final DateTime? physical = _parseDate(movie.physicalRelease);
    if (physical != null && physical.isAfter(start) && physical.isBefore(end)) {
      return physical;
    }
    final DateTime? cinemas = _parseDate(movie.inCinemas);
    if (cinemas != null && cinemas.isAfter(start) && cinemas.isBefore(end)) {
      return cinemas;
    }
    final DateTime? general = _parseDate(movie.releaseDate);
    if (general != null && general.isAfter(start) && general.isBefore(end)) {
      return general;
    }
    return cinemas ?? digital ?? physical ?? general ?? clock.now();
  }

  @override
  bool get hasFile => movie.hasFile;

  @override
  bool get monitored => movie.monitored;

  @override
  String get primaryTitle => movie.title;

  @override
  String get subtitle => movie.year == null ? 'Movie' : '${movie.year} - Movie';

  static DateTime? _parseDate(String? s) {
    if (s == null || s.isEmpty) return null;
    return DateTime.tryParse(s)?.toLocal();
  }
}

class SonarrCalendarEvent extends CalendarEvent {
  SonarrCalendarEvent(
    this.episode,
    super.instance, {
    super.posterUrl,
    super.backdropUrl,
  });
  final SonarrEpisode episode;

  @override
  String get title => episode.series != null
      ? '${episode.series!.title} - S${episode.seasonNumber.toString().padLeft(2, '0')}E${episode.episodeNumber.toString().padLeft(2, '0')}'
      : episode.title;

  @override
  DateTime get date {
    if (episode.airDateUtc == null || episode.airDateUtc!.isEmpty) {
      return clock.now();
    }
    return (DateTime.tryParse(episode.airDateUtc!) ?? clock.now()).toLocal();
  }

  @override
  bool get hasFile => episode.hasFile;

  /// Sonarr tracks monitoring at two levels and an episode can be monitored
  /// inside a series that is not. Sonarr will not grab it in that case, so the
  /// honest answer is the AND of the two rather than the episode's own flag.
  /// If the series was not embedded there is nothing to narrow it with.
  @override
  bool get monitored =>
      episode.monitored && (episode.series?.monitored ?? true);

  @override
  String get primaryTitle => episode.series?.title ?? 'Unknown Series';

  @override
  String get subtitle {
    final String s = episode.seasonNumber.toString().padLeft(2, '0');
    final String e = episode.episodeNumber.toString().padLeft(2, '0');
    return episode.title.isEmpty ? 'S${s}E$e' : 'S${s}E$e - ${episode.title}';
  }
}

class LidarrCalendarEvent extends CalendarEvent {
  LidarrCalendarEvent(
    this.album,
    super.instance, {
    super.posterUrl,
    super.backdropUrl,
  });
  final AlbumResource album;

  @override
  String get title => album.artist?.artistName != null
      ? '${album.artist!.artistName} - ${album.title ?? 'Unknown Album'}'
      : album.title ?? 'Unknown Album';

  @override
  DateTime get date {
    if (album.releaseDate == null || album.releaseDate!.isEmpty) {
      return clock.now();
    }
    return (DateTime.tryParse(album.releaseDate!) ?? clock.now()).toLocal();
  }

  @override
  bool get hasFile {
    final int trackFiles = album.statistics?.trackFileCount ?? 0;
    final double percent = album.statistics?.percentOfTracks ?? 0.0;
    return trackFiles > 0 || percent >= 100.0;
  }

  @override
  bool get monitored => album.monitored ?? false;

  @override
  String get primaryTitle => album.artist?.artistName ?? 'Unknown Artist';

  @override
  String get subtitle {
    final String type = album.albumType ?? 'Album';
    final String title = album.title ?? '';
    return title.isEmpty ? type : '$type - $title';
  }
}

/// A Radarr calendar entry with its artwork resolved.
RadarrCalendarEvent radarrCalendarEvent(
  RadarrApi? api,
  Instance instance,
  DateTime month,
  RadarrMovie m,
) =>
    RadarrCalendarEvent(
      m,
      instance,
      month,
      posterUrl: radarrPosterUrl(api, m.images),
      backdropUrl: radarrFanartUrl(api, m.images),
    );

/// A Sonarr calendar entry with its artwork resolved.
SonarrCalendarEvent sonarrCalendarEvent(
  SonarrApi? api,
  Instance instance,
  SonarrEpisode e,
) =>
    SonarrCalendarEvent(
      e,
      instance,
      posterUrl: sonarrPosterUrl(api, e.series?.images ?? const <SonarrImage>[]),
      backdropUrl:
          sonarrFanartUrl(api, e.series?.images ?? const <SonarrImage>[]),
    );

/// A Lidarr calendar entry with its artwork resolved.
LidarrCalendarEvent lidarrCalendarEvent(Instance instance, AlbumResource a) =>
    LidarrCalendarEvent(
      a,
      instance,
      posterUrl: LidarrArtwork.albumCoverUrl(instance, a.images) ??
          LidarrArtwork.artistPosterUrl(instance, a.artist?.images),
      backdropUrl: LidarrArtwork.artistFanartUrl(instance, a.artist?.images),
    );

/// A Silo calendar entry: an episode about to air, or a movie about to be
/// released, on the day the server scheduled it. The calendar is the
/// server's own answer to "what lands next", so it carries no file state -
/// [hasFile] is honestly false until the item lands - and the
/// monitored-only toggle has nothing to narrow.
class SiloCalendarEvent extends CalendarEvent {
  SiloCalendarEvent(this.item, super.instance, {super.posterUrl});
  final SiloCalendarItem item;

  bool get _isEpisode => item.type == 'episode';

  String get _season => (item.seasonNumber ?? 0).toString().padLeft(2, '0');

  String get _episode => (item.episodeNumber ?? 0).toString().padLeft(2, '0');

  @override
  String get title =>
      _isEpisode ? '${item.title} - S${_season}E$_episode' : item.title;

  @override
  DateTime get date {
    // The server groups by its own local day; read that day back as a
    // local calendar day so an episode lands on the day the server meant.
    final String? day = item.localAirDate ?? item.airDate;
    final DateTime? parsed =
        day == null || day.isEmpty ? null : DateTime.tryParse(day);
    if (parsed == null) return clock.now();
    return DateTime(parsed.year, parsed.month, parsed.day);
  }

  @override
  DateTime? get airInstant {
    // The server's precise air instant when it carries one; null when the
    // day alone is known. The status check keeps such an episode upcoming
    // until its day passes rather than calling it missing from the day's
    // midnight, and the row hides its airtime rather than inventing
    // 12:00 AM.
    final DateTime? at = item.airAt;
    return at?.toLocal();
  }

  @override
  bool get hasFile => false;

  @override
  bool get monitored => true;

  @override
  String get primaryTitle => item.title.isEmpty ? 'Unknown' : item.title;

  /// The tile's short label: the season/episode code for an episode, the
  /// badges capitalized for a movie, 'Movie' when the server carries none.
  String get releaseCode {
    if (_isEpisode) return 'S${_season}E$_episode';
    return item.badges.isEmpty
        ? 'Movie'
        : item.badges
            .map((String b) =>
                b.isEmpty ? b : '${b[0].toUpperCase()}${b.substring(1)}')
            .join(' \u00b7 ');
  }

  @override
  String get subtitle {
    if (!_isEpisode) return releaseCode;
    final String ep = item.episodeTitle ?? '';
    return ep.isEmpty
        ? 'S${_season}E$_episode'
        : 'S${_season}E$_episode - $ep';
  }
}

/// A Silo calendar entry as a calendar event. The item's artwork route is
/// pre-signed by the server - an expiry and a signature, not credentials -
/// so resolving it against the instance's native address is all it takes
/// to load it in a plain image widget.
SiloCalendarEvent siloCalendarEvent(
  Instance instance,
  SiloCalendarItem item,
) =>
    SiloCalendarEvent(
      item,
      instance,
      posterUrl: siloNativeArtworkUrl(instance, item.posterUrl),
    );

/// Aggregated calendar provider for all active Sonarr, Radarr, Lidarr and
/// Silo instances.
final globalCalendarProvider =
    FutureProvider.autoDispose.family<List<CalendarEvent>, (DateTime, bool)>((
  Ref ref,
  (DateTime, bool) key,
) async {
  final (DateTime month, bool unmonitored) = key;
  final List<Instance> instances = ref.watch(activeInstancesProvider);
  final List<CalendarEvent> allEvents = [];
  final List<Future<void>> futures = [];

  for (final Instance instance in instances) {
    if (instance.kind == ServiceKind.radarr) {
      final AsyncValue<List<RadarrMovie>> state =
          ref.watch(radarrCalendarProvider((instance, month, unmonitored)));
      final RadarrApi? api = ref.watch(radarrApiProvider(instance)).value;

      RadarrCalendarEvent build(RadarrMovie m) =>
          radarrCalendarEvent(api, instance, month, m);

      if (state is AsyncLoading) {
        futures.add(
          ref
              .read(
                  radarrCalendarProvider((instance, month, unmonitored)).future)
              .then((List<RadarrMovie> movies) {
            allEvents.addAll(movies.map(build));
          }).catchError((Object e) {
            // Ignore error
          }),
        );
      } else if (state is AsyncData<List<RadarrMovie>>) {
        allEvents.addAll(state.value.map(build));
      }
    } else if (instance.kind == ServiceKind.sonarr) {
      final AsyncValue<List<SonarrEpisode>> state =
          ref.watch(sonarrCalendarProvider((instance, month, unmonitored)));
      final SonarrApi? api = ref.watch(sonarrApiProvider(instance)).value;

      SonarrCalendarEvent build(SonarrEpisode e) =>
          sonarrCalendarEvent(api, instance, e);

      if (state is AsyncLoading) {
        futures.add(
          ref
              .read(
                  sonarrCalendarProvider((instance, month, unmonitored)).future)
              .then((List<SonarrEpisode> episodes) {
            allEvents.addAll(episodes.map(build));
          }).catchError((Object e) {
            // Ignore error
          }),
        );
      } else if (state is AsyncData<List<SonarrEpisode>>) {
        allEvents.addAll(state.value.map(build));
      }
    } else if (instance.kind == ServiceKind.lidarr) {
      final AsyncValue<List<AlbumResource>> state =
          ref.watch(lidarrCalendarProvider((instance, month)));

      LidarrCalendarEvent build(AlbumResource a) =>
          lidarrCalendarEvent(instance, a);

      if (state is AsyncLoading) {
        futures.add(
          ref
              .read(lidarrCalendarProvider((instance, month)).future)
              .then((List<AlbumResource> albums) {
            allEvents.addAll(albums.map(build));
          }).catchError((Object e) {
            // Ignore error
          }),
        );
      } else if (state is AsyncData<List<AlbumResource>>) {
        allEvents.addAll(state.value.map(build));
      }
    } else if (instance.kind == ServiceKind.silo) {
      // Silo's calendar answers the month window itself: the provider asks
      // for the month's first and last day and the server narrows to it.
      final AsyncValue<List<SiloCalendarItem>> state =
          ref.watch(siloCalendarProvider((instance, month, unmonitored)));

      SiloCalendarEvent build(SiloCalendarItem item) =>
          siloCalendarEvent(instance, item);

      if (state is AsyncLoading) {
        futures.add(
          ref
              .read(
                  siloCalendarProvider((instance, month, unmonitored)).future)
              .then((List<SiloCalendarItem> items) {
            allEvents.addAll(items.map(build));
          }).catchError((Object e) {
            // Ignore error
          }),
        );
      } else if (state is AsyncData<List<SiloCalendarItem>>) {
        allEvents.addAll(state.value.map(build));
      }
    }
  }

  if (futures.isNotEmpty) {
    await Future.wait(futures).catchError((_) => []);
  }

  return allEvents;
});

/// Displays a unified schedule and release calendar across all configured
/// Radarr and Sonarr services.
class CalendarScreen extends ConsumerStatefulWidget {
  const CalendarScreen({super.key});

  @override
  ConsumerState<CalendarScreen> createState() => _CalendarScreenState();
}

class _CalendarScreenState extends ConsumerState<CalendarScreen> {
  late DateTime _visibleMonth;
  late DateTime _selectedDay;

  // List view opens at today: the first day from today with releases, or the
  // last one when they are all past. That day is the list's centre, so
  // offset zero puts it at the top. These track when to jump back there.
  static const Key _laterKey = ValueKey<String>('calendar-list-later');
  final ScrollController _listScroll = ScrollController();
  bool _anchorPending = true;
  DateTime? _listMonth;

  @override
  void dispose() {
    _listScroll.dispose();
    super.dispose();
  }

  /// Puts the anchored day at the top, or the top of the list when this
  /// month has none.
  void _scrollToAnchor() {
    if (mounted && _listScroll.hasClients) {
      _listScroll.jumpTo(0);
    }
  }

  @override
  void initState() {
    super.initState();
    final DateTime now = clock.now();
    _visibleMonth = DateTime(now.year, now.month);
    _selectedDay = DateTime(now.year, now.month, now.day);
  }

  Future<void> _handleRefresh() async {
    final bool showUnmonitored =
        ref.read(preferencesProvider).calendarShowUnmonitored;
    final List<Instance> instances = ref.read(activeInstancesProvider);
    final List<Future<void>> futures = [];
    for (final Instance instance in instances) {
      if (instance.kind == ServiceKind.radarr) {
        ref.invalidate(
            radarrCalendarProvider((instance, _visibleMonth, showUnmonitored)));
        futures.add(ref.read(
            radarrCalendarProvider((instance, _visibleMonth, showUnmonitored))
                .future));
      } else if (instance.kind == ServiceKind.sonarr) {
        ref.invalidate(
            sonarrCalendarProvider((instance, _visibleMonth, showUnmonitored)));
        futures.add(ref.read(
            sonarrCalendarProvider((instance, _visibleMonth, showUnmonitored))
                .future));
      } else if (instance.kind == ServiceKind.lidarr) {
        ref.invalidate(lidarrCalendarProvider((instance, _visibleMonth)));
        futures.add(
            ref.read(lidarrCalendarProvider((instance, _visibleMonth)).future));
      } else if (instance.kind == ServiceKind.silo) {
        ref.invalidate(
            siloCalendarProvider((instance, _visibleMonth, showUnmonitored)));
        futures.add(ref.read(
            siloCalendarProvider((instance, _visibleMonth, showUnmonitored))
                .future));
      }
    }
    if (futures.isNotEmpty) {
      await Future.wait(futures).catchError((_) => []);
    }
    await ref
        .read(globalCalendarProvider((_visibleMonth, showUnmonitored)).future)
        .catchError((_) => <CalendarEvent>[]);
  }

  void _prevMonth() {
    setState(() {
      _visibleMonth = DateTime(_visibleMonth.year, _visibleMonth.month - 1);
    });
  }

  void _nextMonth() {
    setState(() {
      _visibleMonth = DateTime(_visibleMonth.year, _visibleMonth.month + 1);
    });
  }

  void _goToToday() {
    final DateTime now = clock.now();
    setState(() {
      _visibleMonth = DateTime(now.year, now.month);
      _selectedDay = DateTime(now.year, now.month, now.day);
      _anchorPending = true;
    });
  }

  void _onDayTapped(DateTime day) {
    setState(() {
      _selectedDay = day;
      if (day.month != _visibleMonth.month || day.year != _visibleMonth.year) {
        _visibleMonth = DateTime(day.year, day.month);
      }
    });
  }

  List<DateTime> _generateGridDays(DateTime month) {
    final DateTime first = DateTime(month.year, month.month);
    final int offset = first.weekday % 7;
    final DateTime start = first.subtract(Duration(days: offset));
    return List.generate(42, (int index) => start.add(Duration(days: index)));
  }

  void _showMonthYearPicker(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (BuildContext context) {
        return StatefulBuilder(
          builder: (BuildContext context, StateSetter setModalState) {
            final ThemeData theme = Theme.of(context);
            return Container(
              padding:
                  const EdgeInsets.fromLTRB(Insets.md, 0, Insets.md, Insets.md),
              height: 320,
              child: Column(
                children: <Widget>[
                  // Year Selector Row
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: <Widget>[
                      IconButton(
                        icon: const Icon(Icons.chevron_left),
                        onPressed: () {
                          setModalState(() {
                            _visibleMonth = DateTime(
                                _visibleMonth.year - 1, _visibleMonth.month);
                          });
                          setState(() {});
                        },
                      ),
                      Text(
                        '${_visibleMonth.year}',
                        style: theme.textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.chevron_right),
                        onPressed: () {
                          setModalState(() {
                            _visibleMonth = DateTime(
                                _visibleMonth.year + 1, _visibleMonth.month);
                          });
                          setState(() {});
                        },
                      ),
                    ],
                  ),
                  const SizedBox(height: Insets.sm),
                  // Month Grid (3x4)
                  Expanded(
                    child: GridView.builder(
                      gridDelegate:
                          const SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: 4,
                        childAspectRatio: 1.6,
                        crossAxisSpacing: Insets.sm,
                        mainAxisSpacing: Insets.sm,
                      ),
                      itemCount: 12,
                      itemBuilder: (BuildContext context, int index) {
                        final int monthNum = index + 1;
                        final bool isCurrent = _visibleMonth.month == monthNum;
                        final String monthName =
                            DateFormat('MMMM').format(DateTime(2000, monthNum));
                        return InkWell(
                          onTap: () {
                            setState(() {
                              _visibleMonth =
                                  DateTime(_visibleMonth.year, monthNum);
                            });
                            Navigator.pop(context);
                          },
                          borderRadius: BorderRadius.circular(12),
                          child: Container(
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: isCurrent
                                  ? theme.colorScheme.primary
                                  : theme.colorScheme.surfaceContainerHighest
                                      .withValues(alpha: 0.3),
                              borderRadius: BorderRadius.circular(12),
                              border: isCurrent
                                  ? null
                                  : Border.all(
                                      color: theme.colorScheme.outline
                                          .withValues(alpha: 0.15),
                                    ),
                            ),
                            child: Text(
                              monthName.substring(0, 3),
                              style: theme.textTheme.labelLarge?.copyWith(
                                color: isCurrent
                                    ? theme.colorScheme.onPrimary
                                    : theme.colorScheme.onSurface,
                                fontWeight: isCurrent
                                    ? FontWeight.bold
                                    : FontWeight.normal,
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final bool showUnmonitored = ref.watch(
      preferencesProvider.select((Preferences p) => p.calendarShowUnmonitored),
    );
    final bool showListView = ref.watch(
      preferencesProvider.select((Preferences p) => p.calendarListView),
    );
    final AsyncValue<List<CalendarEvent>> calendar =
        ref.watch(globalCalendarProvider((_visibleMonth, showUnmonitored)));

    // Prefetch and cache adjacent months to ensure instant navigation transitions
    final DateTime nextMonth =
        DateTime(_visibleMonth.year, _visibleMonth.month + 1);
    final DateTime prevMonth =
        DateTime(_visibleMonth.year, _visibleMonth.month - 1);
    ref.watch(globalCalendarProvider((nextMonth, showUnmonitored)));
    ref.watch(globalCalendarProvider((prevMonth, showUnmonitored)));

    final bool hasCalendarServices = ref.watch(activeInstancesProvider).any(
          (Instance i) =>
              i.kind == ServiceKind.radarr ||
              i.kind == ServiceKind.sonarr ||
              i.kind == ServiceKind.lidarr ||
              i.kind == ServiceKind.silo,
        );

    if (!hasCalendarServices) {
      return PopScope<Object?>(
        canPop: false,
        onPopInvokedWithResult: (bool didPop, Object? result) {
          if (didPop) return;
          context.go(AtriumRoutes.dashboard);
        },
        child: Scaffold(
          appBar: AppBar(
            leading: Builder(
              builder: (BuildContext context) {
                return IconButton(
                  icon: const Icon(Icons.menu),
                  onPressed: () {
                    openDrawer(context);
                  },
                );
              },
            ),
            title: const Text('Calendar'),
          ),
          body: const EmptyView(
            icon: Icons.calendar_today_outlined,
            title: 'No calendar services',
            message:
                'Add a Sonarr, Radarr, or Lidarr service to see your release schedule here.',
          ),
        ),
      );
    }

    return PopScope<Object?>(
      canPop: false,
      onPopInvokedWithResult: (bool didPop, Object? result) {
        if (didPop) return;
        context.go(AtriumRoutes.dashboard);
      },
      child: Scaffold(
        appBar: AppBar(
          leading: Builder(
            builder: (BuildContext context) {
              return IconButton(
                icon: const Icon(Icons.menu),
                onPressed: () {
                  openDrawer(context);
                },
              );
            },
          ),
          title: const Text('Calendar'),
          actions: <Widget>[
            IconButton(
              icon: Icon(
                showUnmonitored ? Icons.bookmark_border : Icons.bookmark,
              ),
              tooltip: showUnmonitored
                  ? 'Showing monitored and unmonitored'
                  : 'Showing monitored only',
              onPressed: () => ref
                  .read(preferencesProvider.notifier)
                  .setCalendarShowUnmonitored(!showUnmonitored),
            ),
            IconButton(
              icon: Icon(
                showListView
                    ? Icons.calendar_month
                    : Icons.format_list_bulleted,
              ),
              tooltip:
                  showListView ? 'Switch to grid view' : 'Switch to list view',
              onPressed: () {
                if (!showListView) {
                  _anchorPending = true;
                }
                ref
                    .read(preferencesProvider.notifier)
                    .setCalendarListView(!showListView);
              },
            ),
            const SizedBox(width: 8),
          ],
        ),
        body: AsyncValueView<List<CalendarEvent>>(
          value: calendar,
          onRetry: _handleRefresh,
          data: (List<CalendarEvent> entries) {
            // Group entries by local date
            final Map<DateTime, List<CalendarEvent>> entriesMap = {};
            for (final CalendarEvent entry in entries) {
              final DateTime local = entry.date.toLocal();
              final DateTime key = DateTime(local.year, local.month, local.day);
              entriesMap.putIfAbsent(key, () => []).add(entry);
            }

            final ThemeData theme = Theme.of(context);
            final DateTime now = clock.now();

            final Widget content;
            if (showListView) {
              final List<DateTime> eventDates = entriesMap.keys.toList()
                ..sort((a, b) => a.compareTo(b));

              final DateTime today = DateTime(now.year, now.month, now.day);
              final bool thisMonth = _visibleMonth.year == now.year &&
                  _visibleMonth.month == now.month;
              final DateTime? anchor = thisMonth && eventDates.isNotEmpty
                  ? eventDates.firstWhere(
                      (DateTime d) => !d.isBefore(today),
                      orElse: () => eventDates.last,
                    )
                  : null;
              // Rows from the anchor day on, and the rows before it.
              final List<Widget> later = <Widget>[];
              final List<Widget> earlier = <Widget>[];
              for (final DateTime date in eventDates) {
                final List<Widget> rows =
                    anchor != null && date.isBefore(anchor) ? earlier : later;
                rows.add(
                  Padding(
                    padding: const EdgeInsets.only(
                      top: Insets.md,
                      bottom: Insets.xs,
                    ),
                    child: _DateHeader(date: date),
                  ),
                );
                for (final CalendarGroup group
                    in groupCalendarEvents(entriesMap[date]!)) {
                  rows.add(_EventTile(key: ValueKey<Object>(group.id), group: group));
                }
              }

              if (_anchorPending || _listMonth != _visibleMonth) {
                _anchorPending = false;
                _listMonth = _visibleMonth;
                WidgetsBinding.instance
                    .addPostFrameCallback((_) => _scrollToAnchor());
              }

              content = GestureDetector(
                onHorizontalDragEnd: (DragEndDetails details) {
                  if (details.primaryVelocity == null) return;
                  if (details.primaryVelocity! < 0) {
                    _nextMonth();
                  } else if (details.primaryVelocity! > 0) {
                    _prevMonth();
                  }
                },
                behavior: HitTestBehavior.translucent,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    // The month and its controls stay put while the days
                    // scroll, since the list opens part way down.
                    Padding(
                      padding: const EdgeInsets.fromLTRB(
                        Insets.lg,
                        Insets.lg,
                        Insets.lg,
                        Insets.xs,
                      ),
                      child: Row(
                        children: <Widget>[
                          Expanded(
                            child: InkWell(
                              onTap: () => _showMonthYearPicker(context),
                              borderRadius: BorderRadius.circular(8),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: Insets.xs,
                                  vertical: 4,
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  mainAxisSize: MainAxisSize.min,
                                  children: <Widget>[
                                    Text(
                                      DateFormat('yyyy').format(_visibleMonth),
                                      style: theme.textTheme.labelSmall?.copyWith(
                                        color: theme.colorScheme.outline,
                                        fontWeight: FontWeight.bold,
                                        letterSpacing: 1.2,
                                      ),
                                    ),
                                    Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: <Widget>[
                                        Flexible(
                                          child: Text(
                                            DateFormat('MMMM')
                                                .format(_visibleMonth),
                                            style: theme.textTheme.titleLarge
                                                ?.copyWith(
                                              fontWeight: FontWeight.bold,
                                            ),
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        ),
                                        const SizedBox(width: 2),
                                        Icon(
                                          Icons.arrow_drop_down,
                                          size: 20,
                                          color:
                                              theme.colorScheme.onSurfaceVariant,
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: Insets.xs),
                          TextButton.icon(
                            onPressed: _goToToday,
                            style: TextButton.styleFrom(
                              visualDensity: VisualDensity.compact,
                              padding: const EdgeInsets.symmetric(
                                  horizontal: Insets.sm),
                            ),
                            icon: const Icon(Icons.today, size: 16),
                            label: const Text('Today'),
                          ),
                          IconButton(
                            icon: const Icon(Icons.chevron_left),
                            onPressed: _prevMonth,
                            visualDensity: VisualDensity.compact,
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints(),
                          ),
                          const SizedBox(width: Insets.xs),
                          IconButton(
                            icon: const Icon(Icons.chevron_right),
                            onPressed: _nextMonth,
                            visualDensity: VisualDensity.compact,
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints(),
                          ),
                        ],
                      ),
                    ),
                    Expanded(
                      // The anchor day is the centre: days before it grow
                      // upwards above it. Both lists build lazily, since
                      // every row loads a poster.
                      child: CustomScrollView(
                        controller: _listScroll,
                        physics: const AlwaysScrollableScrollPhysics(),
                        center: _laterKey,
                        slivers: <Widget>[
                          SliverPadding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: Insets.lg,
                            ),
                            sliver: SliverList.list(
                              children: earlier.reversed.toList(),
                            ),
                          ),
                          SliverPadding(
                            key: _laterKey,
                            padding: const EdgeInsets.fromLTRB(
                              Insets.lg,
                              0,
                              Insets.lg,
                              Insets.lg,
                            ),
                            sliver: eventDates.isEmpty
                                ? SliverToBoxAdapter(
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(
                                        vertical: Insets.xxl,
                                      ),
                                      child: Column(
                                        children: <Widget>[
                                          Icon(
                                            Icons.calendar_today_outlined,
                                            size: 48,
                                            color: theme.colorScheme.outline
                                                .withValues(alpha: 0.5),
                                          ),
                                          const SizedBox(height: Insets.md),
                                          Text(
                                            'No releases scheduled this month',
                                            style: theme.textTheme.titleMedium
                                                ?.copyWith(
                                              color: theme.colorScheme.outline,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  )
                                : SliverList.list(children: later),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              );
            } else {
              final List<DateTime> gridDays = _generateGridDays(_visibleMonth);

              // Selected day entries
              final DateTime selectedDayKey = DateTime(
                  _selectedDay.year, _selectedDay.month, _selectedDay.day);
              final List<CalendarEvent> selectedDayEntries =
                  entriesMap[selectedDayKey] ?? [];

              final DateTime todayKey = DateTime(now.year, now.month, now.day);

              content = ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: Insets.page,
                children: <Widget>[
                  // Header Row
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: InkWell(
                          onTap: () => _showMonthYearPicker(context),
                          borderRadius: BorderRadius.circular(8),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: Insets.xs,
                              vertical: 4,
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: <Widget>[
                                Text(
                                  DateFormat('yyyy').format(_visibleMonth),
                                  style: theme.textTheme.labelSmall?.copyWith(
                                    color: theme.colorScheme.outline,
                                    fontWeight: FontWeight.bold,
                                    letterSpacing: 1.2,
                                  ),
                                ),
                                Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: <Widget>[
                                    Flexible(
                                      child: Text(
                                        DateFormat('MMMM')
                                            .format(_visibleMonth),
                                        style: theme.textTheme.titleLarge
                                            ?.copyWith(
                                          fontWeight: FontWeight.bold,
                                        ),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                    const SizedBox(width: 2),
                                    Icon(
                                      Icons.arrow_drop_down,
                                      size: 20,
                                      color: theme.colorScheme.onSurfaceVariant,
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: Insets.xs),
                      TextButton.icon(
                        onPressed: _goToToday,
                        style: TextButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                          padding:
                              const EdgeInsets.symmetric(horizontal: Insets.sm),
                        ),
                        icon: const Icon(Icons.today, size: 16),
                        label: const Text('Today'),
                      ),
                      IconButton(
                        icon: const Icon(Icons.chevron_left),
                        onPressed: _prevMonth,
                        visualDensity: VisualDensity.compact,
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(),
                      ),
                      const SizedBox(width: Insets.xs),
                      IconButton(
                        icon: const Icon(Icons.chevron_right),
                        onPressed: _nextMonth,
                        visualDensity: VisualDensity.compact,
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(),
                      ),
                    ],
                  ),
                  const SizedBox(height: Insets.md),
                  // Weekdays header
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceAround,
                    children: <Widget>[
                      _buildWeekdayHeader(theme, 'Sun'),
                      _buildWeekdayHeader(theme, 'Mon'),
                      _buildWeekdayHeader(theme, 'Tue'),
                      _buildWeekdayHeader(theme, 'Wed'),
                      _buildWeekdayHeader(theme, 'Thu'),
                      _buildWeekdayHeader(theme, 'Fri'),
                      _buildWeekdayHeader(theme, 'Sat'),
                    ],
                  ),
                  const SizedBox(height: Insets.xs),
                  // Days Grid with horizontal swipe detection
                  GestureDetector(
                    onHorizontalDragEnd: (DragEndDetails details) {
                      if (details.primaryVelocity == null) return;
                      if (details.primaryVelocity! < 0) {
                        // Swiped left (next month)
                        _nextMonth();
                      } else if (details.primaryVelocity! > 0) {
                        // Swiped right (prev month)
                        _prevMonth();
                      }
                    },
                    behavior: HitTestBehavior.translucent,
                    child: GridView.builder(
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      gridDelegate:
                          const SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: 7,
                        childAspectRatio: 0.82,
                      ),
                      itemCount: gridDays.length,
                      itemBuilder: (BuildContext context, int index) {
                        final DateTime day = gridDays[index];
                        final bool isCurrentMonth =
                            day.month == _visibleMonth.month;
                        final DateTime dayKey =
                            DateTime(day.year, day.month, day.day);
                        final bool isSelected = dayKey == selectedDayKey;
                        final bool isToday = dayKey == todayKey;

                        final List<CalendarEvent> dayEntries =
                            entriesMap[dayKey] ?? [];

                        // Dots calculations - the same status the tiles
                        // read, so a day's dot and its rows can never
                        // disagree about whether a release has aired.
                        final dots = calendarDayDots(dayEntries, now);
                        final bool hasDownloaded = dots.downloaded;
                        final bool hasUpcoming = dots.upcoming;
                        final bool hasMissing = dots.missing;

                        return InkWell(
                          onTap: () => _onDayTapped(day),
                          borderRadius: Radii.card,
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: <Widget>[
                              Container(
                                width: 36,
                                height: 36,
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                  color: isSelected
                                      ? theme.colorScheme.primary
                                      : isToday
                                          ? theme.colorScheme.primaryContainer
                                              .withValues(alpha: 0.45)
                                          : Colors.transparent,
                                  shape: BoxShape.circle,
                                  border: isToday && !isSelected
                                      ? Border.all(
                                          color: theme.colorScheme.primary,
                                          width: 1.5,
                                        )
                                      : null,
                                ),
                                child: Text(
                                  '${day.day}',
                                  style: theme.textTheme.bodyMedium?.copyWith(
                                    color: isSelected
                                        ? theme.colorScheme.onPrimary
                                        : isCurrentMonth
                                            ? theme.colorScheme.onSurface
                                            : theme.colorScheme.onSurface
                                                .withValues(alpha: 0.35),
                                    fontWeight: isSelected || isToday
                                        ? FontWeight.bold
                                        : FontWeight.normal,
                                  ),
                                ),
                              ),
                              const SizedBox(height: 4),
                              SizedBox(
                                height: 6,
                                child: Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: <Widget>[
                                    if (hasDownloaded)
                                      _Dot(color: theme.colorScheme.tertiary),
                                    if (hasUpcoming)
                                      _Dot(color: theme.colorScheme.primary),
                                    if (hasMissing)
                                      _Dot(color: theme.colorScheme.error),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                  ),
                  const SizedBox(height: Insets.md),
                  const Divider(),
                  const SizedBox(height: Insets.sm),
                  // Airings list header
                  _DateHeader(date: _selectedDay),
                  const SizedBox(height: Insets.sm),
                  // Airings list items
                  if (selectedDayEntries.isEmpty)
                    Center(
                      child: Padding(
                        padding:
                            const EdgeInsets.symmetric(vertical: Insets.xl),
                        child: Column(
                          children: <Widget>[
                            Icon(
                              Icons.calendar_today_outlined,
                              size: 40,
                              color: theme.colorScheme.outline
                                  .withValues(alpha: 0.5),
                            ),
                            const SizedBox(height: Insets.sm),
                            Text(
                              'No releases scheduled',
                              style: theme.textTheme.bodyMedium?.copyWith(
                                color: theme.colorScheme.outline,
                              ),
                            ),
                          ],
                        ),
                      ),
                    )
                  else
                    for (final CalendarGroup group
                        in groupCalendarEvents(selectedDayEntries))
                      _EventTile(key: ValueKey<Object>(group.id), group: group),
                ],
              );
            }

            return EasyRefresh(
              header: const ClassicHeader(
                dragText: 'Pull to refresh',
                armedText: 'Release ready',
                readyText: 'Refreshing...',
                processingText: 'Refreshing...',
                processedText: 'Succeeded',
                failedText: 'Failed',
                messageText: 'Last updated at %T',
              ),
              onRefresh: _handleRefresh,
              child: content,
            );
          },
        ),
      ),
    );
  }

  Widget _buildWeekdayHeader(ThemeData theme, String day) {
    return Expanded(
      child: Center(
        child: Text(
          day,
          style: theme.textTheme.labelMedium?.copyWith(
            color: theme.colorScheme.outline,
            fontWeight: FontWeight.bold,
          ),
        ),
      ),
    );
  }
}

class _Dot extends StatelessWidget {
  const _Dot({required this.color});
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 5,
      height: 5,
      margin: const EdgeInsets.symmetric(horizontal: 1.5),
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(2.5),
      ),
    );
  }
}

class _DateHeader extends StatelessWidget {
  const _DateHeader({required this.date});
  final DateTime date;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Text(
      _formatDate(date),
      style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
    );
  }

  String _formatDate(DateTime date) {
    final DateTime now = clock.now();
    final DateTime today = DateTime(now.year, now.month, now.day);
    final DateTime tomorrow = today.add(const Duration(days: 1));
    final DateTime yesterday = today.subtract(const Duration(days: 1));

    final DateTime compare = DateTime(date.year, date.month, date.day);
    if (compare == today) {
      return 'Today';
    } else if (compare == tomorrow) {
      return 'Tomorrow';
    } else if (compare == yesterday) {
      return 'Yesterday';
    } else {
      return DateFormat('EEEE, MMMM d').format(date);
    }
  }
}

/// One calendar row: a release, or a series' episodes on one day. For a
/// group, "+N more" opens the other episodes under the card; the rest of the
/// card opens the series as before.
class _EventTile extends ConsumerStatefulWidget {
  const _EventTile({required this.group, super.key});
  final CalendarGroup group;

  @override
  ConsumerState<_EventTile> createState() => _EventTileState();
}

class _EventTileState extends ConsumerState<_EventTile> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final CalendarGroup group = widget.group;
    final CalendarEvent event = group.first;
    final Instance instance = event.instance;

    Widget? posterWidget;
    String releaseType = '';
    VoidCallback? onTap;

    if (event is RadarrCalendarEvent) {
      final RadarrMovie movie = event.movie;
      final RadarrApi? api = ref.watch(radarrApiProvider(instance)).value;
      final RadarrImage? poster = movie.images
          .firstWhereOrNull((RadarrImage i) => i.coverType == 'poster');
      final String? imageUrl = poster == null ? null : api?.posterUrl(poster);

      final DateTime eventDate = event.date;
      if (movie.digitalRelease != null &&
          DateTime.tryParse(movie.digitalRelease!)?.toLocal().day ==
              eventDate.day) {
        releaseType = 'Digital Release';
      } else if (movie.physicalRelease != null &&
          DateTime.tryParse(movie.physicalRelease!)?.toLocal().day ==
              eventDate.day) {
        releaseType = 'Physical Release';
      } else {
        releaseType = 'Cinema Release';
      }

      onTap = () => Navigator.of(context, rootNavigator: true).push(
            MaterialPageRoute<void>(
              builder: (_) => MovieDetailScreen(
                instance: instance,
                movieId: movie.id,
                movie: movie,
              ),
            ),
          );

      posterWidget = _Poster(imageUrl: imageUrl, icon: Icons.movie_outlined);
    } else if (event is SonarrCalendarEvent) {
      final SonarrEpisode episode = event.episode;
      final SonarrApi? api = ref.watch(sonarrApiProvider(instance)).value;
      final SonarrImage? poster = episode.series?.images
          .firstWhereOrNull((SonarrImage i) => i.coverType == 'poster');
      final String? imageUrl = poster == null ? null : api?.posterUrl(poster);

      releaseType =
          'S${episode.seasonNumber.toString().padLeft(2, '0')}E${episode.episodeNumber.toString().padLeft(2, '0')}';

      onTap = () => Navigator.of(context, rootNavigator: true).push(
            MaterialPageRoute<void>(
              builder: (_) => SeriesDetailScreen(
                instance: instance,
                series: episode.series ??
                    SonarrSeries(id: episode.seriesId, title: ''),
              ),
            ),
          );

      posterWidget = _Poster(imageUrl: imageUrl, icon: Icons.tv_outlined);
    } else if (event is LidarrCalendarEvent) {
      final AlbumResource album = event.album;
      final String? imageUrl =
          LidarrArtwork.albumCoverUrl(instance, album.images) ??
              LidarrArtwork.artistPosterUrl(instance, album.artist?.images);

      releaseType = album.albumType ?? 'Album';

      onTap = () {
        if (album.artistId != null) {
          Navigator.of(context, rootNavigator: true).push(
            MaterialPageRoute<void>(
              builder: (_) => ArtistDetailScreen(
                instance: instance,
                artistId: album.artistId!,
                initialArtist: album.artist,
              ),
            ),
          );
        }
      };

      posterWidget = _Poster(imageUrl: imageUrl, icon: Icons.album_outlined);
    } else if (event is SiloCalendarEvent) {
      // The item's artwork route is pre-signed by the server, so it loads
      // in a plain image widget; a request the server carries no art for
      // keeps its kind's fallback icon. The row opens the Silo service -
      // the calendar's items have no in-app detail page of their own.
      final SiloCalendarItem item = event.item;
      releaseType = event.releaseCode;
      onTap = () => context.go(
            AtriumRoutes.servicePath(instance.kind.name, instance.id),
          );
      posterWidget = _Poster(
        imageUrl: event.posterUrl,
        icon: item.type == 'movie' ? Icons.movie_outlined : Icons.tv_outlined,
      );
    }

    final DateTime now = clock.now();
    // The airtime the row shows: null when a member knows only its day -
    // the row hides the airtime rather than inventing 12:00 AM.
    final DateTime? shownAirInstant = group.shownAirInstant;
    final (String label, Color bg, Color fg, Color accentColor) =
        switch (group.status(now)) {
      CalendarStatus.downloaded => (
          'Downloaded',
          theme.colorScheme.primaryContainer,
          theme.colorScheme.onPrimaryContainer,
          theme.colorScheme.tertiary,
        ),
      CalendarStatus.upcoming => (
          'Upcoming',
          theme.colorScheme.secondaryContainer,
          theme.colorScheme.onSecondaryContainer,
          theme.colorScheme.primary,
        ),
      CalendarStatus.missing => (
          'Missing',
          theme.colorScheme.errorContainer,
          theme.colorScheme.onErrorContainer,
          theme.colorScheme.error,
        ),
    };

    return Card(
      margin: const EdgeInsets.only(bottom: Insets.sm),
      elevation: 0,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(
          color: theme.colorScheme.outlineVariant.withValues(alpha: 0.4),
        ),
      ),
      child: InkWell(
        onTap: onTap,
        child: Container(
          decoration: BoxDecoration(
            border: Border(
              left: BorderSide(
                color: accentColor,
                width: 4,
              ),
            ),
          ),
          padding: const EdgeInsets.all(Insets.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: SizedBox(
                  width: 52,
                  height: 78,
                  child: posterWidget,
                ),
              ),
              const SizedBox(width: Insets.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      event.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                        height: 1.2,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: Insets.xs,
                      runSpacing: Insets.xs,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 2),
                          decoration: BoxDecoration(
                            color: theme.colorScheme.surfaceContainerHighest,
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            releaseType,
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                        Text(
                          '•',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.outline,
                          ),
                        ),
                        Text(
                          instance.name,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.outline,
                          ),
                        ),
                        if (group.more > 0)
                          _MoreChip(
                            count: group.more,
                            open: _open,
                            onTap: () => setState(() => _open = !_open),
                          ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: <Widget>[
                        if (shownAirInstant != null) ...<Widget>[
                          Icon(
                            Icons.access_time,
                            size: 14,
                            color: theme.colorScheme.outline,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            DateFormat.jm().format(shownAirInstant.toLocal()),
                            style: theme.textTheme.labelMedium?.copyWith(
                              color: theme.colorScheme.outline,
                            ),
                          ),
                          const SizedBox(width: Insets.md),
                        ],
                        Icon(
                          group.monitored
                              ? Icons.bookmark
                              : Icons.bookmark_border,
                          size: 14,
                          color: theme.colorScheme.outline,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          group.monitored ? 'Monitored' : 'Unmonitored',
                          style: theme.textTheme.labelMedium?.copyWith(
                            color: theme.colorScheme.outline,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: Insets.sm),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: bg,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: fg.withValues(alpha: 0.15),
                  ),
                ),
                child: Text(
                  label,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: fg,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),
              if (_open)
                for (final CalendarEvent other in group.events.skip(1))
                  _GroupedEpisode(
                    event: other,
                    shownTime: group.shownAirInstant,
                    now: now,
                  ),
            ],
          ),
        ),
      ),
    );
  }
}

/// "+N more" on a grouped card, with a chevron saying it opens in place.
class _MoreChip extends StatelessWidget {
  const _MoreChip({
    required this.count,
    required this.open,
    required this.onTap,
  });

  final int count;
  final bool open;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Semantics(
      button: true,
      expanded: open,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(6),
        child: Container(
          padding: const EdgeInsets.fromLTRB(8, 2, 4, 2),
          decoration: BoxDecoration(
            color: theme.colorScheme.secondaryContainer,
            borderRadius: BorderRadius.circular(6),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Text(
                '+$count more',
                style: theme.textTheme.labelSmall?.copyWith(
                  color: theme.colorScheme.onSecondaryContainer,
                  fontWeight: FontWeight.bold,
                ),
              ),
              Icon(
                open ? Icons.expand_less : Icons.expand_more,
                size: 16,
                color: theme.colorScheme.onSecondaryContainer,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// One of a group's other episodes, under its opened card: a status dot, the
/// episode code and title, and the time when it differs from the card's.
class _GroupedEpisode extends StatelessWidget {
  const _GroupedEpisode({
    required this.event,
    required this.shownTime,
    required this.now,
  });

  final CalendarEvent event;

  /// The card's airtime, null when the group hides it (a member knows
  /// only its day): the row then shows the episode's own instant when it
  /// has one, since there is no card time to be redundant with.
  final DateTime? shownTime;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme cs = theme.colorScheme;
    final SonarrEpisode? episode =
        event is SonarrCalendarEvent ? (event as SonarrCalendarEvent).episode : null;
    final String code = episode == null
        ? ''
        : 'S${episode.seasonNumber.toString().padLeft(2, '0')}'
            'E${episode.episodeNumber.toString().padLeft(2, '0')}';
    final String title = episode?.title ?? event.title;
    final Color dot = switch (calendarStatusOf(event, now)) {
      CalendarStatus.downloaded => cs.tertiary,
      CalendarStatus.upcoming => cs.primary,
      CalendarStatus.missing => cs.error,
    };
    final DateTime? own = event.airInstant;
    // The row shows its own airtime only when it knows one and it
    // differs from the card's - an episode without an instant shows none
    // rather than the day's midnight. The card's time is captured in a
    // local: a field does not promote on a null check.
    final DateTime? shown = shownTime;
    final bool sameTime = own != null &&
        shown != null &&
        own.toLocal().hour == shown.toLocal().hour &&
        own.toLocal().minute == shown.toLocal().minute;
    return Padding(
      padding: const EdgeInsets.only(top: Insets.sm),
      child: Row(
        children: <Widget>[
          const SizedBox(width: 52 + Insets.md - 14),
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(color: dot, shape: BoxShape.circle),
          ),
          const SizedBox(width: 6),
          Text(
            code,
            style: theme.textTheme.labelMedium?.copyWith(
              fontWeight: FontWeight.bold,
              color: cs.onSurfaceVariant,
            ),
          ),
          const SizedBox(width: Insets.sm),
          Expanded(
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall,
            ),
          ),
          if (own != null && !sameTime) ...<Widget>[
            const SizedBox(width: Insets.sm),
            Text(
              DateFormat.jm().format(own.toLocal()),
              style: theme.textTheme.labelSmall?.copyWith(color: cs.outline),
            ),
          ],
        ],
      ),
    );
  }
}

class _Poster extends StatelessWidget {
  const _Poster({required this.imageUrl, required this.icon});
  final String? imageUrl;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final Widget fallback = Container(
      color: theme.colorScheme.surfaceContainerHighest,
      child: Icon(icon, color: theme.colorScheme.outline, size: 20),
    );
    if (imageUrl == null) {
      return fallback;
    }
    return AtriumNetworkImage(
      imageUrl: imageUrl!,
      fit: BoxFit.cover,
      memCacheWidth: 100,
      memCacheHeight: 150,
      placeholder: (_, __) =>
          Container(color: theme.colorScheme.surfaceContainerHighest),
      errorWidget: (_, __, ___) => fallback,
    );
  }
}
