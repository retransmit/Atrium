import 'package:core_models/core_models.dart';
import 'package:core_profile/core_profile.dart';
import 'package:core_router/core_router.dart';
import 'package:core_ui/core_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';
import 'package:go_router/go_router.dart';
import 'package:service_plex/service_plex.dart';
import 'package:service_seerr/service_seerr.dart';
import 'package:service_speedtest_tracker/service_speedtest_tracker.dart';

import '../client_certificate.dart';
import '../proxy.dart';
import '../connection_test/connection_test_result.dart';
import '../connection_test/connection_tester.dart';
import '../plex_client_identifier.dart';
import '../preferences.dart';
import '../saved_addresses.dart';
import '../service_icon.dart';

const String speedtestConnectionSuccessMessage =
    'Connected with results:read. Run permission cannot be verified until used.';

String speedtestConnectionErrorMessage(SpeedtestTrackerException error) =>
    switch (error.kind) {
      SpeedtestErrorKind.authentication =>
        'The bearer token was rejected or lacks results:read.',
      SpeedtestErrorKind.permission =>
        'The API token does not have the required permission.',
      SpeedtestErrorKind.unsupported =>
        'Authenticated results require Speedtest Tracker 1.1 or newer.',
      SpeedtestErrorKind.offline => 'Could not reach Speedtest Tracker.',
      SpeedtestErrorKind.timeout =>
        'Speedtest Tracker took too long to respond.',
      SpeedtestErrorKind.server => 'Speedtest Tracker returned a server error.',
      SpeedtestErrorKind.malformed =>
        'Speedtest Tracker returned an unsupported response.',
      SpeedtestErrorKind.notFound =>
        'The requested Speedtest Tracker result was not found.',
      SpeedtestErrorKind.other =>
        'Speedtest Tracker returned an unexpected response.',
    };

/// Add / edit an instance. When [instanceId] is null this is an "add" form
/// for [initialKind], the service picked on the grid; otherwise it pre-fills
/// from the existing instance.
///
/// The auth fields shown depend on the selected [ServiceKind]'s auth style:
/// API-key and bearer-token services show one field; user/pass services show
/// two; Plex shows a token field.
class InstanceFormScreen extends ConsumerStatefulWidget {
  const InstanceFormScreen({
    this.instanceId,
    this.initialKind,
    super.key,
  });

  final String? instanceId;
  final ServiceKind? initialKind;

  @override
  ConsumerState<InstanceFormScreen> createState() => _InstanceFormScreenState();
}

class _InstanceFormScreenState extends ConsumerState<InstanceFormScreen> {
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();
  final TextEditingController _name = TextEditingController();
  final TextEditingController _localUrl = TextEditingController();
  final TextEditingController _externalUrl = TextEditingController();
  final TextEditingController _apiKey = TextEditingController();
  final TextEditingController _username = TextEditingController();
  final TextEditingController _password = TextEditingController();

  /// Silo's native API address and profile. Both derive from the key and
  /// the instance's own address; a saved value - an older build's form
  /// could set them - outranks the derivation, so the fields show whenever
  /// one exists, making an invisible override clearable instead of
  /// permanent.
  final TextEditingController _siloApiUrl = TextEditingController();
  final TextEditingController _siloProfileId = TextEditingController();

  /// Whether the instance carries a saved Silo profile override. The form
  /// shows the field only when its value exists, so it never appears on a
  /// clean instance and never vanishes mid-edit.
  bool _siloProfileIdSaved = false;

  /// qBittorrent 5.2+ supports both username/password and API-key auth; this
  /// tracks which the user picked (qBit only).
  bool _qbitUseApiKey = false;

  /// BookOrbit's API also accepts long-lived `bok_` keys, which matters
  /// when accounts arrive through its OIDC web login without a usable
  /// local password; this tracks which the user picked (BookOrbit only).
  bool _bookorbitUseApiKey = false;

  /// Seerr takes either its API key, which acts as the owner, or one person's
  /// own account; this tracks which the user picked (Seerr only).
  bool _seerrSignIn = false;

  /// Which kind of account a Seerr sign-in uses.
  SeerrAccountKind _seerrAccount = SeerrAccountKind.local;
  bool _testingConnection = false;
  Map<String, ConnectionTestResult> _connectionResults =
      <String, ConnectionTestResult>{};
  final TextEditingController _pollingInterval =
      TextEditingController(text: '5');

  ServiceKind _kind = ServiceKind.sonarr;
  UrlMode _urlMode = UrlMode.auto;
  bool _allowSelfSigned = false;
  bool _useClientCertificate = false;
  bool _useProxy = false;
  bool _loaded = false;

  /// Whether the user has typed (or picked) a URL themselves. An untouched
  /// field on the add form is pre-filled from the saved addresses; once
  /// touched, clearing it stays cleared.
  bool _localTouched = false;
  bool _externalTouched = false;

  /// Not edited here: an instance's own headers live under Settings. Held so
  /// that saving the form, and testing it, carry them rather than drop them.
  Map<String, String> _customHeaders = const <String, String>{};

  bool get _isEdit => widget.instanceId != null;

  @override
  void initState() {
    super.initState();
    if (widget.initialKind != null) {
      _kind = widget.initialKind!;
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _localUrl.dispose();
    _externalUrl.dispose();
    _apiKey.dispose();
    _username.dispose();
    _password.dispose();
    _siloApiUrl.dispose();
    _siloProfileId.dispose();
    _pollingInterval.dispose();
    super.dispose();
  }

  void _hydrateFrom(Instance instance) {
    if (_loaded) {
      return;
    }
    _loaded = true;
    _name.text = instance.name;
    _localUrl.text = instance.localUrl;
    _externalUrl.text = instance.externalUrl;
    _kind = instance.kind;
    _urlMode = instance.urlMode;
    _allowSelfSigned = instance.allowSelfSignedCerts;
    _useClientCertificate = instance.useClientCertificate;
    _useProxy = instance.useProxy;
    _pollingInterval.text = instance.pollingIntervalSeconds.toString();
    _customHeaders = instance.customHeaders;
    switch (instance.auth) {
      case InstanceAuthApiKey(:final String apiKey):
        _apiKey.text = apiKey;
      case InstanceAuthPlex(:final String token):
        _apiKey.text = token;
      case InstanceAuthUserPass(:final String username, :final String password):
        _username.text = username;
        _password.text = password;
      case InstanceAuthCookie(:final String username, :final String password):
        _username.text = username;
        _password.text = password;
    }
    // Silo's native-API fields ride the instance: a saved value outranks
    // what the key and address derive, so it must survive an edit - and
    // show as a field, so it can be seen and cleared.
    _siloApiUrl.text = instance.siloApiUrl;
    _siloProfileId.text = instance.siloProfileId;
    _siloProfileIdSaved = instance.siloProfileId.trim().isNotEmpty;
    // A qBittorrent instance saved with key auth reopens on the API-key tab.
    _qbitUseApiKey = instance.kind == ServiceKind.qbittorrent &&
        instance.auth is InstanceAuthApiKey;
    // The same holds for BookOrbit.
    _bookorbitUseApiKey = instance.kind == ServiceKind.bookorbit &&
        instance.auth is InstanceAuthApiKey;
    // A Seerr instance saved with an account reopens on the sign-in tab.
    if (instance.kind == ServiceKind.seerr) {
      final SeerrSignIn? signIn = SeerrSignIn.fromAuth(instance.auth);
      _seerrSignIn = signIn != null;
      _seerrAccount = signIn?.kind ?? SeerrAccountKind.local;
    }
  }

  InstanceAuth _buildAuth() {
    if (_kind == ServiceKind.seerr && _seerrSignIn) {
      return SeerrSignIn(
        kind: _seerrAccount,
        username: _username.text.trim(),
        password: _password.text,
      ).toAuth();
    }
    return switch (_kind.authStyle) {
      AuthStyle.apiKey => InstanceAuth.apiKey(apiKey: _apiKey.text.trim()),
      AuthStyle.bearerToken => InstanceAuth.apiKey(apiKey: _apiKey.text.trim()),
      AuthStyle.plexToken => InstanceAuth.plexToken(token: _apiKey.text.trim()),
      AuthStyle.userPass =>
        (_kind == ServiceKind.bookorbit && _bookorbitUseApiKey)
            ? InstanceAuth.apiKey(apiKey: _apiKey.text.trim())
            : InstanceAuth.userPass(
                username: _username.text.trim(),
                password: _password.text,
              ),
      AuthStyle.cookieLogin =>
        (_kind == ServiceKind.qbittorrent && _qbitUseApiKey)
            ? InstanceAuth.apiKey(apiKey: _apiKey.text.trim())
            : InstanceAuth.cookieLogin(
                username: _username.text.trim(),
                password: _password.text,
              ),
      AuthStyle.none => const InstanceAuth.apiKey(apiKey: ''),
    };
  }

  Instance _buildInstance(String id) => Instance(
        id: id,
        name: _name.text.trim(),
        kind: _kind,
        localUrl: _localUrl.text.trim(),
        externalUrl: _externalUrl.text.trim(),
        urlMode: _urlMode,
        auth: _buildAuth(),
        allowSelfSignedCerts: _allowSelfSigned,
        useClientCertificate: _useClientCertificate,
        useProxy: _useProxy,
        pollingIntervalSeconds: int.tryParse(_pollingInterval.text.trim()) ?? 5,
        customHeaders: _customHeaders,
        siloApiUrl: _siloApiUrl.text.trim(),
        siloProfileId: _siloProfileId.text.trim(),
      );

  void _clearConnectionTest(String _) {
    setState(() {
      _connectionResults = <String, ConnectionTestResult>{};
    });
  }

  /// The saved-address preferences. Bootstrap always wires the settings box
  /// in the real app; bare test scopes pump this form without one, and there
  /// the form simply behaves as it did before saved addresses existed.
  /// Whether [error] is the settings box not being wired — Riverpod wraps
  /// it in nested [ProviderException]s before it reaches the reader.
  static bool _isMissingSettingsBox(Object error) {
    Object current = error;
    while (current is ProviderException) {
      current = current.exception;
    }
    return current is UnimplementedError;
  }

  Preferences _readPreferences() {
    try {
      return ref.read(preferencesProvider);
    } on ProviderException catch (e) {
      if (_isMissingSettingsBox(e)) {
        return const Preferences();
      }
      rethrow;
    }
  }

  /// Base addresses offered for a URL field on the add form, best first:
  /// the one saved address for that kind (Settings → Saved addresses),
  /// then the hosts existing services already live on.
  List<String> _addressSuggestions({
    required bool isLocal,
    required Preferences prefs,
    required List<Instance> instances,
  }) {
    final List<String> ordered = <String>[];
    void offer(String? address) {
      if (address != null && address.isNotEmpty && !ordered.contains(address)) {
        ordered.add(address);
      }
    }

    offer(isLocal ? prefs.savedLocalAddress : prefs.savedExternalAddress);
    // Only IP addresses: a hostname such as `sonarr.example.com` or a
    // container name usually belongs to that one service, so offering it for
    // another would point the new service at the old one.
    for (final String base in rankedBaseAddresses(
      instances.map((Instance i) => isLocal ? i.localUrl : i.externalUrl),
    )) {
      if (isIpLiteralHost(Uri.parse(base).host)) {
        offer(base);
      }
    }
    return ordered;
  }

  /// Fills an untouched, still-empty add-form field with the best saved
  /// address, using the picked service's default port.
  void _prefillFromSuggestions(
    TextEditingController controller,
    bool touched,
    List<String> suggestions, {
    required bool isLocal,
  }) {
    if (touched || controller.text.isNotEmpty || suggestions.isEmpty) {
      return;
    }
    final String? url = urlForSavedAddress(
      suggestions.first,
      defaultPort: _kind.defaultPort,
    );
    if (url != null) {
      controller.text = url;
    }
  }

  /// [current] re-pointed at the now-picked service's default port, unless
  /// the user typed it themselves ([touched]).
  String _urlForNewKind(
    String current,
    bool touched, {
    required bool isLocal,
  }) {
    if (touched) {
      return current;
    }
    final String? base = baseAddressOf(current);
    if (base == null) {
      return current;
    }
    return urlForSavedAddress(
          base,
          defaultPort: _kind.defaultPort,
        ) ??
        current;
  }

  /// Swaps the service in place. What is typed so far stays, as it did with
  /// the old dropdown; only a connection result for the old service goes.
  Future<void> _changeService() async {
    final ServiceKind? picked = await showDialog<ServiceKind>(
      context: context,
      builder: (BuildContext context) => _ServiceKindDialog(current: _kind),
    );
    if (picked == null || picked == _kind || !mounted) {
      return;
    }
    setState(() {
      _kind = picked;
      _connectionResults = <String, ConnectionTestResult>{};
      // A URL we pre-filled carries the old service's port; re-point an
      // untouched one at the new service. Typed addresses stay as typed.
      if (!_isEdit) {
        _localUrl.text = _urlForNewKind(
          _localUrl.text,
          _localTouched,
          isLocal: true,
        );
        _externalUrl.text = _urlForNewKind(
          _externalUrl.text,
          _externalTouched,
          isLocal: false,
        );
      }
    });
  }

  /// Fills the token, and the URLs too when the user picks a server.
  ///
  /// Anything the sheet did not find is left alone rather than blanked: a
  /// server with no remote connection should not wipe an external URL the
  /// user typed themselves.
  Future<void> _signInWithPlex() async {
    final PlexSignInResult? result = await showPlexSignInSheet(
      context: context,
      clientIdentifier: ref.read(plexClientIdentifierProvider),
    );
    if (result == null || !mounted) {
      return;
    }
    setState(() {
      _apiKey.text = result.token;
      final String? local = result.localUrl;
      if (local != null && local.isNotEmpty) {
        _localTouched = true;
        _localUrl.text = local;
      }
      final String? external = result.externalUrl;
      if (external != null && external.isNotEmpty) {
        _externalTouched = true;
        _externalUrl.text = external;
      }
      final String? serverName = result.serverName;
      if (_name.text.trim().isEmpty &&
          serverName != null &&
          serverName.isNotEmpty) {
        _name.text = serverName;
      }
      _connectionResults = <String, ConnectionTestResult>{};
    });
    final String? note = _plexFillNote(result);
    if (note != null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(note)));
    }
  }

  /// Says what the sign-in could not work out, so an empty field is never a
  /// mystery.
  static String? _plexFillNote(PlexSignInResult result) {
    final bool noLocal = result.localUrl == null || result.localUrl!.isEmpty;
    final bool noExternal =
        result.externalUrl == null || result.externalUrl!.isEmpty;
    if (noLocal && noExternal) {
      return 'None of the addresses Plex advertises for that server answered, '
          'so both URLs are yours to fill in.';
    }
    if (result.externalUnverified) {
      return 'The external URL is the one Plex advertises. It could not be '
          'checked from this network, since a router will not usually turn a '
          'connection back on itself.';
    }
    if (result.usesRelay) {
      return 'Nothing answered on that server\'s public address, so the '
          'external URL is a Plex Relay one. It works, but Plex caps it at '
          '1 Mbps.';
    }
    if (noLocal) {
      // Almost always a server in a Docker bridge network, which can only
      // advertise its address on that bridge.
      return 'Nothing Plex advertises on the local network answered, so the '
          'local URL is yours to fill in. Servers in Docker usually only '
          'advertise their container address.';
    }
    return null;
  }

  IconData _connectionOutcomeIcon(ConnectionOutcome outcome) =>
      switch (outcome) {
        ConnectionOutcome.connected => Icons.check_circle_outline,
        ConnectionOutcome.authFailed => Icons.warning_amber_outlined,
        ConnectionOutcome.unreachable => Icons.error_outline,
      };

  Color _connectionOutcomeColor(
    BuildContext context,
    ConnectionOutcome outcome,
  ) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return switch (outcome) {
      ConnectionOutcome.connected => scheme.primary,
      ConnectionOutcome.authFailed => scheme.tertiary,
      ConnectionOutcome.unreachable => scheme.error,
    };
  }

  bool get _warnAboutExternalHttp {
    if (_kind != ServiceKind.speedtestTracker &&
        _kind != ServiceKind.technitium) {
      return false;
    }
    final Uri? uri = Uri.tryParse(_externalUrl.text.trim());
    return uri != null && uri.scheme.toLowerCase() == 'http';
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) {
      return;
    }
    final ProfileListController controller =
        ref.read(profileListProvider.notifier);
    Profile? profile = ref.read(activeProfileProvider);
    profile ??= await controller.createProfile('Default');
    // After creating, make it active.
    await ref.read(activeProfileIdProvider.notifier).select(profile.id);

    final String id = widget.instanceId ??
        ref.read(profileRepositoryProvider).newInstanceId();
    final Instance instance = _buildInstance(id);
    await controller.upsertInstance(profile.id, instance);
    if (mounted) {
      if (context.canPop()) {
        context.pop(true);
      } else {
        context.goNamed(AtriumRoutes.dashboardName);
      }
    }
  }

  Future<void> _testConnection() async {
    if (!_formKey.currentState!.validate()) {
      return;
    }
    setState(() {
      _testingConnection = true;
      _connectionResults = <String, ConnectionTestResult>{};
    });
    final Instance candidate = _buildInstance(
      widget.instanceId ?? 'connection-test',
    );
    final ConnectionTester tester = ref.read(connectionTesterProvider);
    final Map<String, ConnectionTestResult> results =
        <String, ConnectionTestResult>{};
    try {
      if (_localUrl.text.trim().isNotEmpty) {
        results['Local'] =
            await tester.test(candidate: candidate, url: UrlMode.forceLocal);
      }
      if (_externalUrl.text.trim().isNotEmpty) {
        results['External'] = await tester.test(
          candidate: candidate,
          url: UrlMode.forceExternal,
        );
      }
    } finally {
      if (mounted) {
        // Results belong to the form as it was tested. Anything edited since
        // has already cleared them, and putting them back would offer an old
        // address over the one now typed.
        final bool unchanged = _buildInstance(
              widget.instanceId ?? 'connection-test',
            ) ==
            candidate;
        setState(() {
          _testingConnection = false;
          _connectionResults =
              unchanged ? results : <String, ConnectionTestResult>{};
        });
      }
    }
  }

  /// Puts the address the test found into the field it was testing, and tests
  /// again so the result shows it working.
  void _useSuggestedUrl(String which, String url) {
    // An accepted suggestion is the user's chosen address: mark it touched
    // so a later service swap doesn't rewrite it as if it were pre-fill.
    if (which == 'External') {
      _externalTouched = true;
      _externalUrl.text = url;
    } else {
      _localTouched = true;
      _localUrl.text = url;
    }
    _testConnection();
  }

  Future<void> _delete() async {
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        title: Text('Delete ${_name.text.isEmpty ? "service" : _name.text}?'),
        content: const Text(
          'This will permanently remove this instance and its connection credentials.',
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.error,
              foregroundColor: Theme.of(context).colorScheme.onError,
            ),
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) {
      return;
    }
    final Profile? profile = ref.read(activeProfileProvider);
    if (profile == null || widget.instanceId == null) {
      return;
    }
    await ref
        .read(profileListProvider.notifier)
        .deleteInstance(profile.id, widget.instanceId!);
    if (mounted) {
      context.pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_isEdit) {
      final Instance? existing =
          ref.watch(instanceByIdProvider(widget.instanceId!));
      if (existing != null) {
        _hydrateFrom(existing);
      }
    }

    // On the add form, pre-fill untouched URL fields from the saved base
    // addresses — in the fields themselves, nowhere else on the form.
    // Watching the active profile means the suggestions appear once it has
    // loaded, even when the form opened before it did.
    final Preferences prefs =
        _isEdit ? const Preferences() : _readPreferences();
    final List<Instance> existingInstances = _isEdit
        ? const <Instance>[]
        : ref.watch(activeProfileProvider)?.instances ?? const <Instance>[];
    final List<String> localSuggestions = _addressSuggestions(
      isLocal: true,
      prefs: prefs,
      instances: existingInstances,
    );
    final List<String> externalSuggestions = _addressSuggestions(
      isLocal: false,
      prefs: prefs,
      instances: existingInstances,
    );
    if (!_isEdit) {
      _prefillFromSuggestions(
        _localUrl,
        _localTouched,
        localSuggestions,
        isLocal: true,
      );
      _prefillFromSuggestions(
        _externalUrl,
        _externalTouched,
        externalSuggestions,
        isLocal: false,
      );
    }

    final ThemeData theme = Theme.of(context);
    final ColorScheme cs = theme.colorScheme;
    final Color accent = ServiceVisuals.accent(_kind);

    return Scaffold(
      appBar: AppBar(
        title: Text(_isEdit ? 'Edit service' : 'Add service'),
        actions: <Widget>[
          if (_isEdit)
            IconButton(
              tooltip: 'Delete',
              icon: const Icon(Icons.delete_outline),
              onPressed: _delete,
            ),
        ],
      ),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: Insets.page,
          children: <Widget>[
            // Service Hero / Header Card
            Card(
              elevation: 0,
              color: cs.surfaceContainerLow,
              clipBehavior: Clip.antiAlias,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(Radii.md),
                side: BorderSide(
                  color: cs.outlineVariant.withValues(alpha: 0.5),
                ),
              ),
              child: Semantics(
                button: true,
                label: 'Change service',
                child: InkWell(
                  key: const Key('service_header'),
                  onTap: _changeService,
                  child: Padding(
                    padding: const EdgeInsets.all(Insets.lg),
                    child: Row(
                      children: <Widget>[
                        Container(
                          width: 52,
                          height: 52,
                          padding: const EdgeInsets.all(Insets.xs),
                          decoration: BoxDecoration(
                            color: accent.withValues(alpha: 0.15),
                            borderRadius: BorderRadius.circular(Radii.md),
                          ),
                          child: Center(
                            child: ServiceIcon(kind: _kind, size: 36),
                          ),
                        ),
                        const SizedBox(width: Insets.md),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              Row(
                                children: <Widget>[
                                  Flexible(
                                    child: Text(
                                      _kind.displayName,
                                      style:
                                          theme.textTheme.titleLarge?.copyWith(
                                        fontWeight: FontWeight.bold,
                                      ),
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                  if (_kind.isBeta) ...<Widget>[
                                    const SizedBox(width: Insets.xs),
                                    const BetaBadge(),
                                  ],
                                ],
                              ),
                              const SizedBox(height: Insets.xxs),
                              Text(
                                _kind.tagline,
                                style: theme.textTheme.bodyMedium?.copyWith(
                                  color: cs.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: Insets.sm),
                        Icon(Icons.swap_horiz, color: cs.onSurfaceVariant),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: Insets.lg),

            // General Information Card
            _FormSectionCard(
              title: 'General',
              icon: Icons.badge_outlined,
              children: <Widget>[
                TextFormField(
                  controller: _name,
                  decoration: InputDecoration(
                    border: const OutlineInputBorder(),
                    labelText: 'Name',
                    hintText: 'e.g. Home ${_kind.displayName}',
                  ),
                  textInputAction: TextInputAction.next,
                  validator: (String? v) =>
                      (v == null || v.trim().isEmpty) ? 'Required' : null,
                ),
              ],
            ),
            const SizedBox(height: Insets.lg),

            // Connection Card
            _FormSectionCard(
              title: 'Connection',
              icon: Icons.lan_outlined,
              children: <Widget>[
                TextFormField(
                  controller: _localUrl,
                  decoration: InputDecoration(
                    border: const OutlineInputBorder(),
                    labelText: 'Local URL',
                    hintText: _kind.defaultPort == null
                        ? 'http://192.168.1.10'
                        : 'http://192.168.1.10:${_kind.defaultPort}',
                  ),
                  keyboardType: TextInputType.url,
                  autocorrect: false,
                  onChanged: (String v) {
                    _localTouched = true;
                    _clearConnectionTest(v);
                  },
                  validator: _validateUrlsTogether,
                ),
                const SizedBox(height: Insets.md),
                TextFormField(
                  controller: _externalUrl,
                  decoration: InputDecoration(
                    border: const OutlineInputBorder(),
                    labelText: 'External URL',
                    hintText: _kind == ServiceKind.speedtestTracker
                        ? 'https://speedtest.example.com'
                        : 'https://sonarr.example.com',
                  ),
                  keyboardType: TextInputType.url,
                  autocorrect: false,
                  onChanged: (String v) {
                    _externalTouched = true;
                    _clearConnectionTest(v);
                  },
                  validator: _validateUrlsTogether,
                ),
                if (_warnAboutExternalHttp) ...<Widget>[
                  const SizedBox(height: Insets.sm),
                  Container(
                    padding: const EdgeInsets.all(Insets.sm),
                    decoration: BoxDecoration(
                      color: cs.errorContainer.withValues(alpha: 0.5),
                      borderRadius: BorderRadius.circular(Radii.sm),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Icon(
                          Icons.warning_amber_rounded,
                          size: 18,
                          color: cs.error,
                        ),
                        const SizedBox(width: Insets.sm),
                        Expanded(
                          child: Text(
                            'An external or Tailscale HTTP URL does not protect the '
                            'bearer token with TLS. Use HTTPS when possible.',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: cs.onErrorContainer,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: Insets.md),
                DropdownMenu<UrlMode>(
                  initialSelection: _urlMode,
                  label: const Text('URL selection'),
                  expandedInsets: EdgeInsets.zero,
                  dropdownMenuEntries: const <DropdownMenuEntry<UrlMode>>[
                    DropdownMenuEntry<UrlMode>(
                      value: UrlMode.auto,
                      label: 'Auto (probe local, fall back to external)',
                    ),
                    DropdownMenuEntry<UrlMode>(
                      value: UrlMode.forceLocal,
                      label: 'Always local',
                    ),
                    DropdownMenuEntry<UrlMode>(
                      value: UrlMode.forceExternal,
                      label: 'Always external',
                    ),
                  ],
                  onSelected: (UrlMode? m) => setState(() {
                    _urlMode = m ?? _urlMode;
                    _connectionResults = <String, ConnectionTestResult>{};
                  }),
                ),
                if (_kind == ServiceKind.silo) ...<Widget>[
                  const SizedBox(height: Insets.md),
                  TextFormField(
                    controller: _siloApiUrl,
                    decoration: const InputDecoration(
                      border: OutlineInputBorder(),
                      labelText: 'Silo API URL',
                      helperText: 'Silo\'s own API - the address its web UI '
                          'answers on. Requests are read from here; it sits '
                          'beside the Jellyfin-compatible surface above.',
                      helperMaxLines: 2,
                    ),
                    keyboardType: TextInputType.url,
                    autocorrect: false,
                    onChanged: _clearConnectionTest,
                    validator: (String? v) =>
                        (v == null || v.trim().isEmpty) ? 'Required' : null,
                  ),
                ],
              ],
            ),
            const SizedBox(height: Insets.lg),

            // Authentication Card
            _FormSectionCard(
              title: 'Authentication',
              icon: Icons.lock_outline,
              children: _authFields(),
            ),
            const SizedBox(height: Insets.lg),

            // Preferences Card
            _FormSectionCard(
              title: 'Preferences',
              icon: Icons.tune_outlined,
              children: <Widget>[
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Allow self-signed certificates'),
                  subtitle: const Text(
                    'Skip TLS validation for this instance only.',
                  ),
                  value: _allowSelfSigned,
                  onChanged: (bool v) => setState(() {
                    _allowSelfSigned = v;
                    _connectionResults = <String, ConnectionTestResult>{};
                  }),
                ),
                Builder(
                  builder: (BuildContext context) {
                    final bool hasCertificate =
                        ref.watch(clientCertificateProvider) != null;
                    return SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Use client certificate'),
                      subtitle: Text(
                        hasCertificate
                            ? 'Present the imported certificate to this '
                                'instance (mutual TLS).'
                            : 'Import one in Settings > Network > Client '
                                'certificate.',
                      ),
                      // Shows what Save keeps. Without a certificate it can
                      // still be turned off, just not on.
                      value: _useClientCertificate,
                      onChanged: hasCertificate || _useClientCertificate
                          ? (bool v) => setState(() {
                                _useClientCertificate = v;
                                _connectionResults =
                                    <String, ConnectionTestResult>{};
                              })
                          : null,
                    );
                  },
                ),
                ValueListenableBuilder<TextEditingValue>(
                  valueListenable: _externalUrl,
                  builder: (
                    BuildContext context,
                    TextEditingValue external,
                    Widget? _,
                  ) {
                    final bool hasProxy =
                        ref.watch(proxySettingsProvider) != null;
                    final bool hasExternal = external.text.trim().isNotEmpty;
                    return SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Use proxy'),
                      subtitle: Text(
                        !hasProxy
                            ? 'Set up a proxy in Settings > Network'
                            : !hasExternal
                                ? 'Needs an external URL'
                                : 'Sends the external URL through the proxy '
                                    'in Settings > Network',
                      ),
                      // Shows what Save keeps. Without a proxy or an external
                      // URL it can still be turned off, just not on.
                      value: _useProxy,
                      onChanged: (hasProxy && hasExternal) || _useProxy
                          ? (bool v) => setState(() {
                                _useProxy = v;
                                _connectionResults =
                                    <String, ConnectionTestResult>{};
                              })
                          : null,
                    );
                  },
                ),
                if (_kind == ServiceKind.glances ||
                    _kind == ServiceKind.dashdot ||
                    _kind == ServiceKind.gluetun ||
                    _kind == ServiceKind.qbittorrent ||
                    _kind == ServiceKind.slskd ||
                    _kind == ServiceKind.gotify) ...<Widget>[
                  const SizedBox(height: Insets.md),
                  TextFormField(
                    controller: _pollingInterval,
                    decoration: const InputDecoration(
                      border: OutlineInputBorder(),
                      labelText: 'Polling Interval (seconds)',
                      hintText: '5',
                      suffixText: 'sec',
                    ),
                    keyboardType: TextInputType.number,
                    validator: (String? v) {
                      final int? val = int.tryParse(v?.trim() ?? '');
                      if (val == null || val < 1) {
                        return 'Must be at least 1 second';
                      }
                      return null;
                    },
                  ),
                ],
              ],
            ),
            const SizedBox(height: Insets.lg),

            // Connection Test Card
            _FormSectionCard(
              title: 'Diagnostics',
              icon: Icons.cable_outlined,
              subtitle: 'Verify connectivity before saving.',
              children: <Widget>[
                OutlinedButton.icon(
                  onPressed: _testingConnection ? null : _testConnection,
                  icon: _testingConnection
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: ExpressiveProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.play_arrow_outlined),
                  label: Text(
                    _testingConnection ? 'Testing...' : 'Test connection',
                  ),
                ),
                for (final MapEntry<String, ConnectionTestResult> entry
                    in _connectionResults.entries) ...<Widget>[
                  const SizedBox(height: Insets.sm),
                  Container(
                    padding: const EdgeInsets.all(Insets.sm),
                    decoration: BoxDecoration(
                      color:
                          _connectionOutcomeColor(context, entry.value.outcome)
                              .withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(Radii.sm),
                      border: Border.all(
                        color: _connectionOutcomeColor(
                                context, entry.value.outcome)
                            .withValues(alpha: 0.3),
                      ),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Icon(
                          _connectionOutcomeIcon(entry.value.outcome),
                          size: 18,
                          color: _connectionOutcomeColor(
                            context,
                            entry.value.outcome,
                          ),
                        ),
                        const SizedBox(width: Insets.sm),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              Text(
                                '${entry.key}: ${entry.value.message}',
                                style: theme.textTheme.bodyMedium,
                              ),
                              if (entry.value.suggestedUrl
                                  case final String suggested)
                                TextButton(
                                  onPressed: _testingConnection
                                      ? null
                                      : () => _useSuggestedUrl(
                                            entry.key,
                                            suggested,
                                          ),
                                  child: const Text('Use this address'),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: Insets.xl),

            // Save / Submit Button
            SizedBox(
              width: double.infinity,
              height: 48,
              child: FilledButton.icon(
                onPressed: _save,
                icon: const Icon(Icons.check_rounded),
                label: Text(
                  _isEdit ? 'Save changes' : 'Add service',
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
              ),
            ),
            const SizedBox(height: Insets.xl),
          ],
        ),
      ),
    );
  }

  /// Seerr's API key, or a person's own Seerr, Jellyfin or Emby account so
  /// friends and family get only what their Seerr permissions allow.
  List<Widget> _seerrAuthFields() {
    final bool local = _seerrAccount == SeerrAccountKind.local;
    return <Widget>[
      SegmentedButton<bool>(
        segments: const <ButtonSegment<bool>>[
          ButtonSegment<bool>(
            value: false,
            label: Text('API key'),
            icon: Icon(Icons.key),
          ),
          ButtonSegment<bool>(
            value: true,
            label: Text('Sign in'),
            icon: Icon(Icons.person_outline),
          ),
        ],
        selected: <bool>{_seerrSignIn},
        onSelectionChanged: (Set<bool> s) => setState(() {
          _seerrSignIn = s.first;
          _connectionResults = <String, ConnectionTestResult>{};
        }),
      ),
      const SizedBox(height: Insets.md),
      if (!_seerrSignIn)
        TextFormField(
          controller: _apiKey,
          decoration: const InputDecoration(
            border: OutlineInputBorder(),
            labelText: 'API key',
            helperText: 'Settings, General in Seerr. Acts as the Seerr owner.',
          ),
          autocorrect: false,
          onChanged: _clearConnectionTest,
          validator: (String? v) =>
              (v == null || v.trim().isEmpty) ? 'Required' : null,
        )
      else ...<Widget>[
        SegmentedButton<SeerrAccountKind>(
          segments: const <ButtonSegment<SeerrAccountKind>>[
            ButtonSegment<SeerrAccountKind>(
              value: SeerrAccountKind.local,
              label: Text('Seerr account'),
            ),
            ButtonSegment<SeerrAccountKind>(
              value: SeerrAccountKind.mediaServer,
              label: Text('Jellyfin or Emby'),
            ),
          ],
          selected: <SeerrAccountKind>{_seerrAccount},
          onSelectionChanged: (Set<SeerrAccountKind> s) => setState(() {
            _seerrAccount = s.first;
            _connectionResults = <String, ConnectionTestResult>{};
          }),
        ),
        const SizedBox(height: Insets.md),
        TextFormField(
          controller: _username,
          decoration: InputDecoration(
            border: const OutlineInputBorder(),
            labelText: local ? 'Email' : 'Username',
          ),
          keyboardType: local ? TextInputType.emailAddress : TextInputType.text,
          autocorrect: false,
          textInputAction: TextInputAction.next,
          onChanged: _clearConnectionTest,
          validator: (String? v) =>
              (v == null || v.trim().isEmpty) ? 'Required' : null,
        ),
        const SizedBox(height: Insets.md),
        TextFormField(
          controller: _password,
          decoration: InputDecoration(
            border: const OutlineInputBorder(),
            // A Jellyfin or Emby account may have no password.
            labelText: local ? 'Password' : 'Password (Optional)',
            helperText:
                'What this account may do follows its permissions in Seerr.',
            helperMaxLines: 2,
          ),
          obscureText: true,
          onChanged: _clearConnectionTest,
          validator: local
              ? (String? v) => (v == null || v.isEmpty) ? 'Required' : null
              : (String? v) => null,
        ),
      ],
    ];
  }

  List<Widget> _authFields() {
    switch (_kind.authStyle) {
      case AuthStyle.apiKey:
        if (_kind == ServiceKind.seerr) {
          return _seerrAuthFields();
        }
        if (_kind == ServiceKind.myspeed) {
          return <Widget>[
            TextFormField(
              controller: _apiKey,
              decoration: const InputDecoration(
                border: OutlineInputBorder(),
                labelText: 'Password (optional)',
                helperText:
                    'Leave empty if password protection is disabled on your MySpeed instance.',
              ),
              obscureText: true,
              autocorrect: false,
              enableSuggestions: false,
              onChanged: _clearConnectionTest,
              validator: (String? v) => null,
            ),
          ];
        }
        // aria2's credential is its `--rpc-secret`, which the daemon reads
        // from the first parameter of every RPC call rather than from a
        // header - so the field says so. It is optional: a daemon started
        // without a secret answers anyone, and demanding one would lock the
        // user out of a perfectly reachable server.
        if (_kind == ServiceKind.aria2) {
          return <Widget>[
            TextFormField(
              controller: _apiKey,
              decoration: const InputDecoration(
                border: OutlineInputBorder(),
                labelText: 'RPC secret (optional)',
                helperText: 'aria2\'s --rpc-secret, sent as the first '
                    'parameter of every RPC call. Leave empty if the daemon '
                    'has no secret.',
              ),
              autocorrect: false,
              enableSuggestions: false,
              onChanged: _clearConnectionTest,
              validator: (String? v) => null,
            ),
          ];
        }
        if (_kind == ServiceKind.gotify) {
          return <Widget>[
            TextFormField(
              controller: _apiKey,
              decoration: const InputDecoration(
                border: OutlineInputBorder(),
                labelText: 'Client token',
                helperText: 'Create one under Clients in Gotify. An app '
                    'token can only send messages, not read them.',
                helperMaxLines: 2,
              ),
              obscureText: true,
              autocorrect: false,
              enableSuggestions: false,
              onChanged: _clearConnectionTest,
              validator: (String? v) =>
                  (v == null || v.trim().isEmpty) ? 'Required' : null,
            ),
          ];
        }
        if (_kind == ServiceKind.silo) {
          // One key for the native API: it signs in to Silo's own API,
          // where the requests are read from. The API address lives in
          // the address card above, beside the Jellyfin-compatible
          // address the media screens use; the profile resolves from the
          // key when the instance does not name one.
          return <Widget>[
            TextFormField(
              controller: _apiKey,
              decoration: const InputDecoration(
                border: OutlineInputBorder(),
                labelText: 'Silo API key',
                helperText: 'Silo\'s API key. It signs in to Silo\'s own '
                    'API, where the requests are read from.',
                helperMaxLines: 2,
              ),
              obscureText: true,
              autocorrect: false,
              onChanged: _clearConnectionTest,
              validator: (String? v) =>
                  (v == null || v.trim().isEmpty) ? 'Required' : null,
            ),
            // An older build saved a profile override: it outranks the
            // profile the key would derive, and an invisible override is
            // a page that silently reads the wrong place. Shown only
            // when a value exists, so a clean form stays clean.
            if (_siloProfileIdSaved) ...<Widget>[
              const SizedBox(height: Insets.md),
              TextFormField(
                controller: _siloProfileId,
                decoration: const InputDecoration(
                  border: OutlineInputBorder(),
                  labelText: 'Silo profile (saved override)',
                  helperText: 'Requests are read under this profile '
                      'instead of the one the key picks. Clear it and '
                      'save to let the key choose.',
                  helperMaxLines: 3,
                ),
                autocorrect: false,
                onChanged: _clearConnectionTest,
              ),
            ],
          ];
        }
        // Gluetun's control server and slskd can run without auth, through a role with
        // auth = "none" or SLSKD_NO_AUTH=true, and then there is no key to give.
        final bool keyOptional =
            _kind == ServiceKind.gluetun || _kind == ServiceKind.slskd;
        return <Widget>[
          TextFormField(
            controller: _apiKey,
            decoration: InputDecoration(
              border: const OutlineInputBorder(),
              labelText: keyOptional ? 'API key (optional)' : 'API key',
              helperText: _kind == ServiceKind.technitium
                  ? 'Create an API token in Administration > API Tokens in the Technitium console.'
                  : keyOptional
                      ? (_kind == ServiceKind.slskd
                          ? 'Leave empty if authentication is disabled in slskd.'
                          : 'Leave empty if the control server has auth turned off.')
                      : null,
            ),
            autocorrect: false,
            onChanged: _clearConnectionTest,
            validator: (String? v) =>
                !keyOptional && (v == null || v.trim().isEmpty)
                    ? 'Required'
                    : null,
          ),
        ];
      case AuthStyle.bearerToken:
        return <Widget>[
          TextFormField(
            controller: _apiKey,
            decoration: const InputDecoration(
              border: OutlineInputBorder(),
              labelText: 'Bearer API token',
              helperText: 'Requires results:read; speedtests:run is optional.',
            ),
            obscureText: true,
            autocorrect: false,
            enableSuggestions: false,
            onChanged: _clearConnectionTest,
            validator: (String? v) =>
                (v == null || v.trim().isEmpty) ? 'Required' : null,
          ),
        ];
      case AuthStyle.plexToken:
        return <Widget>[
          OutlinedButton.icon(
            onPressed: _signInWithPlex,
            icon: const Icon(Icons.login_rounded),
            label: const Text('Sign in with Plex'),
          ),
          const SizedBox(height: Insets.sm),
          TextFormField(
            controller: _apiKey,
            decoration: const InputDecoration(
              border: OutlineInputBorder(),
              labelText: 'Plex token (X-Plex-Token)',
            ),
            autocorrect: false,
            onChanged: _clearConnectionTest,
            validator: (String? v) =>
                (v == null || v.trim().isEmpty) ? 'Required' : null,
          ),
        ];
      case AuthStyle.userPass:
      case AuthStyle.cookieLogin:
        // Transmission's RPC auth is optional and off in a default install,
        // and an AdGuard Home set up without a user answers anyone, so
        // *neither* field may be required there - demanding credentials would
        // lock users out of a perfectly reachable server.
        final bool authOptional = _kind == ServiceKind.transmission ||
            _kind == ServiceKind.rtorrent ||
            _kind == ServiceKind.adguardHome ||
            // Only a Glances with a password set asks for these.
            _kind == ServiceKind.glances;
        // Emby/Jellyfin accounts may legitimately have no password; every other
        // username/password service (e.g. qBittorrent) requires one, where an
        // empty submission guarantees a failed login.
        final bool passwordOptional = authOptional ||
            _kind == ServiceKind.emby ||
            _kind == ServiceKind.jellyfin;
        final Widget passwordField = TextFormField(
          controller: _password,
          // A stale test result must not survive edited credentials.
          onChanged: _clearConnectionTest,
          decoration: InputDecoration(
            border: const OutlineInputBorder(),
            labelText: passwordOptional ? 'Password (Optional)' : 'Password',
          ),
          obscureText: true,
          validator: passwordOptional
              ? (String? v) => null
              : (String? v) =>
                  (v == null || v.trim().isEmpty) ? 'Required' : null,
        );
        final List<Widget> userPass = <Widget>[
          TextFormField(
            controller: _username,
            onChanged: _clearConnectionTest,
            decoration: InputDecoration(
              border: const OutlineInputBorder(),
              labelText: authOptional ? 'Username (Optional)' : 'Username',
              // Glances' own default. A login exists only when a password is set
              // (`-w --password` in Glances 4, glances.conf in Glances 5).
              hintText: _kind == ServiceKind.glances ? 'glances' : null,
              helperText: _kind == ServiceKind.glances
                  ? 'Only if Glances has a password set'
                  : null,
            ),
            autocorrect: false,
            textInputAction: TextInputAction.next,
            validator: authOptional
                ? (String? v) => null
                : (String? v) =>
                    (v == null || v.trim().isEmpty) ? 'Required' : null,
          ),
          const SizedBox(height: Insets.md),
          passwordField,
        ];

        // Deluge's Web UI has no username at all - only a password - so a
        // username field here would be a dead input that fails validation.
        if (_kind == ServiceKind.deluge) {
          return <Widget>[passwordField];
        }
        if (_kind == ServiceKind.bookorbit) {
          // BookOrbit accounts may arrive through its OIDC (authentik) web
          // login and never carry a usable local password, while its API
          // accepts long-lived `bok_` keys in the same Bearer header - so
          // offer the key as an equal path, qBittorrent-style.
          return <Widget>[
            SegmentedButton<bool>(
              segments: const <ButtonSegment<bool>>[
                ButtonSegment<bool>(
                  value: false,
                  label: Text('Password'),
                  icon: Icon(Icons.password),
                ),
                ButtonSegment<bool>(
                  value: true,
                  label: Text('API key'),
                  icon: Icon(Icons.key),
                ),
              ],
              selected: <bool>{_bookorbitUseApiKey},
              onSelectionChanged: (Set<bool> s) {
                setState(() => _bookorbitUseApiKey = s.first);
                // A completed test describes the credentials it tested;
                // switching the mode invalidates them.
                _clearConnectionTest('');
              },
            ),
            const SizedBox(height: Insets.md),
            if (_bookorbitUseApiKey)
              TextFormField(
                controller: _apiKey,
                decoration: const InputDecoration(
                  border: OutlineInputBorder(),
                  labelText: 'API key',
                  helperText: 'BookOrbit API key (bok_...); '
                      'sent as Authorization: Bearer',
                ),
                autocorrect: false,
                onChanged: _clearConnectionTest,
                validator: (String? v) =>
                    (v == null || v.trim().isEmpty) ? 'Required' : null,
              )
            else
              ...userPass,
          ];
        }
        if (_kind != ServiceKind.qbittorrent) {
          return userPass;
        }
        // qBittorrent 5.2+ accepts either username/password or a stateless
        // API key, so offer both.
        return <Widget>[
          SegmentedButton<bool>(
            segments: const <ButtonSegment<bool>>[
              ButtonSegment<bool>(
                value: false,
                label: Text('Password'),
                icon: Icon(Icons.password),
              ),
              ButtonSegment<bool>(
                value: true,
                label: Text('API key'),
                icon: Icon(Icons.key),
              ),
            ],
            selected: <bool>{_qbitUseApiKey},
            onSelectionChanged: (Set<bool> s) =>
                setState(() => _qbitUseApiKey = s.first),
          ),
          const SizedBox(height: Insets.md),
          if (_qbitUseApiKey)
            TextFormField(
              controller: _apiKey,
              decoration: const InputDecoration(
                border: OutlineInputBorder(),
                labelText: 'API key',
                helperText: 'qBittorrent 5.2+ Web UI setting; '
                    'sent as Authorization: Bearer',
              ),
              autocorrect: false,
              validator: (String? v) =>
                  (v == null || v.trim().isEmpty) ? 'Required' : null,
            )
          else
            ...userPass,
        ];
      case AuthStyle.none:
        return <Widget>[
          Padding(
            padding: const EdgeInsets.symmetric(vertical: Insets.xs),
            child: Row(
              children: <Widget>[
                Icon(
                  Icons.info_outline,
                  size: 20,
                  color: Theme.of(context).colorScheme.primary,
                ),
                const SizedBox(width: Insets.sm),
                Expanded(
                  child: Text(
                    'No authentication credentials are required for ${_kind.displayName}.',
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                ),
              ],
            ),
          ),
        ];
    }
  }

  /// At least one of local / external must be a valid URL, and any entered URL must be valid.
  String? _validateUrlsTogether(String? value) {
    final bool localOk = _isValidUrl(_localUrl.text);
    final bool externalOk = _isValidUrl(_externalUrl.text);
    if (!localOk && !externalOk) {
      return 'Enter at least one valid URL (local or external)';
    }
    if (value != null && value.trim().isNotEmpty && !_isValidUrl(value)) {
      return 'Enter a valid URL';
    }
    return null;
  }

  bool _isValidUrl(String raw) {
    if (raw.trim().isEmpty) {
      return false;
    }
    final Uri? uri = Uri.tryParse(raw.trim());
    return uri != null && uri.hasScheme && uri.host.isNotEmpty;
  }
}

class _FormSectionCard extends StatelessWidget {
  const _FormSectionCard({
    required this.title,
    required this.icon,
    required this.children,
    this.subtitle,
  });

  final String title;
  final IconData icon;
  final String? subtitle;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme cs = theme.colorScheme;

    return Card(
      elevation: 0,
      color: cs.surfaceContainerLow,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(Radii.md),
        side: BorderSide(
          color: cs.outlineVariant.withValues(alpha: 0.4),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(Insets.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Icon(icon, size: 20, color: cs.primary),
                const SizedBox(width: Insets.sm),
                Expanded(
                  child: Text(
                    title,
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
            if (subtitle != null) ...<Widget>[
              const SizedBox(height: Insets.xxs),
              Text(
                subtitle!,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: cs.onSurfaceVariant,
                ),
              ),
            ],
            const SizedBox(height: Insets.md),
            ...children,
          ],
        ),
      ),
    );
  }
}

/// The services by category in a dialog, with the current one ticked and
/// scrolled into view.
class _ServiceKindDialog extends StatefulWidget {
  const _ServiceKindDialog({required this.current});

  final ServiceKind current;

  @override
  State<_ServiceKindDialog> createState() => _ServiceKindDialogState();
}

class _ServiceKindDialogState extends State<_ServiceKindDialog> {
  final GlobalKey _currentKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final BuildContext? current = _currentKey.currentContext;
      if (current != null) {
        Scrollable.ensureVisible(current, alignment: 0.4);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme cs = theme.colorScheme;

    return Dialog(
      clipBehavior: Clip.antiAlias,
      // Narrower margins than the default leave room for long names at
      // large text sizes.
      insetPadding: const EdgeInsets.symmetric(
        horizontal: Insets.md,
        vertical: Insets.lg,
      ),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: 420,
          maxHeight: MediaQuery.sizeOf(context).height * 0.7,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(
                Insets.lg,
                Insets.lg,
                Insets.lg,
                Insets.sm,
              ),
              child: Text('Change service', style: theme.textTheme.titleLarge),
            ),
            Divider(height: 1, color: cs.outlineVariant),
            // Every row is built up front so the current one can be scrolled
            // to, however far down it is.
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.only(bottom: Insets.sm),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    for (final ServiceRole role in ServiceRole.values)
                      ..._section(context, role),
                  ],
                ),
              ),
            ),
            Divider(height: 1, color: cs.outlineVariant),
            Padding(
              padding: const EdgeInsets.all(Insets.sm),
              child: Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: const Text('Cancel'),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _section(BuildContext context, ServiceRole role) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme cs = theme.colorScheme;
    final List<ServiceKind> kinds = ServiceKind.sortedValues
        .where((ServiceKind k) => k.role == role)
        .toList(growable: false);
    if (kinds.isEmpty) {
      return const <Widget>[];
    }
    return <Widget>[
      Padding(
        padding: const EdgeInsets.fromLTRB(
          Insets.lg,
          Insets.md,
          Insets.lg,
          Insets.xs,
        ),
        child: Text(
          ServiceVisuals.roleLabel(role),
          style: theme.textTheme.labelLarge?.copyWith(color: cs.primary),
        ),
      ),
      for (final ServiceKind kind in kinds)
        ListTile(
          key: kind == widget.current
              ? _currentKey
              : ValueKey<String>('service_option_${kind.name}'),
          selected: kind == widget.current,
          selectedTileColor: cs.secondaryContainer.withValues(alpha: 0.6),
          contentPadding: const EdgeInsets.symmetric(horizontal: Insets.lg),
          leading: Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: ServiceVisuals.accent(kind).withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(Radii.sm),
            ),
            alignment: Alignment.center,
            child: ServiceIcon(kind: kind, size: 24),
          ),
          title: Row(
            children: <Widget>[
              Flexible(
                child: Text(
                  kind.displayName,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (kind.isBeta) ...<Widget>[
                const SizedBox(width: Insets.sm),
                const BetaBadge(),
              ],
            ],
          ),
          subtitle: Text(
            kind.tagline,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          trailing: kind == widget.current
              ? Icon(Icons.check, color: cs.primary)
              : null,
          onTap: () => Navigator.of(context).pop(kind),
        ),
    ];
  }
}
