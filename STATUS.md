# Atrium - Status

> Snapshot of what genuinely works and what is left, as of 2026-12-26.
> Atrium is published on F-Droid and on the GitHub releases page. It is
> still in early development and every module is work in progress; nothing
> here is a release promise.

## Scope note

Atrium is a **controller** app. Video playback was removed by design
(2026-06-12): media servers are browse/manage/remote-control only, with
"open in the official app" deep links. Do not re-add a player.

## App shell

- Dashboard with role-grouped services sidebar (available on every tab
  via the shell drawer) and a profile switcher. The groups are Automation,
  Requests, Analytics, Media servers, Download clients and Extra (Cleanuparr,
  moved out of Automation on 2026-11-02)
- **Adding a service** (lxBlazarxl, PR #208, #199) starts from a searchable
  grid of every service in the same groups, and the form opens set up for the
  one picked. Saved addresses (Settings > Network > Saved addresses, PR
  #298, #235) keep a server's internal and external address, and a new
  service's form fills its URLs from them with the service's default port
- **Activity tab**: cross-instance live feed - summary bar, Now
  Streaming (backdrop session cards from Plex / Jellyfin / Emby /
  Tautulli, tap-through to each module's now-playing screen) and
  Transfers (qBittorrent downloads *and active uploads*, Deluge,
  Transmission, rTorrent, aria2 and slskd transfers,
  SABnzbd slots,
  NZBGet groups, Sonarr/Radarr queues). Per-instance resilience: an unreachable server
  degrades to a chip, never blocks the feed
- **Calendar tab**: month grid aggregating upcoming Sonarr + Radarr
  airings/releases with status dots (downloaded in the theme's tertiary
  colour since PR #213, upcoming in primary, missing in error), or a list;
  the view picked is kept
  across launches (Bhavyashah94, PR #205, #203). The list opens at today,
  or at the next day with releases (the latest one when the whole month is
  past), and builds only the rows near the screen (PR #254, #203). Episodes
  of one show on one day share a row in the calendar and the Upcoming
  releases widget, showing the first episode and "+N more", which opens the
  rest under the card in the calendar (PR #267, #203)
- **Dashboard widgets**, reorderable from Customize dashboard: Active
  downloads, Now streaming, Upcoming releases, Recently added, Recently
  downloaded, Requests (Seerr and Ombi), Glances, Dashdot, Speedtest
  results, MySpeed, Gluetun VPN, AdGuard Home, Technitium DNS, Cleanuparr,
  Gotify, BookOrbit, Digarr and Wake on LAN
- **Home screen widgets** (#237): Upcoming, a compact list of the next 7 days
  from Sonarr, Radarr and Lidarr (one row tall it becomes a single "Next"
  line), and Upcoming posters, a strip of posters with the day under each
  that ends in "+N" when more releases exist than fit. Both sit on a
  translucent panel in Material You colours and open the title or the
  Calendar on tap. The app fills them from the active profile's instances;
  a background job refreshes them every 30 minutes with the app closed
  (WorkManager, Dart networking, keys read from secure storage, never written
  to the widget's files), keeping the last list with "Updated N h ago" when
  the servers can't be reached. Checked on a vivo launcher 2026-12-14
- **Settings**: theme, biometric lock, profile import/export (SAF,
  live-verified), **Wake-on-LAN devices** (profile-stored, magic packets
  over pure Dart UDP), **custom HTTP headers** (global + per-instance,
  for reverse-proxy auth, kept intact when an instance's own form is
  saved), all carried by profile export/import
- **Shares and links**: a magnet or `.torrent` shared to Atrium goes to a
  torrent client; a movie or show shared from another app (an IMDb, TMDB,
  Letterboxd or Trakt link, Showly's text, or a bare title) is looked up on
  the user's Radarr or Sonarr and opens its screen or the add sheet (#226,
  PR #236). `atrium://` links open a service, a movie or a series by library
  ID, TMDB, TVDB or IMDb, with `instance=` to pick one (#241, PR #242). A link
  only navigates; adding still takes a tap. Both run through one queue under
  the biometric lock. A Letterboxd share is the one request to a site the
  user did not set up (its `boxd.it` short link is opened to learn the film)
- **Launcher shortcuts** (PR #271, #260): a long-press on Atrium's icon
  lists the first four services of the active profile in sidebar order, or
  the ones ticked in Settings > Sidebar > Launcher shortcuts (kept per
  profile); each opens its service through an `atrium://` link and follows
  profile switches, renames, reorders and deletes
- Material 3 Expressive look app-wide: tonal cards, pills,
  poster-palette theming, backdrop session cards, M3 pull-to-refresh

## What works today (live-verified unless noted; all still in progress)

- Core foundation: profiles, multi-instance, dual-URL routing, secure
  key storage, import/export, per-service health dots, theming; an
  instance that allows a self-signed certificate has it accepted for its
  artwork too, not only its API (per host, 2026-10-19, #189); the
  instance form needs one valid URL and rejects a malformed one in either
  field (PR #213); artwork from Radarr, Sonarr, Lidarr, Plex, Jellyfin and
  Emby carries the instance's key or session token as a header, never in
  the URL, and only to the instance the image belongs to (PR #262, reported
  privately through #258); a PKCS#12 client certificate for servers behind
  mutual TLS (Cloudflare mTLS), imported in Settings > Network and presented
  by the instances that opt in (#306, tested on the emulator against a local
  mTLS server); a SOCKS5 or HTTP proxy in Settings > Network that the
  external URL of instances with "Use proxy" goes through, local URLs always
  direct, host names resolved by the proxy (#308)
- **qBittorrent**: cookie login (qBit 5.x 204 fix), realtime polling of
  only what changed (per-instance interval, default 5s), add
  magnet/file (with skip hash check), categories, tag and tracker
  filters, pause/resume/delete/recheck, queue moves and reordering
  (top/up/down/bottom) with sort by queue position, torrent detail
  (overview/files/trackers), tracker editing (add, edit and remove by
  tier, as text like the web UI, or one at a time), per-file priority, and a settings screen
  mirroring the web UI across nine tabs. The four settings that would cut
  Atrium off from the server - web UI address and port, CSRF and
  clickjacking protection - confirm before applying, because once the
  address moves the app can no longer reach the server to undo it. An
  execution log tab (contributed by lxBlazarxl in PR #159) reads the
  server's log on demand, with copy, and the settings screen offers the
  network interfaces the server actually routes. Torrents are marked
  private or public (contributed by lxBlazarxl in PR #171) wherever the
  server says which: in the list from qBittorrent 5.0, on a torrent's own
  screen from 4.5.1, and nowhere while a magnet has no metadata. Settings >
  System shows the external IPv4 and IPv6 address qBittorrent reports, from
  5.0 (PR #210, #204). Session totals (what a torrent moved since
  qBittorrent started) sit beside the all-time ones on its screen, and on
  the cards while sorted by session upload or download (PR #256, #250); the
  card's bottom row wraps rather than overflowing on narrow phones and large
  text (PR #257). A torrent's category is changed from its Overview tab,
  in the same picker as the list's hold menu and multi-select, which ticks
  the current one (PR #263, #259). The status, category, tag and tracker
  filters are remembered per instance (contributed by WagesOf in PR #316,
  #312); a dot on the filter button shows one is on, a list the filters
  empty says so with Clear filters, and a remembered category or tag the
  server no longer has falls back to All. Live-tested 2026-12-25 against
  qBittorrent 5.0.3
- **Sonarr** (the canonical *arr module): poster/banner grid with
  client-side sort & filter (status, network, airing, added, size on
  disk) and per-series disk sizes, the custom filters saved on the
  server for its series list, judged rule for rule the way Sonarr's own
  page judges them (contributed by Bhavyashah94 in PR #179), series
  detail (fanart backdrop, season monitor/search), search-and-add (the
  list's search query carries over to the Add screen, contributed by
  Bhavyashah94 in PR #160; the add sheet starts from the last choices made
  on that instance, tags excepted, #234),
  queue/wanted/history/blocklist/system tabs, and a full Settings editor
  (17 panels) - settings writes live-verified
- **Radarr**: same depth as Sonarr, movie flavored, plus collection
  monitoring when adding a movie and from its detail screen (contributed by
  Bhavyashah94 in PR #173); the custom filters saved on the server for its
  movie list sit beside the built-in ones, as in Sonarr (PR #179); its add
  sheet remembers the last choices per instance too (#234)
- **Lidarr** (added in 1.5.0, out of beta since 2026-10-01): artists and
  discography with grid and
  list views and bulk actions, artist detail with release-type filters,
  album and track detail with a file inspector and single-track search,
  album studio, track file rename/retag previews and manual import, wanted
  (missing and cutoff unmet), queue/history/blocklist, the full settings
  tree (profiles, download clients, indexers, import lists, notifications,
  metadata, media management, quality definitions), system diagnostics and
  an in-app log viewer with level filtering and search, whose download saves
  the file through the API rather than opening the browser on a keyed URL
  (PR #262). Album releases also
  appear in the shared calendar. The add sheet remembers the last choices
  per instance; until the first add, the root folder's own defaults apply
  (#234). Artwork loads through `api/v1/mediacover`
  from the address the app connected to, so it works under a URL Base and
  behind a sign-in portal that only lets `/api` through (#222)
- **Prowlarr**: indexers (add/edit/test from schema), manual search
  across indexers with grab-to-client, history, full settings menu,
  system. Search takes a filter sheet: indexers (single ones, or all torrent
  or all Usenet), categories with their subcategories (PR #252, #248), and a
  search type (TV, Movie, Audio, Book) whose parameters come as chips that
  insert `{ImdbId:}`-style tokens (PR #253, #249)
- **Bazarr**: series/movies with per-episode subtitle status, manual
  provider search/download/delete, wanted, history, blacklist, system
- **Seerr** (Jellyseerr / Overseerr): discover (trending/upcoming/genres),
  search, item detail with request submission (profile/folder/server
  selection), requests management (approve/decline/delete/retry). The
  requests list reads its pages in parallel once the server has said how
  many there are, and refreshes only after a read has finished, so a server
  with thousands of requests finishes loading (fixed 2026-10-12, #185).
  The requests list is filtered by status (pending, approved, completed,
  declined, failed) on the phone, as Seerr's own filters split them, and
  the chip picked stays across tab switches (#196). Besides the API key,
  which acts as Seerr's owner, an instance can sign in as one person with a
  local Seerr account (email and password) or a Jellyfin or Emby account
  (#224). The session is kept in a cookie and signed in again when it runs
  out; a refused call first asks `auth/me` whether the session still
  stands, so a permission refusal is not mistaken for an expired session.
  The screens follow the user's Seerr permissions: approve, decline and
  retry need Manage Requests, a requester may delete their own pending
  request, the server, profile and folder pickers need Advanced Requests,
  the 4K switch needs a 4K permission, the Issues tab needs an issue
  permission, and commenting on or resolving an issue needs Manage Issues
  or being its reporter. Test connection asks `auth/me` for both kinds,
  since Seerr's status endpoint answers without a key. Live-tested
  2026-11-05 against Seerr 3.5.1 with Jellyfin in local Docker. Watchlist
  titles open by their TMDB id (`tmdbId`, falling back to `id`, since a
  non-Plex user's rows carry Seerr's own row number in `id`) and are filled
  from `/movie` or `/tv` for their posters (PR #268, #266). Posters come
  through Seerr's image proxy when Image Caching is on and straight from
  TMDB when it is off, as Seerr's own web UI does; the setting is read
  without signing in, with a 3-second limit, and read again after a failed
  read (PR #293, #189). A bookmark on a movie or show adds it to or removes
  it from the user's Seerr watchlist (`POST` and `DELETE /watchlist`, a
  409 counting as already added), hidden for Plex accounts, whose list
  lives in Plex, and for blocklisted titles, as Seerr's web UI does
  (#266). Live-tested 2026-12-13 against Seerr on the homeserver
- **Ombi** (added 2026-09-19, out of beta since 2026-10-05, live-verified
  against 4.53, restyled 2026-10-02): its own screen with a bottom bar for Requests and Discover
  and search in the app bar. Requests for movies, TV and, where Lidarr is
  set up, music, filtered as Ombi's own Requests page filters them, each
  filter showing its count, as cards with approve / deny (with a reason) /
  delete and, for a show, the seasons asked for and how many episodes are
  in; tapping a card opens the title. Search and a Discover tab (popular
  and upcoming movies, popular and trending TV, with year, score and
  requested / available marks) open a title sheet with backdrop, tagline,
  runtime, genres and network that reads the title's state before offering
  to request it; Ombi rows on the dashboard's Requests widget. Every state
  is worded the way Ombi's own pages word it
- **Tautulli**: activity (10s poll) with backdrop session cards and a
  detail sheet (codecs, decisions, bandwidth, terminate with inline
  errors), history, 30-day stats, users - restyled to the expressive
  look 2026-07-10
- **Tracearr** (live-verified against 2.x; first contributed by lxBlazarxl in
  PR #75, rebuilt by Bhavyashah94 in PR #104): monitors playback across Plex,
  Jellyfin and Emby from one place, as five destinations built strictly on the
  public v1 and v2 OpenAPI - Overview (fleet health, live stream pulse, 24h
  summary, 7-day histogram), Activity (stream cards with a diagnostics sheet
  and terminate, paginated watch history), Media (fleet storage, poster grid,
  item detail with per-server availability and a watchers leaderboard), People
  (user directory and per-user dossiers) and Security (policy violation
  ledger). Deliberately kept out of the shared Activity feed and dashboard
  widgets: it reports the same Plex session Plex already reports, so including
  it would count every stream twice. Artwork is harvested from the responses
  that already carry a thumb path and kept in a bounded Hive box, so the poster
  grid does not fan out a request per tile. Acknowledging or dismissing a
  violation is device-local and says so: those write routes need session auth
  and are closed to public API keys. Today's stats and the 7-day activity
  use the phone's timezone, and the chart has one bar per local day
  (PR #274, #272, #273)
- **Jellyfin / Emby**: auth (incl. passwordless accounts), library
  browse, item detail (backdrop, palette accents, cast, series/episode
  info), season/episode screens, music, in-server search, resume rows,
  favorite + watched toggles, active-session screens with poster-palette
  theming and remote transport controls, remote artwork selection
  (https-validated, confirm-before-replace), deep links to the official
  apps
- **Plex** (full parity, 2026-07-09): Jellyfin-style home (featured
  hero, backdrop Now Streaming cards, per-library rows with See all),
  library grids with genre filtering, item detail with palette accents
  and inline seasons, episode watched toggles, music
  (artist/album/track), global search, **now-playing controller**
  (play/pause/seek/skip for Companion-controllable players, view-only
  otherwise; terminate degrades to a clear Plex Pass message), Open in
  Plex deep link. Note: real remote control needs a live stream on a
  controllable client - the UI and read-only data are verified, the
  transport commands are exercised best-effort. Since 2026-09-18 the
  instance form offers a plex.tv sign-in beside the token field, which
  fills in a server that answers
- **Navidrome** (added 2026-09-10, out of beta since 2026-10-02, depth by
  lxBlazarxl 2026-09-12 to 09-14): Subsonic API with signed requests and
  the envelope read for errors; an overview tab; artists in list and grid
  views with section badges named as the server names its index groups;
  artist, album and playlist screens with half-page banners, the cover
  beside the title, metadata badges and tracklists with artwork (an
  album's banner is its artist's picture where there is one); albums and
  playlists as cover grids; five-star ratings and favorites for artists
  and albums; custom playlists (create, rename, delete, add tracks);
  search in the shape of Emby's; quick library scan; artwork and web UI
  links respect a reverse-proxy sub-path
- **BookOrbit** (beta; contributed by WagesOf in PR #311 and #314, #231):
  a book and audiobook server. Signs in with a password (short-lived token
  kept fresh by refresh) or a `bok_` API key. Library tab: a cover grid
  filtered by library, sorted and searched, with the bookshelves
  (collections) above it, each opening its books in shelf order. Requests
  tab: the user's requests, new ones filed against a provider search
  match, with a destination-library picker for accounts that may choose,
  and cancel. A book opens in the BookOrbit app or the browser, where
  approvals and book details stay. Dashboard widget with recent requests
  and recently added books, each book listed once per server.
  Live-tested 2026-12-22 to 12-25 against BookOrbit 3.13.0
- **Glances**: per-instance polling, CPU/memory gauges, swap + per-core
  bars, network with interface pinning, disks, uptime. Works with Glances 5
  (`/api/5`) and Glances 4 (`/api/4`): the version is detected on the first
  poll and again after a 404, so an upgraded server is picked up (PR #294,
  #292, live-verified against 5.0.0 and 4.3.3). An optional username and
  password are sent as Basic auth, for a Glances with a password set
  (PR #291, #284). The dashboard card shows CPU, memory, GPU, network and
  storage as tiles with graphs of the last 30 polls (PR #283, #280)
- **Beszel**: systems list, live metrics, and a per-system detail screen
- **dashdot**: live CPU, memory, disk, and GPU usage with a system-info tab,
  and a dashboard widget with a circular monitor and live vitals
- **Unraid** (out of beta since 2026-10-01): array state with parity and
  per-disk usage, temperature
  and health, system with per-core CPU load and an About card, Docker
  containers with a detail sheet and start/stop/pause/resume, and virtual
  machines with start, shut down, pause, resume, reboot, force stop and reset
- **Gluetun** (contributed by monuk7735 in PR #157, 2026-09-17; out of beta
  since 2026-09-20): VPN
  status with public IP, location and the forwarded port, reconnect in one
  tap, stop the VPN or DNS behind a confirmation, refused changes reported
  rather than claimed, an optional API key (a control server can run a
  no-auth role), a per-instance polling interval, and a Gluetun VPN
  dashboard widget. The connection test judges the connection rather than
  the VPN behind it, and the health dot warns when Gluetun reports its VPN
  down. Update Servers on ProtonVPN says what it needs
- **AdGuard Home** (added 2026-10-07, out of beta since 2026-10-20,
  live-verified against v0.107.79;
  issue #166): a Home screen with protection on/off and the five timed
  pauses the web UI offers, a countdown while paused, charts of DNS queries
  and of blocked queries with their totals, figures for malware, adult
  sites, safe search and the rules on the blocklists, and the top clients,
  queried domains, blocked domains and upstreams (five of each, the rest
  added up, the whole list one tap away), with block and unblock from a
  domain's row (the same custom rule the web UI writes, and an Undo). A
  Query log tab (added 2026-10-08) lists the queries newest first, read a
  page at a time as it is scrolled, searched by domain or client and
  narrowed with the web UI's ten filters; a row opens the query in full
  (request, response, the rule that matched and its list, the client),
  from where the name can be blocked or unblocked, for everyone or for
  that client only, and the client disallowed or allowed again behind a
  confirmation; the log can be cleared from the menu. A Clients tab (added
  2026-10-08) lists the persistent clients with their identifiers, tags
  and queries, and the runtime clients with where the server learned of
  them; a persistent client is added, changed or deleted in a form
  (identifiers, tags, its own protection and safe search per engine, its
  own blocked services picked from the server's catalogue, upstream
  servers and their cache, leaving it out of the log or the statistics),
  and a runtime client can be made persistent with its name and address
  filled in. A change is written over the client as the server has it at
  that moment, so a setting changed elsewhere meanwhile is kept; a client
  with its own blocked services has its own pause schedule, edited by day
  with its time zone, and renaming a client points the custom rules
  written for it at the new name. A top client on Home and the client of a
  query open the same sheet. A Filters tab (added 2026-10-19) has the
  blocklists and allowlists (each with its switch; add, edit, delete,
  Check for updates, and how often they are fetched), the custom rules in
  one editor that will not silently overwrite rules changed elsewhere
  meanwhile, the services blocked for everyone with their weekly pause
  schedule, the DNS rewrites with a switch each and one for all, and Check
  a host, which says what the server would do with a name and why. A
  Settings tab (added 2026-10-20) has the protection switches (filtering,
  safe browsing, parental control, safe search by engine), how long the
  query log and statistics keep things and what they leave out (Reset
  statistics, Clear query log), the upstream, fallback, bootstrap and
  private DNS servers with Test upstreams, rate limiting, EDNS client
  subnet, DNSSEC, IPv6 and the blocking mode, the DNS cache with Clear
  cache, and the access lists behind a question; encryption, DHCP and the
  version are shown, not changed, and Check for updates says whether a
  newer version is out. Each write reads the server first or sends only
  what changed, so nothing set elsewhere is reset. An
  AdGuard Home dashboard widget shows the state with Pause or Resume, the
  queries and the blocked ones with their share as a ring, a chart of both
  over the period, and the rules on the blocklists. Signed in with HTTP
  Basic; a server with no user needs no
  credentials. AdGuard Home locks an address out after repeated wrong
  sign-ins (15 minutes after five, by default), so the health dot probes
  it with no password and cannot flag a wrong one, requests leave one at a
  time, and after a refusal nothing is sent until Try again is tapped.
- **MySpeed** (added 2026-09-20 by lxBlazarxl, live-verified against 1.0.9):
  execution status with a manual run, the last 24 hours of results, a
  history with averages and a search by test id, the server's config and
  storage figures. Password-protected instances work: the password is
  sent the way 1.0.9 reads it and the way newer builds prefer it.
  Live-verified behind a reverse proxy with a required header as well. A
  dashboard widget (lxBlazarxl, PR #162) shows the latest figures and runs
  a test from the board
- **Speedtest Tracker** (live-verified): authenticated 1.1+ result history,
  latest metrics, combined download / upload chart, multi-instance dashboard
  widget, and confirmed 1.6+ remote runs with queued/running/terminal-state
  polling and automatic result refresh
- **NZBGet** (live-verified): Basic-auth JSON-RPC client, queue with drag
  reorder / per-item pause / priority / category, whole-queue pause and a
  speed-limit control, add NZB by URL or file, history with retry on
  failures, dashboard widget and Activity feed integration
- **Deluge** (live-verified against 2.2.0; redesigned by lxBlazarxl in PR #219,
  #201, to the qBittorrent and Transmission layout): JSON-RPC client over a
  session cookie. Download, upload and free-space tiles with whole-session
  pause and global bandwidth caps under them, and an add button for magnet /
  .torrent URL / file. State filters from the daemon's own filter tree sit in
  a right-hand drawer, with a Filtered strip and a dot on the filter button
  while one is on; Active matches a moving payload rate, as Deluge counts it.
  Label chips (with the Label plugin) and nine sort fields stay on the list.
  Torrent cards show state, progress, speeds, ratio and ETA, counting speeds
  and ETA only while they are live (Deluge's rates fade for a while after a
  torrent stops); a long press offers pause / resume, force recheck,
  reannounce, queue moves and remove (optionally with data). A panel-based
  detail screen with Transfer and Details sections (a seeding torrent shows
  its seed-stop ETA), files, trackers and peers with country flags, and an
  app-bar menu for every action, plus dashboard widget and Activity feed
  integration
- **Transmission** (live-verified against 4.1.3, RPC 19; out of beta since
  2026-09-20, when it was brought to parity with Transmission's own web UI):
  RPC client that rides the shared Dio and handles the CSRF-token handshake
  (409 plus a rotating session id) transparently, with optional HTTP Basic.
  Torrent list with the web UI's nine filters (All, Active, Downloading,
  Seeding, Paused, Finished, Error, Private, Public) plus trackers and labels
  in a filter drawer (rebuilt by lxBlazarxl in PR #209, #200), search,
  ten sort fields, compact rows, long-press selection with bulk actions, pause
  all / start all, and per-torrent resume / resume now / pause / verify /
  reannounce / set location / rename / edit labels / copy magnet link / queue
  moves / remove / trash; a detail screen whose Info tab carries every line the
  web UI's inspector shows, a Files tab as a folder tree with per-folder
  wanted and priority, Peers with the flag letters and their legend plus web
  seeds, and Trackers grouped by tier with announce and scrape state; a
  Settings tab mirroring the web UI's Torrents / Speed / Peers / Network
  preferences (each change written on its own, then read back) with the
  session and all-time statistics, a per-protocol port test and blocklist
  update; add by magnet / .torrent URL / file with the daemon's folder
  prefilled and its free space shown (closing the sheet mid-add leaves the
  screen alone and still reports the result); dashboard widget and Activity feed
  integration. Every action and every setting was exercised against the live
  daemon. Restyled to the expressive look on 2026-09-20, and the screen owns
  its scaffold so back unwinds a selection, then the tab, then the drawer,
  before it leaves

- **rTorrent** (live-verified against 0.16.17): the one client that speaks
  **XML-RPC** rather than JSON - a hand-rolled codec builds the `methodCall`
  documents and reads back the positional arrays `d.multicall2` returns, with
  faults (which arrive inside an HTTP 200) mapped to real errors and a proxy's
  HTML error page reported as "this is not the XML-RPC endpoint". Torrent list
  with start / stop / close / remove, hash check, reannounce and priority;
  status and label filter chips built from the list itself; eight sort fields;
  global bandwidth caps; add by magnet / .torrent URL / file with an optional
  destination; a detail screen with files (skip / normal / high priority),
  peers and trackers; dashboard widget and Activity feed integration. Because
  rTorrent publishes no status field, no ETA and no delete-with-data, all three
  are derived or plainly disclaimed rather than faked. Read paths, limits,
  priority, add and remove were all exercised against the live daemon. One
  quirk found doing so: rTorrent answers 0 and then silently does nothing when
  asked to load an http(s) `.torrent` by URL, over both http and https, so the
  app downloads the file itself and sends the bytes, which does work. That
  fetch deliberately uses a bare Dio rather than the instance one, so an
  instance's credentials are never sent to whatever host a pasted link names.
  Test connection looks beneath the given address for ruTorrent's httprpc
  plugin and `RPC2`, and offers "Use this address" when rTorrent answers
  there; httprpc requests go to the address itself, without the trailing
  slash nginx answers with a 404 (PR #246, #247). Rebuilt across PRs #285,
  #287, #288, #289 and #290 (#278): a list with search, sort, a status menu
  with counts, label chips (ruTorrent's `d.custom1`), live rate tiles that
  set limits, and rows with an expressive progress bar; long-press selection
  with Start / Stop / Recheck / Label / Remove for the whole selection in one
  `system.multicall`; a torrent screen with Info, Files (folder tree with
  per-folder priority), Peers and Trackers tabs, labels and set location;
  adding with a label and a folder picked from those in use; trackers
  switched on and off and added (rTorrent cannot remove one); a Settings tab
  for the runtime speed, peer, network and disk settings (which last until
  rTorrent restarts, and the screen says so); and an Activity tab of errors,
  then finished and added torrents

- **aria2** (beta; contributed by Bhavyashah94 in PR #202, #167; added 2026-10-21, modernized 2026-10-22, live-verified against 1.37.0): the
  client that speaks its own protocol rather than a REST API - JSON-RPC over
  `POST /jsonrpc`, with the daemon's `--rpc-secret` sent as `token:<secret>` as the first
  parameter of every call and nowhere else. It is a parameter, not a header,
  so the secret never rides to a proxy by accident, and it is optional: a
  daemon started without one answers anyone, so the instance form asks for it
  but does not demand it. One batched `system.multicall` poll asks for the
  three download lists, the daemon's totals, and its version in a single
  atomic round-trip; aria2's numbers arrive as strings, so the models parse both
  primitive and string representations robustly.
  The UI features a streamlined transfers workflow built on Material 3 dynamic
  theming without any hardcoded colors:
  - **Transfers Hub**: Hero telemetry bar with live aggregate download/upload speeds,
    active/waiting/stopped counters, dynamic filter chips with badge counts,
    real-time query search across names, GIDs, paths, and Bittorrent info-hashes,
    and multi-field sorting (name, progress, size, speed, ETA) with asc/desc direction toggling.
  - **Batch Operations**: Multi-select mode with master select all / clear all, and
    batch actions (pause active, resume queued, remove with confirmation dialog).
  - **Transfer Cards**: Clean transfer rows displaying progress bars, speed metrics,
    ETA, completed/total size, pause/resume toggle, and quick access to top-of-queue
    or detail inspection.
  - **Deep Inspector**: Dedicated detail screen featuring:
    - *Overview*: GID, directory path, info-hash, piece length, piece count, error codes, and live transfer rates.
    - *Files*: Interactive file list with completion status and per-file selection checkboxes for multi-file torrents.
    - *Sources & Mirrors*: Live connection states, active mirror URIs, dynamic mirror injection dialog (`changeUri`), and mirror removal.
    - *BitTorrent Peers*: Real-time peer list from `getPeers` displaying peer IP/port, decoded client software name, choking/seeding flags, and transfer rates.
    - *Speed Overrides*: Live per-download rate limiting (`changeOption` for `max-download-limit` and `max-upload-limit`).
  - **Settings Tab**: Daemon global options editor categorized into Bandwidth, Concurrency,
    Storage, and BitTorrent, supporting inline modification of global limits, connection splits,
    file allocation, and max peers, with clear read-only indicators for daemon startup options
    configured in `aria2.conf` (disk cache, DHT, listen port).
  - **System Diagnostics Tab**: Real-time daemon session ID, enabled features list (Async DNS,
    BitTorrent, Firefox3 Cookie, GZip, HTTPS, Message Digest, Metalink, XML-RPC), session flush
    to disk, and graceful daemon shutdown trigger with confirmation dialog.
  A refused secret is reported honestly: aria2 answers a wrong secret with HTTP 400 and an
  `error` envelope, so the health dot warns instead of calling the daemon healthy.
  The health probe inspects the JSON-RPC envelope rather than trusting the status alone.
  Verified against a real aria2 1.37.0 daemon: downloads transfer live, speed limits apply
  immediately, mirrors are injected and removed on the fly, `.torrent` files and magnets load.
  The live test lives in the package (`test/live_aria2_test.dart`) and needs
  `ARIA2_URL` and `ARIA2_SECRET` to run.

- **Cleanuparr** (beta; contributed by Bhavyashah94 in PR #207, #188; added 2026-10-23): the automated malware blocker and
  queue cleaner for the Servarr ecosystem and download clients (`service_cleanuparr`).
  Default port 11011, role: `ServiceRole.extra` (the Extra group), API key authentication via
  `X-Api-Key` header.
  - **Overview tab**: System status card (version, uptime, memory, connected Arrs & clients),
    selectable timeframes (24h, 7d, 30d), 4 operational metric cards (Malware Blocked, Active Strikes,
    Cleaned Torrents, Seeker Searches), and background cleaner jobs with on-demand run triggers.
  - **Strikes tab**: Live strikes counter badge on bottom nav, instant substring search,
    strike item cards with strike counters (`2/3`), failure reason breakdown, and strike reset
    operations (`DELETE /api/strikes/{id}`).
  - **Events tab**: Search bar, category filter chips (`All`, `Malware`, `Strikes`, `Deletions`,
    `Cleaned`), audit log feed with severity indicators, and detail bottom sheet.
  - **Dashboard widget**: Compact `DashboardCleanuparrWidget` on the board displaying
    malware blocked counts, active strikes, and top strike alerts.
  - Strictly zero hardcoded colors (`Theme.of(context).colorScheme`).
  - Pull-to-refresh (`EasyRefresh`) with `AlwaysScrollableScrollPhysics` on all tabs.

- **slskd** (beta; contributed by Bhavyashah94 in PR #211, #107; merged 2026-10-31): the modern mobile client for the Soulseek peer-to-peer
  music sharing network (`service_slskd`).
  Default port 5030, role: `ServiceRole.downloader`, API key authentication via
  `X-Api-Key` header, optional for a daemon with auth turned off. The
  connection test reads a login page in front of slskd as reachable but not
  passing. Locked files are left out of folder and album downloads, an
  offline peer's shares say so rather than look empty, and chats open on the
  newest message. Pull to refresh on Transfers and Search drops in below the
  pinned search bar (PR #218, #217), the daemon card trims the `.0` slskd's
  Docker builds add to the version, and the Logs tab says the API key needs
  the Administrator role when slskd refuses the logs with a 403.
  - **Transfers tab**: Active, Queued, Completed, and Failed transfer queues with real-time speed,
    progress indicators, grouped (by peer) and flat views, inline actions (cancel, retry, remove,
    prioritize), filter bottom sheet, and comprehensive analytics sheet (transfer telemetry,
    peer leaderboard, and Pareto failure charts).
  - **Search tab**: Concurrent P2P search, active query chips, real-time polling of incomplete
    searches, album-grouped and flat track results, bitrate and format filters, and 1-tap download
    batch enqueueing.
  - **Browse tab**: Hierarchical peer shares navigation with breadcrumb traversal, folder contents
    viewer, locked share badges, 1-tap folder download, and peer user profile bio sheet.
  - **Community tab**: Dual-view hub for public chat rooms and 1-on-1 direct messages, room
    discovery modal, online members drawer with presence dots, room ticker updates, and chat history.
  - **System tab**: TabBar with Daemon Health metrics, local file shares browser, and historical log reader
    with severity filters and search.
  - **Dashboard widget**: Integrated into `DashboardWidgetKind.downloads` for cross-service queue tracking.
  - Strictly dynamic Material 3 theming with `AtriumBottomNav` system insets support and `ExpressiveProgressIndicator`.

- **Technitium DNS** (beta; added 2026-11-22): network-wide DNS server and ad blocker (`service_technitium`).
  Default port 5380, role: `ServiceRole.analytics`, API token authentication via Bearer token
  (`Authorization: Bearer <token>` or `token=<token>`).
  - **Overview tab**: Protection status card with timed pauses (30 seconds, 1 minute, 10 minutes,
    1 hour, or until turned back on) and resume controls, queries & blocked metric tiles,
    dual-series sparkline charts for total and blocked traffic, selectable time ranges (Last hour,
    Last 24 hours, Last 7 days, Last 30 days, Last year), and top clients / top domains / top blocked
    leaderboards with full top-1000 drill-down screens (`/api/dashboard/stats/getTop`).
  - **Query Log tab**: DNS queries that scroll, reading older pages as the end comes into view
    (`/api/logs/query`; needs Technitium's Query Logs app installed), response type filter chips
    (All, Blocked, Cached, Recursive, Authoritative), search by exact domain, `*.domain` or client
    IP, query detail bottom sheet with record details, client IP, protocol, round trip time, and
    1-tap Block / Allow domain actions.
  - **Filtering tab**: Sectioned Material 3 hub with master DNS blocking toggle, Blocked Zones
    (add, delete, import, flush, force update block lists), Allowed Zones (add, delete, import,
    flush), Block List URLs & update interval management, and Blocking Mode & Bypass list editor.
  - **Zones tab**: Authoritative & forwarder DNS zones list that scrolls, with search, enable/disable/resync/delete,
    zone creation (Primary, Secondary, Stub, Forwarder, Catalog), DNSSEC sign/unsign, and full
    DNS record CRUD (`/api/zones/*`, `/api/zones/records/*`).
  - **Settings tab**: Sectioned Material 3 hub pushing sub-screens for DNS & Forwarders
    (UDP/TCP/DoT/DoH/DoQ, recursion, DNSSEC, QNAME minimization), DNS Cache (TTL settings,
    cache browser, zone delete, flush), DHCP Server (scopes & leases), DNS Client
    (`/api/dnsClient/resolve`), DNS Apps & App Store, Server Logs, and Server & Admin
    (update check, cluster state & resync, active sessions, clear stats).
  - **Dashboard widget**: Compact `DashboardTechnitiumWidget` displaying protection state,
    countdown timer when paused, queries count, blocked percentage share ring, and traffic sparkline chart.
  - Full parity with AdGuard Home workflow and dynamic Material 3 theming.

- **Gotify** (beta; contributed by abhinav12k in PR #239, #238): a
  notification server's messages with a client token, filtered by
  application, with refresh, older messages loaded on demand, delete one or
  clear a feed after a confirmation, and a dashboard widget with the message
  total, high-priority count and the latest message, for one or several
  instances

- **Digarr** (beta; contributed by iuliandita, #313): a music discovery
  server's pending recommendations with a personal API token: artwork, score
  and genres, best score first, 50 more at a time up to the best 200.
  Approve and reject, with Digarr's own target, quality profile and root
  folder. An approved artist is added to Lidarr without monitoring any
  albums, an approved album is added alone. A refusal is shown on the card
  with a retry, and waiting, no target and sent-to-an-admin each have their
  own message. Start a scan and see whether one is running or queued.
  Dashboard widget with the pending count. Artwork loads from the provider
  address Digarr sends, not through Digarr.
  Live-tested 2027-01-01 against Digarr 2.8.0 with a stand-in for Lidarr

- **iOS**: the target exists and CI builds it unsigned on macOS on every
  change, so it cannot rot unnoticed. Deep links already no-op off Android and
  dynamic colour falls back to Atrium's own seed, since iOS has no system
  palette. NEVER RUN on a device or simulator: verified to compile, nothing
  more. No App Store build is planned - GPL-3.0-or-later is incompatible with
  Apple's distribution terms - so iOS users build and sideload. iOS 14+, which
  is the floor file_picker imposes and costs no devices (iOS 14 runs on the
  same hardware as 13). Still open: Keychain Sharing may be needed by
  flutter_secure_storage, the app icon and launch screen are Flutter
  placeholders, and a denied local-network permission currently looks like a
  timeout to ConnectionResolver, which would pin Auto to the external URL

## Partially done

- **SABnzbd**: queue, history with retry, speed limit and server stats;
  missing categories (also the one module never tested against a live
  server)

## App-wide TODO

1. Run iOS on a real device or simulator (the target builds on CI, nothing
   more)
2. Live-stack testing of SABnzbd
3. Possible profile loss after Android hard-kill (seen once -
   investigate crash-safe Hive writes/backup)
4. Polish: tablet layouts, localization
5. The website's service list and showcase still stop at 1.6.1: Ombi,
   Navidrome, Gluetun and MySpeed need icons and screenshots there

## Contributing

PRs target `development`. Generated freezed/json files are gitignored -
run build_runner in each changed package after pulling model changes.
All imperative navigation must use `pushScreen` from core_ui (root
navigator), and do not run repo-wide `dart format` (it fights the lint
config); see CONTRIBUTING.md.
