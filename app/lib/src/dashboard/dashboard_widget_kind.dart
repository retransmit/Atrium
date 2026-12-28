import 'package:core_models/core_models.dart';
import 'package:flutter/material.dart';

/// The widget types the dashboard board can show, in default display order.
enum DashboardWidgetKind {
  downloads,
  streams,
  upcoming,
  recentlyAdded,
  recentlyDownloaded,
  requests,
  serverInfo,
  dashdot,
  speedtestResults,
  gluetunStatus,
  myspeed,
  adguardHome,
  wakeOnLan,
  cleanuparr,
  gotify,
  technitium,
  bookorbit,
}

extension DashboardWidgetKindX on DashboardWidgetKind {
  String get label => switch (this) {
        DashboardWidgetKind.downloads => 'Active downloads',
        DashboardWidgetKind.streams => 'Now streaming',
        DashboardWidgetKind.upcoming => 'Upcoming releases',
        DashboardWidgetKind.recentlyAdded => 'Recently added',
        DashboardWidgetKind.recentlyDownloaded => 'Recently downloaded',
        DashboardWidgetKind.requests => 'Requests',
        DashboardWidgetKind.serverInfo => 'Glances',
        DashboardWidgetKind.dashdot => 'Dashdot',
        DashboardWidgetKind.speedtestResults => 'Speedtest results',
        DashboardWidgetKind.gluetunStatus => 'Gluetun VPN',
        DashboardWidgetKind.myspeed => 'MySpeed',
        DashboardWidgetKind.adguardHome => 'AdGuard Home',
        DashboardWidgetKind.wakeOnLan => 'Wake on LAN',
        DashboardWidgetKind.cleanuparr => 'Cleanuparr',
        DashboardWidgetKind.gotify => 'Gotify',
        DashboardWidgetKind.technitium => 'Technitium DNS',
        DashboardWidgetKind.bookorbit => 'BookOrbit',
      };

  IconData get icon => switch (this) {
        DashboardWidgetKind.downloads => Icons.download_rounded,
        DashboardWidgetKind.streams => Icons.play_circle_outline,
        DashboardWidgetKind.upcoming => Icons.event_outlined,
        DashboardWidgetKind.recentlyAdded => Icons.new_releases_outlined,
        DashboardWidgetKind.recentlyDownloaded => Icons.history,
        DashboardWidgetKind.requests => Icons.bookmark_added_outlined,
        DashboardWidgetKind.serverInfo => Icons.memory,
        DashboardWidgetKind.dashdot => Icons.donut_large_rounded,
        DashboardWidgetKind.speedtestResults => Icons.speed_outlined,
        DashboardWidgetKind.gluetunStatus => Icons.shield_outlined,
        DashboardWidgetKind.myspeed => Icons.network_check_outlined,
        DashboardWidgetKind.adguardHome => Icons.gpp_good_outlined,
        DashboardWidgetKind.wakeOnLan => Icons.power_settings_new_rounded,
        DashboardWidgetKind.cleanuparr => Icons.cleaning_services_outlined,
        DashboardWidgetKind.gotify => Icons.notifications_active_outlined,
        DashboardWidgetKind.technitium => Icons.dns_rounded,
        DashboardWidgetKind.bookorbit => Icons.auto_stories_outlined,
      };

  /// Service kinds whose presence makes this widget "configured".
  List<ServiceKind> get serviceKinds => switch (this) {
        DashboardWidgetKind.downloads => const <ServiceKind>[
            ServiceKind.qbittorrent,
            ServiceKind.sabnzbd,
            ServiceKind.nzbget,
            ServiceKind.deluge,
            ServiceKind.transmission,
            ServiceKind.rtorrent,
            ServiceKind.aria2,
            ServiceKind.slskd,
          ],
        DashboardWidgetKind.streams => const <ServiceKind>[
            ServiceKind.tautulli,
            ServiceKind.jellyfin,
            ServiceKind.emby,
            ServiceKind.silo,
          ],
        DashboardWidgetKind.upcoming => const <ServiceKind>[
            ServiceKind.sonarr,
            ServiceKind.radarr
          ],
        DashboardWidgetKind.recentlyAdded => const <ServiceKind>[
            ServiceKind.sonarr,
            ServiceKind.radarr,
            // Silo's Jellyfin-compatible surface carries library recents
            // the same way Jellyfin's does.
            ServiceKind.silo,
          ],
        DashboardWidgetKind.recentlyDownloaded => const <ServiceKind>[
            ServiceKind.sonarr,
            ServiceKind.radarr,
            // Silo's acquired requests join the feed; the requests stripe
            // keeps the pipeline and the approval queue.
            ServiceKind.silo,
          ],
        DashboardWidgetKind.requests => const <ServiceKind>[
            ServiceKind.seerr,
            ServiceKind.ombi,
          ],
        DashboardWidgetKind.serverInfo => const <ServiceKind>[
            ServiceKind.glances
          ],
        DashboardWidgetKind.dashdot => const <ServiceKind>[ServiceKind.dashdot],
        DashboardWidgetKind.speedtestResults => const <ServiceKind>[
            ServiceKind.speedtestTracker
          ],
        DashboardWidgetKind.gluetunStatus => const <ServiceKind>[
            ServiceKind.gluetun
          ],
        DashboardWidgetKind.myspeed => const <ServiceKind>[ServiceKind.myspeed],
        DashboardWidgetKind.adguardHome => const <ServiceKind>[
            ServiceKind.adguardHome
          ],
        DashboardWidgetKind.cleanuparr => const <ServiceKind>[
            ServiceKind.cleanuparr
          ],
        DashboardWidgetKind.gotify => const <ServiceKind>[ServiceKind.gotify],
        DashboardWidgetKind.technitium => const <ServiceKind>[
            ServiceKind.technitium,
          ],
        DashboardWidgetKind.bookorbit => const <ServiceKind>[
            ServiceKind.bookorbit,
          ],
        // Wake-on-LAN answers to no service. Its targets are machines on the
        // network, kept on the profile beside the instances, so there is no
        // service whose presence could stand in for being set up.
        DashboardWidgetKind.wakeOnLan => const <ServiceKind>[],
      };

  /// Whether this widget is set up by adding devices rather than a service.
  ///
  /// [serviceKinds] is empty for these, so the usual "is one of these services
  /// configured" test would call them permanently unconfigured and never show
  /// them.
  bool get isDeviceBacked => this == DashboardWidgetKind.wakeOnLan;
}
