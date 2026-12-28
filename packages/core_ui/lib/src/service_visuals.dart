import 'package:core_models/core_models.dart';
import 'package:flutter/material.dart';

/// Icon + brand-ish accent color for each [ServiceKind].
///
/// These are Material icons (no bundled brand logos) so the F-Droid build
/// carries no third-party trademarked assets. Colors are approximations of
/// each project's accent, used only as a tint behind the icon.
abstract final class ServiceVisuals {
  static IconData icon(ServiceKind kind) => switch (kind) {
        ServiceKind.sonarr => Icons.live_tv_outlined,
        ServiceKind.radarr => Icons.movie_outlined,
        ServiceKind.prowlarr => Icons.travel_explore_outlined,
        ServiceKind.bazarr => Icons.subtitles_outlined,
        ServiceKind.seerr => Icons.playlist_add_check_outlined,
        ServiceKind.tautulli => Icons.insights_outlined,
        ServiceKind.jellyfin => Icons.theaters_outlined,
        ServiceKind.emby => Icons.ondemand_video_outlined,
        ServiceKind.plex => Icons.play_circle_outline,
        ServiceKind.qbittorrent => Icons.cloud_download_outlined,
        ServiceKind.sabnzbd => Icons.downloading_outlined,
        ServiceKind.glances => Icons.memory_outlined,
        ServiceKind.speedtestTracker => Icons.speed_outlined,
        ServiceKind.nzbget => Icons.archive_outlined,
        ServiceKind.deluge => Icons.water_drop_outlined,
        ServiceKind.transmission => Icons.swap_vert_circle_outlined,
        ServiceKind.rtorrent => Icons.rocket_launch_outlined,
        ServiceKind.tracearr => Icons.track_changes_outlined,
        ServiceKind.beszel => Icons.monitor_heart_outlined,
        ServiceKind.dashdot => Icons.dashboard_outlined,
        ServiceKind.lidarr => Icons.album_outlined,
        ServiceKind.unraid => Icons.storage_rounded,
        ServiceKind.gluetun => Icons.shield_outlined,
        ServiceKind.navidrome => Icons.queue_music_rounded,
        // The bundled brand icon carries the real look; this is the
        // no-asset fallback only.
        ServiceKind.aurral => Icons.music_note_rounded,
        ServiceKind.ombi => Icons.movie_filter_outlined,
        ServiceKind.myspeed => Icons.network_check_outlined,
        ServiceKind.adguardHome => Icons.gpp_good_outlined,
        ServiceKind.aria2 => Icons.download_for_offline_outlined,
        ServiceKind.cleanuparr => Icons.cleaning_services_outlined,
        ServiceKind.slskd => Icons.library_music_outlined,
        ServiceKind.gotify => Icons.notifications_active_outlined,
        ServiceKind.technitium => Icons.dns_rounded,
        ServiceKind.bookorbit => Icons.auto_stories_outlined,
      };

  static Color accent(ServiceKind kind) => switch (kind) {
        ServiceKind.sonarr => const Color(0xFF3FAFE4),
        ServiceKind.radarr => const Color(0xFFFFC230),
        ServiceKind.prowlarr => const Color(0xFFE56F2C),
        ServiceKind.bazarr => const Color(0xFF6C8EBF),
        ServiceKind.seerr => const Color(0xFF6366F1),
        ServiceKind.tautulli => const Color(0xFFDBA81C),
        ServiceKind.jellyfin => const Color(0xFF00A4DC),
        ServiceKind.emby => const Color(0xFF52B54B),
        ServiceKind.plex => const Color(0xFFE5A00D),
        ServiceKind.qbittorrent => const Color(0xFF2F67BA),
        ServiceKind.sabnzbd => const Color(0xFFFFD24D),
        ServiceKind.glances => const Color(0xFF10B981),
        ServiceKind.speedtestTracker => const Color(0xFF2563EB),
        ServiceKind.nzbget => const Color(0xFF60BB46),
        ServiceKind.deluge => const Color(0xFF3D5AFE),
        ServiceKind.transmission => const Color(0xFFD9302A),
        ServiceKind.rtorrent => const Color(0xFF3AB54A),
        ServiceKind.tracearr => const Color(0xFF4CAF50),
        ServiceKind.beszel => const Color(0xFF607D8B),
        ServiceKind.dashdot => const Color(0xFFE9433B),
        ServiceKind.lidarr => const Color(0xFF00C7A9),
        ServiceKind.unraid => const Color(0xFFF15A2C),
        ServiceKind.gluetun => const Color(0xFF3B82F6),
        ServiceKind.navidrome => const Color(0xFF0086D6),
        // Sampled from the bundled Aurral brand icon (its lime accent).
        ServiceKind.aurral => const Color(0xFF84CC16),
        ServiceKind.ombi => const Color(0xFFDF691A),
        ServiceKind.myspeed => const Color(0xFF06B6D4),
        ServiceKind.adguardHome => const Color(0xFF68BC71),
        ServiceKind.aria2 => const Color(0xFF2F6FA8),
        ServiceKind.cleanuparr => const Color(0xFF7C3AED),
        ServiceKind.slskd => const Color(0xFF007ACC),
        ServiceKind.gotify => const Color(0xFF71CAEE),
        ServiceKind.technitium => const Color(0xFF0078D7),
        // BookOrbit's site primary (--sh-primary).
        ServiceKind.bookorbit => const Color(0xFF1D4ED8),
      };

  /// Human label for a [ServiceRole] section header.
  static String roleLabel(ServiceRole role) => switch (role) {
        ServiceRole.automation => 'Automation',
        ServiceRole.requests => 'Requests',
        ServiceRole.analytics => 'Analytics',
        ServiceRole.mediaServer => 'Media servers',
        ServiceRole.downloader => 'Download clients',
        ServiceRole.extra => 'Extra',
      };
}
