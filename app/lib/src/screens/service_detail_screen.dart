import 'package:core_models/core_models.dart';
import 'package:core_profile/core_profile.dart';
import 'package:core_ui/core_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:core_router/core_router.dart';
import 'package:service_bazarr/service_bazarr.dart';
import 'package:service_dashdot/service_dashdot.dart';
import 'package:service_deluge/service_deluge.dart';
import 'package:service_emby/service_emby.dart';
import 'package:service_jellyfin/service_jellyfin.dart';
import 'package:service_nzbget/service_nzbget.dart';
import 'package:service_seerr/service_seerr.dart';
import 'package:service_plex/service_plex.dart';
import 'package:service_prowlarr/service_prowlarr.dart';
import 'package:service_qbittorrent/service_qbittorrent.dart';
import 'package:service_radarr/service_radarr.dart';
import 'package:service_sabnzbd/service_sabnzbd.dart';
import 'package:service_glances/service_glances.dart';
import 'package:service_gotify/service_gotify.dart';
import 'package:service_beszel/service_beszel.dart';
import 'package:service_sonarr/service_sonarr.dart';
import 'package:service_speedtest_tracker/service_speedtest_tracker.dart';
import 'package:service_tautulli/service_tautulli.dart';
import 'package:service_rtorrent/service_rtorrent.dart';
import 'package:service_transmission/service_transmission.dart';
import 'package:service_tracearr/service_tracearr.dart';
import 'package:service_lidarr/service_lidarr.dart';
import 'package:service_unraid/service_unraid.dart';
import 'package:service_gluetun/service_gluetun.dart';
import 'package:service_navidrome/service_navidrome.dart';
import 'package:service_silo/service_silo.dart';
import 'package:service_ombi/service_ombi.dart';
import 'package:service_myspeed/service_myspeed.dart';
import 'package:service_adguard_home/service_adguard_home.dart';
import 'package:service_aria2/service_aria2.dart';
import 'package:service_cleanuparr/service_cleanuparr.dart';
import 'package:service_slskd/service_slskd.dart';
import 'package:service_bookorbit/service_bookorbit.dart';
import 'package:service_technitium/service_technitium.dart';

import 'dashboard_screen.dart';
import 'silo_search.dart';

/// Routes an instance to its service-specific screen, dispatching on
/// [ServiceKind]. The switch is exhaustive - every service has a UI module.
class ServiceDetailScreen extends ConsumerStatefulWidget {
  const ServiceDetailScreen({
    required this.kindName,
    required this.instanceId,
    super.key,
  });

  final String kindName;
  final String instanceId;

  @override
  ConsumerState<ServiceDetailScreen> createState() =>
      _ServiceDetailScreenState();
}

class _ServiceDetailScreenState extends ConsumerState<ServiceDetailScreen> {
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();

  @override
  Widget build(BuildContext context) {
    final Instance? instance =
        ref.watch(instanceByIdProvider(widget.instanceId));
    if (instance == null) {
      return const _NotFound();
    }
    if (instance.kind == ServiceKind.sonarr) {
      return SonarrHome(
        instance: instance,
        drawer: ServicesDrawer(
          instances: ref.watch(activeInstancesProvider),
          profile: ref.watch(activeProfileProvider),
        ),
      );
    }
    if (instance.kind == ServiceKind.radarr) {
      return RadarrHome(
        instance: instance,
        drawer: ServicesDrawer(
          instances: ref.watch(activeInstancesProvider),
          profile: ref.watch(activeProfileProvider),
        ),
      );
    }
    if (instance.kind == ServiceKind.lidarr) {
      return LidarrHome(
        instance: instance,
        drawer: ServicesDrawer(
          instances: ref.watch(activeInstancesProvider),
          profile: ref.watch(activeProfileProvider),
        ),
      );
    }
    if (instance.kind == ServiceKind.unraid) {
      return UnraidHome(
        instance: instance,
        drawer: ServicesDrawer(
          instances: ref.watch(activeInstancesProvider),
          profile: ref.watch(activeProfileProvider),
        ),
      );
    }
    if (instance.kind == ServiceKind.tracearr) {
      return TracearrHomeScreen(
        instance: instance,
        drawer: ServicesDrawer(
          instances: ref.watch(activeInstancesProvider),
          profile: ref.watch(activeProfileProvider),
        ),
      );
    }
    if (instance.kind == ServiceKind.qbittorrent) {
      return QbittorrentHome(
        instance: instance,
        drawer: ServicesDrawer(
          instances: ref.watch(activeInstancesProvider),
          profile: ref.watch(activeProfileProvider),
        ),
      );
    }
    if (instance.kind == ServiceKind.navidrome) {
      return NavidromeHome(
        instance: instance,
        drawer: ServicesDrawer(
          instances: ref.watch(activeInstancesProvider),
          profile: ref.watch(activeProfileProvider),
        ),
      );
    }
    if (instance.kind == ServiceKind.bookorbit) {
      return BookOrbitHome(
        instance: instance,
        drawer: ServicesDrawer(
          instances: ref.watch(activeInstancesProvider),
          profile: ref.watch(activeProfileProvider),
        ),
      );
    }
    if (instance.kind == ServiceKind.myspeed) {
      return MySpeedHome(
        instance: instance,
        drawer: ServicesDrawer(
          instances: ref.watch(activeInstancesProvider),
          profile: ref.watch(activeProfileProvider),
        ),
      );
    }
    if (instance.kind == ServiceKind.rtorrent) {
      return RtorrentHome(
        instance: instance,
        drawer: ServicesDrawer(
          instances: ref.watch(activeInstancesProvider),
          profile: ref.watch(activeProfileProvider),
        ),
      );
    }
    if (instance.kind == ServiceKind.transmission) {
      return TransmissionHome(
        instance: instance,
        drawer: ServicesDrawer(
          instances: ref.watch(activeInstancesProvider),
          profile: ref.watch(activeProfileProvider),
        ),
      );
    }
    if (instance.kind == ServiceKind.ombi) {
      return OmbiHome(
        instance: instance,
        drawer: ServicesDrawer(
          instances: ref.watch(activeInstancesProvider),
          profile: ref.watch(activeProfileProvider),
        ),
      );
    }
    if (instance.kind == ServiceKind.adguardHome) {
      return AdguardHomeShell(
        instance: instance,
        drawer: ServicesDrawer(
          instances: ref.watch(activeInstancesProvider),
          profile: ref.watch(activeProfileProvider),
        ),
      );
    }
    if (instance.kind == ServiceKind.aria2) {
      return Aria2Home(
        instance: instance,
        drawer: ServicesDrawer(
          instances: ref.watch(activeInstancesProvider),
          profile: ref.watch(activeProfileProvider),
        ),
      );
    }
    if (instance.kind == ServiceKind.cleanuparr) {
      return CleanuparrHome(
        instance: instance,
        drawer: ServicesDrawer(
          instances: ref.watch(activeInstancesProvider),
          profile: ref.watch(activeProfileProvider),
        ),
      );
    }
    if (instance.kind == ServiceKind.slskd) {
      return SlskdHome(
        instance: instance,
        drawer: ServicesDrawer(
          instances: ref.watch(activeInstancesProvider),
          profile: ref.watch(activeProfileProvider),
        ),
      );
    }
    if (instance.kind == ServiceKind.technitium) {
      return TechnitiumShell(
        instance: instance,
        drawer: ServicesDrawer(
          instances: ref.watch(activeInstancesProvider),
          profile: ref.watch(activeProfileProvider),
        ),
      );
    }
    return PopScope<Object?>(
        canPop: false,
        onPopInvokedWithResult: (bool didPop, Object? result) {
          if (didPop) return;
          // A back press while a drawer is open only closes that drawer.
          final ScaffoldState? scaffold = _scaffoldKey.currentState;
          if (scaffold?.isDrawerOpen ?? false) {
            scaffold!.closeDrawer();
            return;
          }
          if (scaffold?.isEndDrawerOpen ?? false) {
            scaffold!.closeEndDrawer();
            return;
          }
          context.goNamed(AtriumRoutes.dashboardName);
        },
        child: Scaffold(
          key: _scaffoldKey,
          // Fixed narrow edge zone so it does not eat the horizontal-scroll
          // gesture on the media-server poster/resume rows hosted here.
          drawerEdgeDragWidth: 32,
          drawer: ServicesDrawer(
            instances: ref.watch(activeInstancesProvider),
            profile: ref.watch(activeProfileProvider),
          ),
          endDrawer: switch (instance.kind) {
            ServiceKind.qbittorrent =>
              QbittorrentFilterDrawer(instance: instance),
            ServiceKind.deluge => DelugeFilterDrawer(instance: instance),
            _ => null,
          },
          appBar: AppBar(
            leading: Builder(
              builder: (BuildContext context) {
                return IconButton(
                  icon: const Icon(Icons.menu),
                  onPressed: () {
                    Scaffold.of(context).openDrawer();
                  },
                );
              },
            ),
            title: Row(
              children: <Widget>[
                Flexible(
                  child: Text(
                    instance.name,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (instance.kind.isBeta) ...<Widget>[
                  const SizedBox(width: Insets.sm),
                  const BetaBadge(),
                ],
              ],
            ),
            actions: <Widget>[
              if (instance.kind == ServiceKind.emby ||
                  instance.kind == ServiceKind.jellyfin ||
                  // Silo's Jellyfin-compatible surface searches like Jellyfin's.
                  instance.kind == ServiceKind.silo ||
                  instance.kind == ServiceKind.plex ||
                  instance.kind == ServiceKind.seerr ||
                  instance.kind == ServiceKind.navidrome)
                IconButton(
                  tooltip: 'Search',
                  icon: const Icon(Icons.search),
                  onPressed: () {
                    showSearch<void>(
                      context: context,
                      // Root navigator: the search page is pushed imperatively,
                      // so it must not ride the branch navigator (GoRouter shell
                      // rebuilds sweep it).
                      useRootNavigator: true,
                      delegate: switch (instance.kind) {
                        ServiceKind.emby =>
                          EmbySearchDelegate(instance: instance),
                        ServiceKind.plex =>
                          PlexSearchDelegate(instance: instance),
                        ServiceKind.seerr =>
                          SeerrSearchDelegate(instance: instance),
                        ServiceKind.navidrome =>
                          NavidromeSearchDelegate(instance: instance),
                        // Silo's search carries the request flow beside
                        // the library results - the generic delegate has
                        // no notion of a requestable section.
                        ServiceKind.silo =>
                          SiloSearchDelegate(instance: instance),
                        _ => JellyfinSearchDelegate(instance: instance),
                      },
                    );
                  },
                ),
              if (instance.kind == ServiceKind.navidrome)
                Consumer(
                  builder:
                      (BuildContext context, WidgetRef ref, Widget? child) {
                    final AsyncValue<NavidromeScanStatus> scanAsync =
                        ref.watch(navidromeScanStatusProvider(instance));
                    return IconButton(
                      tooltip: 'Quick scan library',
                      icon: scanAsync.maybeWhen(
                        data: (NavidromeScanStatus scan) => scan.scanning
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child:
                                    CircularProgressIndicator(strokeWidth: 2),
                              )
                            : const Icon(Icons.sync_rounded),
                        orElse: () => const Icon(Icons.sync_rounded),
                      ),
                      onPressed: () async {
                        try {
                          final NavidromeClient client = await ref
                              .read(navidromeClientProvider(instance).future);
                          await client.startScan();
                          ref.invalidate(
                            navidromeScanStatusProvider(instance),
                          );
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text(
                                  'Quick scan started (checking for new items)',
                                ),
                              ),
                            );
                          }
                        } catch (e) {
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text('Failed to start scan: $e'),
                              ),
                            );
                          }
                        }
                      },
                    );
                  },
                ),
              if (instance.kind == ServiceKind.emby)
                Consumer(
                  builder:
                      (BuildContext context, WidgetRef ref, Widget? child) {
                    final int activeTab =
                        ref.watch(embyActiveTabBarIndexProvider(instance));
                    if (activeTab == 0) {
                      return const SizedBox.shrink();
                    }
                    final EmbyViewMode viewMode =
                        ref.watch(embyViewModeProvider(instance));
                    return IconButton(
                      tooltip: viewMode == EmbyViewMode.grid
                          ? 'Switch to List View'
                          : 'Switch to Grid View',
                      icon: Icon(viewMode == EmbyViewMode.grid
                          ? Icons.view_headline
                          : Icons.grid_view),
                      onPressed: () {
                        ref
                                .read(embyViewModeProvider(instance).notifier)
                                .state =
                            viewMode == EmbyViewMode.grid
                                ? EmbyViewMode.list
                                : EmbyViewMode.grid;
                      },
                    );
                  },
                ),
              if (instance.kind == ServiceKind.qbittorrent)
                QbittorrentAppBarActions(instance: instance),
              if (instance.kind == ServiceKind.deluge)
                DelugeFilterAppBarAction(instance: instance),
              if (instance.kind == ServiceKind.emby ||
                  instance.kind == ServiceKind.jellyfin ||
                  instance.kind == ServiceKind.silo)
                IconButton(
                  tooltip: 'Settings',
                  icon: const Icon(Icons.settings),
                  onPressed: () => pushScreen<void>(
                    context,
                    instance.kind == ServiceKind.emby
                        ? EmbySettingsScreen(instance: instance)
                        : JellyfinSettingsScreen(instance: instance),
                  ),
                ),
            ],
          ),
          body: _bodyFor(instance),
        ));
  }

  Widget _bodyFor(Instance instance) {
    return switch (instance.kind) {
      // Sonarr, Radarr, Lidarr, and Tracearr never reach here: build() returns early.
      ServiceKind.sonarr => const SizedBox.shrink(),
      ServiceKind.radarr => const SizedBox.shrink(),
      ServiceKind.lidarr => const SizedBox.shrink(),
      // Owns its own scaffold, handled above.
      ServiceKind.unraid => const SizedBox.shrink(),
      ServiceKind.tracearr => const SizedBox.shrink(),
      ServiceKind.prowlarr => ProwlarrHome(instance: instance),
      ServiceKind.bazarr => BazarrHome(instance: instance),
      ServiceKind.seerr => SeerrHome(instance: instance),
      ServiceKind.tautulli => TautulliHome(instance: instance),
      ServiceKind.jellyfin => JellyfinHome(instance: instance),
      // Silo reuses the Jellyfin home; its jellycompat surface is Jellyfin's.
      // The Requests tab rides beside the libraries, fed by the native API -
      // the in-service list keeps the whole queue, the way the board's
      // stripe keeps only what needs attention.
      ServiceKind.silo => JellyfinHome(
          instance: instance,
          trailingTab: SiloRequestsTab(instance: instance),
          trailingTabLabel: 'Requests',
        ),
      ServiceKind.emby => EmbyHome(instance: instance),
      ServiceKind.plex => PlexHome(instance: instance),
      ServiceKind.qbittorrent => QbittorrentHome(instance: instance),
      ServiceKind.sabnzbd => SabnzbdHome(instance: instance),
      ServiceKind.nzbget => NzbgetHome(instance: instance),
      ServiceKind.deluge => DelugeHome(instance: instance),
      // Owns its own scaffold, handled above.
      ServiceKind.transmission => const SizedBox.shrink(),
      // Owns its own scaffold, handled above.
      ServiceKind.rtorrent => const SizedBox.shrink(),
      ServiceKind.glances => GlancesHome(instance: instance),
      ServiceKind.beszel => BeszelHome(instance: instance),
      ServiceKind.dashdot => DashdotHome(instance: instance),
      ServiceKind.speedtestTracker => SpeedtestTrackerHome(instance: instance),
      ServiceKind.gluetun => GluetunHome(instance: instance),
      ServiceKind.navidrome => const SizedBox.shrink(),
      // Owns its own scaffold, handled above.
      ServiceKind.ombi => const SizedBox.shrink(),
      ServiceKind.myspeed => const SizedBox.shrink(),
      // Owns its own scaffold, handled above.
      ServiceKind.adguardHome => const SizedBox.shrink(),
      // Owns its own scaffold, handled above.
      ServiceKind.aria2 => const SizedBox.shrink(),
      ServiceKind.cleanuparr => const SizedBox.shrink(),
      // Owns its own scaffold, handled above.
      ServiceKind.slskd => const SizedBox.shrink(),
      ServiceKind.gotify => GotifyHome(instance: instance),
      ServiceKind.technitium => const SizedBox.shrink(),
      // Owns its own scaffold, handled above.
      ServiceKind.bookorbit => const SizedBox.shrink(),
    };
  }
}

class _NotFound extends StatelessWidget {
  const _NotFound();

  @override
  Widget build(BuildContext context) {
    // The service route is top-level, so there is nothing beneath it to pop
    // to; route back presses to the dashboard instead of backgrounding the
    // app.
    return PopScope<Object?>(
      canPop: false,
      onPopInvokedWithResult: (bool didPop, Object? result) {
        if (didPop) return;
        context.goNamed(AtriumRoutes.dashboardName);
      },
      child: Scaffold(
        appBar: AppBar(
          leading: IconButton(
            tooltip: 'Back',
            icon: const Icon(Icons.arrow_back),
            onPressed: () => context.goNamed(AtriumRoutes.dashboardName),
          ),
        ),
        body: const ErrorView(
          title: 'Service not found',
          message: 'This instance may have been deleted.',
        ),
      ),
    );
  }
}
