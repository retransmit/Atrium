import 'package:core_models/core_models.dart';
import 'package:core_ui/core_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../aurral_providers.dart';
import '../models/aurral_models.dart';

/// Shows whether Aurral monitors an artist and lets the user change it.
///
/// Aurral's monitoring is artist-centric: following an artist makes Aurral
/// watch for that artist's new releases. The album screen reuses this for the
/// album's artist, because in Aurral's model an album is monitored through
/// its artist rather than on its own.
///
/// The control renders nothing when the instance has no Aurral API key, so a
/// plain Navidrome instance never sees it and never makes an Aurral call —
/// its artist and album screens stay exactly as they were.
///
/// Toggling is optimistic: the switch flips at once, the write goes to
/// Aurral, and the provider is invalidated so the next read confirms. An
/// artist Aurral does not have yet is *added* by monitoring them — a real
/// side effect the server performs, not something this widget fakes.
class AurralMonitoringControl extends ConsumerStatefulWidget {
  const AurralMonitoringControl({
    required this.instance,
    required this.artistMbid,
    this.title = 'Aurral monitoring',
    super.key,
  });

  final Instance instance;

  /// The artist's MusicBrainz id. Callers gate on it being present, since
  /// Aurral keys monitoring by MBID and a Subsonic record may not carry one.
  final String artistMbid;

  /// Section label, so the album screen can make clear this is the artist.
  final String title;

  @override
  ConsumerState<AurralMonitoringControl> createState() =>
      _AurralMonitoringControlState();
}

class _AurralMonitoringControlState
    extends ConsumerState<AurralMonitoringControl> {
  /// The desired value while a write is in flight or awaiting confirmation,
  /// so the switch does not snap back to the stale server value mid-refresh.
  bool? _pending;
  bool _busy = false;

  Future<void> _toggle(bool monitored) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _pending = monitored;
    });
    try {
      final client =
          await ref.read(aurralClientProvider(widget.instance).future);
      await client.setArtistMonitoring(
        widget.artistMbid,
        monitored: monitored,
      );
      ref.invalidate(
        aurralArtistMonitoringProvider((widget.instance, widget.artistMbid)),
      );
    } catch (_) {
      if (mounted) setState(() => _pending = null);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              monitored
                  ? 'Could not start monitoring in Aurral.'
                  : 'Could not stop monitoring in Aurral.',
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final provider = aurralArtistMonitoringProvider(
      (widget.instance, widget.artistMbid),
    );
    final AsyncValue<AurralArtistMonitoring> monitoringAsync = ref.watch(
      provider,
    );
    final bool configured = ref.watch(
      aurralRequestsConfiguredProvider(widget.instance),
    );

    // When the refreshed read catches up with the optimistic value, drop the
    // override so the switch tracks the server from then on.
    ref.listen(provider, (
      AsyncValue<AurralArtistMonitoring>? previous,
      AsyncValue<AurralArtistMonitoring> next,
    ) {
      final bool? pending = _pending;
      if (pending != null && next.value?.monitored == pending) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) setState(() => _pending = null);
        });
      }
    });

    if (!configured || widget.artistMbid.isEmpty) {
      return const SizedBox.shrink();
    }

    final ThemeData theme = Theme.of(context);
    final ColorScheme cs = theme.colorScheme;
    final AurralArtistMonitoring? data = monitoringAsync.value;
    final bool monitored = _pending ?? data?.monitored ?? false;

    final String status;
    if (data == null) {
      status = 'Checking Aurral…';
    } else if (data.monitored) {
      status = 'Monitored — Aurral watches for new releases';
    } else if (data.added) {
      status = 'Not monitored';
    } else {
      status = 'Not in Aurral yet';
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(
        Insets.lg,
        Insets.sm,
        Insets.lg,
        Insets.xs,
      ),
      child: Container(
        padding: const EdgeInsets.symmetric(
          horizontal: Insets.md,
          vertical: Insets.sm,
        ),
        decoration: BoxDecoration(
          color: cs.surfaceContainerHighest.withValues(alpha: 0.45),
          borderRadius: BorderRadius.circular(16),
        ),
        child: Row(
          children: <Widget>[
            Icon(Icons.refresh_rounded, size: 22, color: cs.primary),
            const SizedBox(width: Insets.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Text(
                    widget.title,
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    status,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: cs.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            if (_busy)
              const SizedBox(
                width: 24,
                height: 24,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            else
              Switch(
                  value: monitored, onChanged: (bool? v) => _toggle(v == true),),
          ],
        ),
      ),
    );
  }
}
