import 'package:flutter/foundation.dart';

/// A category of change within a release, rendered as a colored label.
enum ChangeCategory { added, improved, fixed }

/// One category's bullets within a release.
@immutable
class ChangeGroup {
  const ChangeGroup(this.category, this.items);
  final ChangeCategory category;
  final List<String> items;
}

/// One version and what changed in it.
@immutable
class ReleaseNote {
  const ReleaseNote({
    required this.version,
    required this.date,
    required this.groups,
  });
  final String version;
  final String date;
  final List<ChangeGroup> groups;
}

/// Newest first. Update alongside appVersion and the pubspec at each release.
const List<ReleaseNote> releaseNotes = <ReleaseNote>[
  ReleaseNote(
    version: '1.14.0',
    date: '2026-12-26',
    groups: <ChangeGroup>[
      ChangeGroup(ChangeCategory.added, <String>[
        'BookOrbit (beta): browse your libraries and bookshelves, search, request books and audiobooks (admins pick the library), cancel requests, open a book in the BookOrbit app or a browser, and a dashboard widget with recent requests and recently added books.',
        'Upcoming home screen widgets: the next 7 days from Sonarr, Radarr and Lidarr, as a list or as posters.',
        'Client certificates: import a .p12 in Settings > Network > Client certificate, then turn on "Use client certificate" for each service behind your mTLS proxy.',
        "Proxy: send a service's external URL through a SOCKS5 or HTTP proxy, such as Tailscale's userspace proxy. Set it up in Settings > Network > Proxy and turn on \"Use proxy\" per service.",
        "Saved addresses: save your server's internal and external address once in Settings > Network > Saved addresses, and new services fill in their URLs from it.",
        'Seerr: add a movie or show to your watchlist, or take it off, with the bookmark next to Request.',
      ]),
      ChangeGroup(ChangeCategory.improved, <String>[
        'qBittorrent remembers your filters for each server, puts a dot on the filter button while one is on, and offers "Clear filters" when they hide every torrent.',
      ]),
    ],
  ),
  ReleaseNote(
    version: '1.13.0',
    date: '2026-12-10',
    groups: <ChangeGroup>[
      ChangeGroup(ChangeCategory.added, <String>[
        'Technitium DNS Server (beta): protection switch with timed pauses, statistics and top lists, a query log with one-tap block and allow, blocked and allowed zones, block lists, DNS zones and records, server settings and a dashboard widget.',
        'Gotify (beta): read your notifications by application, load older ones, delete one or clear a feed, and a dashboard widget.',
        "Long-press Atrium's launcher icon to open one of your services. Pick which ones in Settings > Sidebar > Launcher shortcuts.",
        "rTorrent: select several torrents with a long-press to start, stop, recheck, label or remove them together.",
        "rTorrent: Settings and Activity tabs. Settings changes rTorrent's speed, peer, network and disk settings while it runs; Activity lists errors, then finished and added torrents.",
        'rTorrent: add a torrent with a label and pick its folder from the ones in use; switch trackers on and off and add new ones.',
        'Glances 5 works, alongside Glances 4. Atrium detects which one it is talking to.',
        'Glances can sign in with a username and password, for a Glances that has a password set.',
      ]),
      ChangeGroup(ChangeCategory.improved, <String>[
        "rTorrent's torrent list is rebuilt: search, sort, a status menu with counts, label chips, live download and upload graphs, and rows with a progress bar that show ratio and amount uploaded once a torrent is finished.",
        "rTorrent's torrent screen is rebuilt with Info, Files, Peers and Trackers tabs, a folder tree with priorities per folder, labels and Set location.",
        "The Glances dashboard card shows CPU, memory, GPU, network and storage as tiles with live graphs.",
        'The calendar and the Upcoming releases widget show one row per show per day, with the other episodes behind "+N more".',
      ]),
      ChangeGroup(ChangeCategory.fixed, <String>[
        "Seerr posters load when Seerr's Image Caching is off.",
        'Seerr watchlist titles open the right movie or show and show their posters.',
        "Tracearr's today stats and 7-day activity follow your phone's timezone, with one bar per day.",
      ]),
    ],
  ),
  ReleaseNote(
    version: '1.12.0',
    date: '2026-11-24',
    groups: <ChangeGroup>[
      ChangeGroup(ChangeCategory.added, <String>[
        'Prowlarr search can be narrowed to the indexers and categories you pick, or to all torrent or all Usenet indexers, from one filter button next to the search bar.',
        "Prowlarr can search by type: TV, Movie, Audio or Book. Each type shows chips for the parameters it takes, such as ImdbId or Season, which put the {ImdbId:} token in for you.",
        "qBittorrent shows what each torrent has uploaded and downloaded since qBittorrent started: beside the all-time totals on the torrent's screen, and on the cards while the list is sorted by session upload or download.",
        "A torrent's category can be changed from its own screen: tap Category on the Overview tab. The current category is ticked.",
      ]),
      ChangeGroup(ChangeCategory.improved, <String>[
        "The calendar's list view opens at today, or at the next day with releases, instead of the start of the month.",
        "rTorrent's Test connection looks for rTorrent beneath the address you gave, such as ruTorrent's httprpc plugin, and offers the address it found. When it finds nothing it says where rTorrent usually is.",
      ]),
      ChangeGroup(ChangeCategory.fixed, <String>[
        'API keys and tokens are no longer part of the address of poster and artwork requests to Radarr, Sonarr, Lidarr, Plex, Jellyfin and Emby. They travel in a header, like every other request, so a reverse proxy no longer writes them to its access log.',
        "Lidarr's log file download saves the file through the app instead of opening the browser on an address carrying the API key.",
        "rTorrent through ruTorrent's httprpc plugin works behind nginx.",
        'qBittorrent cards keep their speeds, ratio and ETA inside the card on narrow phones and with large text.',
      ]),
    ],
  ),
  ReleaseNote(
    version: '1.11.0',
    date: '2026-11-18',
    groups: <ChangeGroup>[
      ChangeGroup(ChangeCategory.added, <String>[
        'Share a movie or show to Atrium from another app to add it to Radarr or Sonarr. IMDb, TMDB, Letterboxd and Trakt links work, and so does a plain title. If it is already in your library its screen opens, otherwise the usual add sheet.',
        'atrium:// links open Atrium at a service, a movie or a show, so a ntfy notification, a Tasker task or a shell command can take you straight there. For example atrium://sonarr/series?tvdb=81189. A link only ever opens a screen; adding still takes your tap.',
        'The Radarr, Sonarr and Lidarr add sheets start from the choices you made on the last add to the same instance: root folder, quality profile, monitoring, search on add and the rest. Tags are not carried over.',
      ]),
      ChangeGroup(ChangeCategory.improved, <String>[
        "The Radarr and Sonarr search screens close themselves after an add, and opening a title that is already in your library no longer holds up the next share or link.",
      ]),
    ],
  ),
  ReleaseNote(
    version: '1.10.2',
    date: '2026-11-09',
    groups: <ChangeGroup>[
      ChangeGroup(ChangeCategory.added, <String>[
        "Seerr can sign in with one person's own account instead of the API key: a Seerr account, or a Jellyfin or Emby one. The screens then follow that account's Seerr permissions, so friends and family can request without being handed the admin key.",
        "qBittorrent can edit a torrent's trackers. Edit trackers opens them as text, one URL per line with a blank line between tiers, and shows what Save will add and remove. Each tracker's menu can copy, edit or remove it, and rows show their tier.",
      ]),
      ChangeGroup(ChangeCategory.fixed, <String>[
        'Lidarr artwork loads when Lidarr runs under a URL Base or behind a sign-in portal that only lets /api through, and it comes from the address Atrium is connected to, so covers show away from home too.',
        "Seerr's Test connection and status check that the API key actually works. Before, any key passed.",
        "qBittorrent's Tracker error and Unreachable states no longer show as Unknown.",
      ]),
    ],
  ),
  ReleaseNote(
    version: '1.10.1',
    date: '2026-11-02',
    groups: <ChangeGroup>[
      ChangeGroup(ChangeCategory.improved, <String>[
        'Deluge is redesigned to match qBittorrent and Transmission. Download, upload and free space sit on three tiles with the session pause and speed limits under them, and adding a torrent moves to a floating button. The state filters move into a side drawer, with a Filtered strip and a dot on the filter button while one is on. Torrents show as cards with their speeds, ratio and ETA, with the actions on a long press, and the detail screen is built from panels, with peer country flags and a menu holding every torrent action.',
        "The calendar's downloaded marker follows your theme's colours.",
      ]),
      ChangeGroup(ChangeCategory.fixed, <String>[
        'On the slskd Transfers and Search tabs, pull to refresh shows below the search bar instead of over it.',
        "slskd's version shows as 0.26.2 rather than 0.26.2.0.",
        "slskd's Logs tab explains that the API key needs the Administrator role instead of showing a raw error.",
        "Deluge's Active filter lists the torrents that are moving, and a paused or finished torrent no longer shows a fading speed and an ETA.",
        "Closing Transmission's add sheet while a torrent is still being added no longer reports the add as failed.",
        "Cleanuparr's error messages are readable on their red background.",
        'The service form rejects a malformed second URL even when the first one is valid.',
      ]),
    ],
  ),
  ReleaseNote(
    version: '1.10.0',
    date: '2026-11-02',
    groups: <ChangeGroup>[
      ChangeGroup(ChangeCategory.added, <String>[
        "slskd, the Soulseek client, is a supported service, in beta. Transfers lists downloads and uploads by peer and folder or as one list. Search shows results as albums or tracks, with format, bitrate and free slot filters and a one-tap album download. Browse opens a peer's shares as a folder tree, Community holds direct messages and chat rooms, and System covers the server connection, shares, logs and transfer statistics.",
        "aria2 is a supported service, in beta. Downloads can be filtered by state, searched, sorted, and paused, resumed or removed in bulk, and a download opens with its files, peers, mirrors and its own speed limits. Add by link, magnet, .torrent or .metalink, and edit the daemon's settings. aria2 also shows in Active downloads and Activity, and takes shared torrents.",
        'Cleanuparr is a supported service, in beta, listed under a new Extra group in the sidebar and when adding a service. Overview shows malware blocked, active strikes, cleaned torrents and the background tasks, Strikes lists the downloads holding strikes, and Events is the audit log. A dashboard widget says whether the queues are clean.',
        'AdGuard Home has a Filters tab, with blocklists and allowlists, custom rules, blocked services with their schedule, DNS rewrites and Check a host, and a Settings tab, with the DNS servers, caching, access, query log and statistics retention, encryption, DHCP and the update check.',
        'Seerr requests can be filtered by status: Pending, Approved, Completed, Declined and Failed.',
        'qBittorrent shows its external IPv4 and IPv6 address in Settings > System, on qBittorrent 5.0 and later.',
      ]),
      ChangeGroup(ChangeCategory.improved, <String>[
        'Adding a service starts from a searchable grid of every service, grouped by category, and the form opens set up for the one you pick.',
        "Transmission is rebuilt around a filter drawer with the web UI's state filters plus trackers and labels.",
        'The calendar remembers whether you last used the list or the month view.',
        'AdGuard Home is out of beta.',
      ]),
      ChangeGroup(ChangeCategory.fixed, <String>[
        "The qBittorrent Delete action uses the theme's error colour in light and dark mode.",
      ]),
    ],
  ),
  ReleaseNote(
    version: '1.9.1',
    date: '2026-10-19',
    groups: <ChangeGroup>[
      ChangeGroup(ChangeCategory.improved, <String>[
        'The qBittorrent torrent list asks only for what changed since the last refresh, the way the qBittorrent web UI does, so a large library loads faster and uses far less data. How often it refreshes is now set per instance in its form, 5 seconds by default (it was 3).',
      ]),
      ChangeGroup(ChangeCategory.fixed, <String>[
        'The Seerr requests list no longer reloads forever on servers with many requests.',
        'Posters and other artwork load from an instance with "Allow self-signed certificates" turned on.',
      ]),
    ],
  ),
  ReleaseNote(
    version: '1.9.0',
    date: '2026-10-08',
    groups: <ChangeGroup>[
      ChangeGroup(ChangeCategory.added, <String>[
        'AdGuard Home is a supported service, in beta. Home turns protection on or off, or pauses it for a time, and shows the DNS statistics with the top clients, domains and upstreams, where a domain can be blocked or unblocked from its row. The Query log is searched and filtered the way the web UI does it, and a query opens in full, to block or unblock its name for everyone or for one client, or to disallow the client. Clients lists the persistent and runtime clients, and a persistent client can be added, changed or deleted, with its own protection settings, blocked services and upstream servers. A dashboard widget shows the state, with Pause and Resume. The filter lists and the settings of the server are still to come.',
        'AdGuard Home locks an address out after a few wrong sign-ins, so a wrong password is tried once and nothing more is sent until you tap Try again.',
        'Sonarr and Radarr offer the custom filters saved on your server in the sort and filter sheet.',
      ]),
      ChangeGroup(ChangeCategory.improved, <String>[
        'Ombi is out of beta.',
      ]),
    ],
  ),
  ReleaseNote(
    version: '1.8.0',
    date: '2026-10-03',
    groups: <ChangeGroup>[
      ChangeGroup(ChangeCategory.added, <String>[
        'Radarr monitors collections. Adding a movie that belongs to one offers to monitor the whole collection, and the movie screen shows the collection with a button to monitor or unmonitor it.',
        'qBittorrent marks torrents as private or public. The badge is in the list on qBittorrent 5.0 and later, and on the torrent screen from 4.5.1.',
        'A profile can be renamed from its card.',
      ]),
      ChangeGroup(ChangeCategory.improved, <String>[
        'Ombi has a new look: Requests and Discover as its two tabs, a count on each filter chip, request cards with the poster, status and who asked, richer Discover and search cards, and a sheet for a title with its details and the request button.',
        'Navidrome is out of beta. Playlists are a grid of covers like the albums, and an album opens with the artist across the banner and the cover beside the title.',
        'Lidarr and Unraid are out of beta.',
      ]),
      ChangeGroup(ChangeCategory.fixed, <String>[
        'Ombi request times are no longer off by your timezone.',
        'An Ombi request shows its denial reason only while it is denied, not after it has been approved again.',
        'Navidrome artist section headers fit the longer group names a server uses, such as X-Z and [Unknown].',
        'The Navidrome album and playlist grids no longer overflow at large text sizes.',
      ]),
    ],
  ),
  ReleaseNote(
    version: '1.7.0',
    date: '2026-09-21',
    groups: <ChangeGroup>[
      ChangeGroup(ChangeCategory.added, <String>[
        'MySpeed is a supported service. Its Status tab shows whether a test is running and can start one, with the last day of results beneath; History lists every test with averages and a search by id; Config shows the schedule, the provider and the storage figures. Password-protected instances work, and a dashboard widget shows the latest figures and runs a test from the board.',
        'Ombi is a supported service, in beta. Requests for movies, TV and music are listed the way the Requests page in Ombi lists them, with approve, deny with a reason, and delete. Search and a Discover tab of popular and upcoming titles let you request from the app, and the requests appear on the Requests widget of the dashboard.',
        'Navidrome is a supported service, in beta. Browse artists and albums with banners and biographies, rate them and mark favourites, keep playlists, search the library and start a quick scan.',
        'Gluetun is a supported service. See the public address, location and forwarded port of the VPN, reconnect it in one tap, and stop the VPN or DNS behind a confirmation. A dashboard widget shows its status, and a control server that runs without an API key can be added without one.',
        'A dashdot dashboard widget: CPU, memory and disk rings with network up and down, temperature and uptime, one block per instance.',
        'Transmission does everything its web UI does and is out of beta: the nine filters, tracker and label chips, search, ten sort orders, compact rows, selection with bulk actions, every torrent action including set location, rename, labels and queue moves, a detail screen with everything the inspector shows plus a folder tree, peer flags and tracker tiers, and a Settings tab for the Torrents, Speed, Peers and Network preferences with statistics, a port test and a blocklist update. Adding a torrent fills in the folder the server uses and shows its free space.',
        'qBittorrent has an execution log tab, read when you open it, with copy.',
        'The Plex form can sign in at plex.tv and fill in a server that answers, instead of asking for a token.',
        'The search typed in the Sonarr or Radarr list carries over to the Add screen.',
      ]),
      ChangeGroup(ChangeCategory.improved, <String>[
        'The Transmission screens follow the same look as qBittorrent, and back unwinds a selection, then the tab, then the drawer before it leaves the screen.',
      ]),
      ChangeGroup(ChangeCategory.fixed, <String>[
        'Saving an instance no longer drops the custom headers set for it.',
        'The qBittorrent settings list the network interfaces the server actually has.',
        'Navidrome signs its requests the way Subsonic expects and reports a rejected password instead of hiding it.',
      ]),
    ],
  ),
  ReleaseNote(
    version: '1.6.1',
    date: '2026-09-11',
    groups: <ChangeGroup>[
      ChangeGroup(ChangeCategory.added, <String>[
        'A Wake-on-LAN widget for the dashboard. The machines you have set up can be woken with one tap from the board, without going into settings to find them. It tells you the magic packet was sent rather than that the machine woke, since nothing answers one and a machine takes a while to come up.',
        'Adding a torrent in qBittorrent fills in the save path from the server, using its default location or the path the chosen category defines, so it no longer has to be typed out for every torrent.',
        'The sidebar can be pulled down to refresh the health of every service. It also checks again when you open it if the last check is more than a minute old, and keeps them current every 30 seconds while it stays open.',
      ]),
      ChangeGroup(ChangeCategory.improved, <String>[
        'Custom headers warn you when a header will not survive the trip. Several services use Authorization for their own sign-in and overwrite yours, and qBittorrent refuses one it did not issue, so the warning names the affected services and suggests Proxy-Authorization, which works wherever your proxy accepts it.',
        'The health check no longer mistakes the login page of a reverse proxy for a working server. It used to follow the redirect to a sign-in page, get a normal answer back, and report the service as online. It now recognises a login page and shows a warning instead.',
      ]),
      ChangeGroup(ChangeCategory.fixed, <String>[
        'Posters and backdrops load behind a reverse proxy. Artwork never carried your custom headers, so behind Authelia, Cloudflare Access or similar every image was refused and came up blank while the rest of the app worked.',
        'Headers set for the whole profile now reach every request. Test connection, the health dot on each service, and the Beszel, dashdot and Glances clients all dropped them, which is why Test connection could fail while the app itself worked fine.',
        'The Active downloads widget shows what is actually downloading. It sorted purely by progress, so a queue of nearly finished torrents could push the one live download off the card.',
      ]),
    ],
  ),
  ReleaseNote(
    version: '1.6.0',
    date: '2026-08-30',
    groups: <ChangeGroup>[
      ChangeGroup(ChangeCategory.added, <String>[
        'Unraid is now a supported service. The array tab shows parity and data disks with per-disk usage, temperature and health, alongside the state of the last parity check. The system tab covers per-core CPU load, memory, network, and an About card naming the processor, uptime, kernel, memory slots and hostname. Docker containers list with their ports and uptime, open to a detail sheet, and can be started, stopped, paused and resumed. Virtual machines can be started, shut down, paused, resumed, rebooted, force stopped and reset. It is marked beta while it settles in.',
        'Radarr and Sonarr interactive search can open a release on its torrent or indexer page, so you can look it over before grabbing it, and copy its download URL or magnet link.',
      ]),
      ChangeGroup(ChangeCategory.improved, <String>[
        'qBittorrent remembers how you sorted the list. Whatever you last chose is what you get next time you open the app, kept separately for each server, rather than resetting to newest first on every launch.',
        'The dashboard only offers widgets something you have configured can actually fill, and says which service a widget is waiting on rather than adding an empty card.',
      ]),
      ChangeGroup(ChangeCategory.fixed, <String>[
        'The filter button on the qBittorrent screen opens the filter drawer again. It had been asking the wrong part of the screen, which answered by doing nothing at all, so the button looked dead while swiping in from the edge still worked.',
        'When a server refuses a request with 401 or 403, Atrium now shows the reason the server gave instead of replacing it with a generic authentication message. A refusal that turns out to be a cross-site check rather than a bad key now says so.',
      ]),
    ],
  ),
  ReleaseNote(
    version: '1.5.1',
    date: '2026-08-26',
    groups: <ChangeGroup>[
      ChangeGroup(ChangeCategory.fixed, <String>[
        'Adding things in Lidarr works again. Adding an artist, indexer, download client, import list, notification, tag, root folder, custom format or any of the profiles was refused by the server, as was grabbing a release from an interactive search. Atrium was sending empty fields that Lidarr will not accept, and it rejected the whole request without saying which part it disliked.',
        'Interactive search no longer fails on Lidarr nightly and on builds with plugins installed. Those versions name their download protocols differently, and a single name Atrium did not recognise discarded the entire list of results rather than that one field.',
        'Lidarr screens no longer run off the edge at large system text sizes, in the track file editor, the unmapped files list and artist history.',
      ]),
      ChangeGroup(ChangeCategory.improved, <String>[
        'Lidarr activity history keeps loading as you scroll instead of stopping at the first page.',
      ]),
    ],
  ),
  ReleaseNote(
    version: '1.5.0',
    date: '2026-08-23',
    groups: <ChangeGroup>[
      ChangeGroup(ChangeCategory.added, <String>[
        'Lidarr is now a supported service: artists and discography, album and track detail, wanted, queue and history, the full settings tree, an in-app log reader, and album releases in the calendar. It is marked beta while it settles in.',
        'qBittorrent gained a settings page covering what its own web interface offers, across system, behaviour, downloads, connection, speed, BitTorrent, RSS, web UI and advanced.',
        'qBittorrent torrents can be moved around the queue, to the top, up, down or to the bottom, one at a time or several at once, and the list can be sorted by queue position.',
        'The app icon now follows your system palette when Android themed icons are switched on.',
      ]),
      ChangeGroup(ChangeCategory.improved, <String>[
        'The qBittorrent screen leads with your totals, active downloads and what is seeding, with search and start or stop everything to hand, and splits the torrent list and settings across two tabs.',
      ]),
      ChangeGroup(ChangeCategory.fixed, <String>[
        'Changing a qBittorrent setting that would cut Atrium off from the server now asks first. Moving the web UI address or port leaves the app unable to reach it, and turning off CSRF or clickjacking protection weakens the server, so each explains what it will do before going ahead.',
      ]),
    ],
  ),
  ReleaseNote(
    version: '1.4.2',
    date: '2026-08-21',
    groups: <ChangeGroup>[
      ChangeGroup(ChangeCategory.added, <String>[
        'qBittorrent can skip the hash check when you add a torrent whose files are already on disk, instead of rechecking the whole thing.',
        'qBittorrent torrents can be filtered by tracker, with a count next to each one.',
        'The calendar can show unmonitored releases as well as monitored ones, and remembers which you chose.',
      ]),
      ChangeGroup(ChangeCategory.improved, <String>[
        'Tapping a transfer in Activity opens that torrent, movie or series directly instead of dropping you on the service to find it again. Works for qBittorrent, Deluge, Transmission, rTorrent, Sonarr and Radarr.',
        'A tracker message in qBittorrent now wraps instead of being cut off, so you can read why a tracker is not working.',
      ]),
      ChangeGroup(ChangeCategory.fixed, <String>[
        'Cover art is no longer blank when Sonarr or Radarr is served from a subpath with a URL Base configured.',
        'The calendar no longer labels an episode as monitored when the series it belongs to is not.',
      ]),
    ],
  ),
  ReleaseNote(
    version: '1.4.1',
    date: '2026-08-15',
    groups: <ChangeGroup>[
      ChangeGroup(ChangeCategory.added, <String>[
        'Interactive search in Sonarr and Radarr now shows the custom format score and the formats each release matched, sorted best match first.',
      ]),
      ChangeGroup(ChangeCategory.improved, <String>[
        'Tracearr has been rebuilt: an overview of your whole fleet, live streams with playback diagnostics, a media catalog with per-server availability, user profiles, and a security ledger.',
        'Tracearr is no longer marked beta.',
        'When a server asks you to slow down, Atrium now waits the time it asked for and retries instead of showing an error.',
        'Lists that load more as you scroll now tell you when you have reached the end.',
      ]),
      ChangeGroup(ChangeCategory.fixed, <String>[
        'Tracearr no longer keeps polling a screen you have left, and its artwork cache no longer grows without limit.',
        'Marking a Tracearr security incident as reviewed now says plainly that it is only stored on this device.',
        'One unreadable item no longer blanks a whole Tracearr list.',
      ]),
    ],
  ),
  ReleaseNote(
    version: '1.4.0',
    date: '2026-08-13',
    groups: <ChangeGroup>[
      ChangeGroup(ChangeCategory.added, <String>[
        'Beszel is now a supported service: see your systems, their live metrics, and a detailed screen for each one.',
        'dashdot is now a supported service too, with live CPU, memory, disk, and GPU rings and a system information tab.',
        'qBittorrent gained tag management: filter your torrents by tag, and copy a tracker URL straight from the trackers list.',
      ]),
      ChangeGroup(ChangeCategory.improved, <String>[
        'The Files tab now shows the full file name instead of cutting it off.',
        'rTorrent, Deluge, Transmission, SABnzbd, and Speedtest Tracker now use their own icons.',
        'Tracearr, Transmission, Deluge, and rTorrent are marked as beta so you know what is still settling in.',
      ]),
      ChangeGroup(ChangeCategory.fixed, <String>[
        'Testing a connection now checks your credentials for Beszel and for qBittorrent API keys, instead of only checking that the server answers.',
        'The Deluge torrent detail screen no longer crashes on some torrents.',
        'Scrolling is smoother in Emby, Jellyfin, and Beszel.',
      ]),
    ],
  ),
  ReleaseNote(
    version: '1.3.3',
    date: '2026-08-07',
    groups: <ChangeGroup>[
      ChangeGroup(ChangeCategory.added, <String>[
        'Delete a film or an episode from disk while keeping it in your library, so you free the space without losing the entry. Tick unmonitor at the same time and it will not simply download again.',
        'The same thing in bulk: select several films or series, choose Delete files only, and the entries stay behind.',
        'Radarr can be sorted ascending or descending.',
      ]),
      ChangeGroup(ChangeCategory.fixed, <String>[
        'Lists no longer run underneath the system navigation buttons at the bottom of the screen.',
        'The buttons on a film or series detail screen no longer wrap onto a second line on narrower phones.',
      ]),
    ],
  ),
  ReleaseNote(
    version: '1.3.2',
    date: '2026-08-07',
    groups: <ChangeGroup>[
      ChangeGroup(ChangeCategory.added, <String>[
        'Share a whole batch of .torrent files at once and Atrium adds them together, rather than one share at a time.',
        'Tracearr gained detail screens: tap a title to see its statistics and who has been watching it, or tap an account to see what they have played.',
      ]),
      ChangeGroup(ChangeCategory.improved, <String>[
        'Tracearr now talks to its public API and asks for an API key instead of a username and password. Open Tracearr, go to Settings, API Key, Generate Key, and paste that into the instance. If you had Tracearr set up before, you will need to do this once.',
        'That public API covers less than the one Atrium used before, so if there is something from Tracearr you want here and cannot find, open a feature request on GitHub and we will see what we can reach.',
        'Sonarr and Radarr remember whether you left them in grid or list view.',
      ]),
      ChangeGroup(ChangeCategory.fixed, <String>[
        'The bottom navigation bar no longer has its icons clipped on phones using three-button navigation.',
        'Recently Downloaded no longer repeats the same episode or film several times, and a season that arrived in one go now reads as a single entry.',
        'Tracearr instances that were answering perfectly no longer report that the server could not be reached when you test the connection.',
        'The Emby search bar lines up with the rest of the screen.',
      ]),
    ],
  ),
  ReleaseNote(
    version: '1.3.1',
    date: '2026-08-06',
    groups: <ChangeGroup>[
      ChangeGroup(ChangeCategory.added, <String>[
        'Atrium now turns up in the list when you tap a .torrent file or open a magnet link, and in the share sheet when you share either from another app.',
        'If you have more than one torrent client set up it asks which one to send it to, otherwise it goes straight there.',
        'Either way the usual add sheet opens with the link or file already filled in, so the save path, category and start-paused choices are still yours.',
        'Share several in a row and they queue up one after another rather than only the first arriving.',
      ]),
    ],
  ),
  ReleaseNote(
    version: '1.3.0',
    date: '2026-08-04',
    groups: <ChangeGroup>[
      ChangeGroup(ChangeCategory.added, <String>[
        'Deluge, Transmission and rTorrent are now services you can add, so every common torrent client is covered alongside qBittorrent.',
        'Each one gives you a live torrent list with start, stop, remove, recheck and reannounce, filter chips, sorting, global speed limits, and a detail screen with files, peers and trackers.',
        'Add a torrent by magnet link, .torrent URL or file, and pick where it lands.',
        'Tracearr is now a service you can add: who is streaming right now, watch and library statistics, history, and a map of where accounts are being used from.',
        'Atrium builds for iOS. There is no download, since the licence rules out the App Store, so you build and sideload it yourself. It has not run on real hardware yet, so expect rough edges.',
      ]),
      ChangeGroup(ChangeCategory.improved, <String>[
        'The torrent screens lead with the two live speeds, and a transfer that is actually moving gets a wavy progress bar so you can tell at a glance which ones are running.',
        'A finished torrent shows its share ratio in the progress bar instead of sitting at 100 percent saying nothing.',
        'Detail screens now open over the whole screen rather than inside the tab.',
      ]),
      ChangeGroup(ChangeCategory.fixed, <String>[
        'Screens that took longer to load than their refresh interval could restart forever and never finish loading. They now wait for a refresh to finish before scheduling the next, and back off when a server is not answering.',
        'A server that stays unreachable no longer flashes a spinner over the error every few seconds.',
      ]),
    ],
  ),
  ReleaseNote(
    version: '1.2.0',
    date: '2026-07-29',
    groups: <ChangeGroup>[
      ChangeGroup(ChangeCategory.added, <String>[
        'NZBGet is now a service you can add, with a live queue you can drag to reorder, pause and resume item by item, and delete from.',
        'Add an NZB from the app by pasting a URL or picking an .nzb file, and change an item\'s priority or category once it is queued.',
        'Set a download speed limit, or lift it, without leaving the queue.',
        'NZBGet history lists completed and failed downloads, with retry on the ones that failed.',
      ]),
      ChangeGroup(ChangeCategory.improved, <String>[
        'NZBGet downloads show up in the Active downloads widget and the Activity tab alongside your other download clients.',
      ]),
    ],
  ),
  ReleaseNote(
    version: '1.1.1',
    date: '2026-07-24',
    groups: <ChangeGroup>[
      ChangeGroup(ChangeCategory.added, <String>[
        'Check for updates from Settings, About. See whether a newer version is out and open its release page. Atrium never installs updates itself.',
        'When an update is available, the Change log shows it at the top with the release notes read inline.',
      ]),
      ChangeGroup(ChangeCategory.improved, <String>[
        'The Change log is now per-version cards with New, Improved and Fixed labels in your accent colors, dates, and an Installed marker.',
      ]),
    ],
  ),
  ReleaseNote(
    version: '1.1.0',
    date: '2026-07-23',
    groups: <ChangeGroup>[
      ChangeGroup(ChangeCategory.added, <String>[
        'Speedtest Tracker service, follow your download, upload and ping speeds from the dashboard.',
        'Test Connection button on every service, check the URL and login before you save.',
      ]),
    ],
  ),
  ReleaseNote(
    version: '1.0.7',
    date: '2026-07-19',
    groups: <ChangeGroup>[
      ChangeGroup(ChangeCategory.added, <String>[
        'Radarr settings now match Sonarr\'s, configurable to the same depth.',
      ]),
      ChangeGroup(ChangeCategory.improved, <String>[
        'New theming engine with a cleaner, flatter look and a live-updating Settings preview.',
        'Glances gauges follow your theme instead of fixed colors.',
        'Logs keep loading as you scroll instead of stopping after the first page.',
        'Series and movie detail screens scroll noticeably more smoothly.',
      ]),
      ChangeGroup(ChangeCategory.fixed, <String>[
        'Scrolling no longer over-stretches at the edges.',
        'Dashboard widgets keep their state as you move around.',
      ]),
    ],
  ),
  ReleaseNote(
    version: '1.0.6',
    date: '2026-07-17',
    groups: <ChangeGroup>[
      ChangeGroup(ChangeCategory.improved, <String>[
        'Unified pull to refresh across every screen, smoother and more responsive.',
        'Detail screens fade their title into the app bar, and the bottom bar hides as you scroll down.',
        'Seerr posters, backdrops and cast now load from your own Seerr server rather than TMDB.',
      ]),
      ChangeGroup(ChangeCategory.fixed, <String>[
        'Pull to refresh no longer fires when you swipe a poster row sideways.',
      ]),
    ],
  ),
  ReleaseNote(
    version: '1.0.5',
    date: '2026-07-17',
    groups: <ChangeGroup>[
      ChangeGroup(ChangeCategory.fixed, <String>[
        'Build numbers now follow F-Droid\'s scheme. If you came from an earlier GitHub build, Android needs a one-time reinstall, so export your profiles from Settings first. Nothing after this is affected.',
      ]),
    ],
  ),
  ReleaseNote(
    version: '1.0.4',
    date: '2026-07-17',
    groups: <ChangeGroup>[
      ChangeGroup(ChangeCategory.fixed, <String>[
        'Reproducible builds now match F-Droid\'s byte for byte, a library had carried a build-path fingerprint.',
      ]),
    ],
  ),
  ReleaseNote(
    version: '1.0.3',
    date: '2026-07-17',
    groups: <ChangeGroup>[
      ChangeGroup(ChangeCategory.improved, <String>[
        'Releases are now built by a server so F-Droid can rebuild and verify them, letting the two share one signature so you can move between them without reinstalling.',
      ]),
    ],
  ),
  ReleaseNote(
    version: '1.0.2',
    date: '2026-07-17',
    groups: <ChangeGroup>[
      ChangeGroup(ChangeCategory.fixed, <String>[
        'Removed an encrypted dependency list the Android tools embedded in every APK, it was Play only and never sent anywhere.',
      ]),
    ],
  ),
  ReleaseNote(
    version: '1.0.1',
    date: '2026-07-16',
    groups: <ChangeGroup>[
      ChangeGroup(ChangeCategory.fixed, <String>[
        'Security, 1.0.0 attached your Sonarr or Radarr API key to poster requests sent to TheTVDB, TMDB and Fanart.tv. If you ran 1.0.0, consider rotating those keys.',
        'Posters and backdrops now load from your own Sonarr and Radarr instances, so the artwork sites no longer see your address or what you are browsing.',
      ]),
    ],
  ),
  ReleaseNote(
    version: '1.0.0',
    date: '2026-07-16',
    groups: <ChangeGroup>[
      ChangeGroup(ChangeCategory.added, <String>[
        'Dashboard of at-a-glance widgets (downloads, now streaming, upcoming, recently added and downloaded, requests, server info), reorderable.',
        'Sonarr and Radarr management across library, queue, wanted, history, blocklist, system and settings.',
        'qBittorrent, SABnzbd, Prowlarr, Bazarr, Seerr, Tautulli and Glances modules.',
        'Jellyfin, Emby and Plex browsing with resume rows, item detail and now-playing sessions.',
        'Multiple profiles, each instance with a local and an external URL, plus import and export.',
        'Material 3 Expressive theming with dynamic color, custom palettes and an optional biometric lock.',
      ]),
    ],
  ),
];
