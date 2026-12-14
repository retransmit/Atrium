import 'package:collection/collection.dart';
import 'package:core_models/core_models.dart';
import 'package:core_profile/core_profile.dart';
import 'package:core_ui/core_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'bazarr_link.dart';
import 'bazarr_link_providers.dart';

/// The body of "Connected instances" on a Bazarr's instance form: which
/// Radarr and Sonarr this Bazarr serves subtitles for (model:
/// `bazarr_link.dart`).
///
/// Each row is detected from Bazarr's own settings unless the user picks
/// something else. Picking the detected instance stores "automatic" rather
/// than a fixed id, so the badge always tells the truth: Detected means it
/// follows Bazarr's configuration, Set by you means it doesn't. Picks are
/// written straight away, not on the form's Save.
///
/// Renders nothing unless [bazarrId] is a saved Bazarr of the active profile.
/// The title and description come from the card the form puts it in, like
/// the form's other sections.
class BazarrConnectedAppsSection extends ConsumerWidget {
  const BazarrConnectedAppsSection({required this.bazarrId, super.key});

  final String bazarrId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final Instance? bazarr = ref.watch(instanceByIdProvider(bazarrId));
    if (bazarr == null || bazarr.kind != ServiceKind.bazarr) {
      return const SizedBox.shrink();
    }
    final BazarrLinkStatus status =
        ref.watch(bazarrLinkStatusProvider(bazarrId));
    final ThemeData theme = Theme.of(context);
    final TextStyle? note = theme.textTheme.bodySmall
        ?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    final bool anyAddress = bazarrArrKinds.any(
      (ServiceKind kind) =>
          status.detection?.of(kind).address?.isNotEmpty ?? false,
    );
    // Where Bazarr connects shows on each row, so this line only reports
    // trouble. Progress shows on the Detect button alone: a line appearing
    // and vanishing for each read made the form jump.
    final String? statusText = status.detectError != null
        ? "Couldn't read Bazarr's settings. Check the connection above."
        : !status.detecting && status.detection != null && !anyAddress
            ? 'Bazarr has no Radarr or Sonarr set up.'
            : null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        for (final ServiceKind kind in bazarrArrKinds)
          _LinkTile(bazarr: bazarr, kind: kind),
        const SizedBox(height: Insets.sm),
        // Text left, button right, like the app's other text-and-button rows.
        Row(
          children: <Widget>[
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  if (statusText != null) ...<Widget>[
                    Text(statusText, style: note),
                    const SizedBox(height: Insets.xs),
                  ],
                  Text(
                    'Compares the API keys Atrium uses with the ones Bazarr '
                    'uses for Radarr and Sonarr.',
                    style: note,
                  ),
                ],
              ),
            ),
            const SizedBox(width: Insets.md),
            OutlinedButton.icon(
              onPressed:
                  status.detecting ? null : () => _detectAgain(context, ref),
              icon: status.detecting
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: ExpressiveProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.manage_search_outlined),
              label: Text(status.detecting ? 'Detecting…' : 'Detect'),
            ),
          ],
        ),
      ],
    );
  }

  // Re-reads Bazarr's settings only; the user's choices stay.
  Future<void> _detectAgain(BuildContext context, WidgetRef ref) async {
    final ScaffoldMessengerState? messenger =
        ScaffoldMessenger.maybeOf(context);
    try {
      final ArrLinkDetection result = await redetectBazarrLinks(ref, bazarrId);
      if (!context.mounted) {
        return;
      }
      final List<Instance> instances = ref.read(activeInstancesProvider);
      final List<String> names = <String>[
        for (final ServiceKind kind in bazarrArrKinds)
          if (instances.firstWhereOrNull(
            (Instance i) => i.id == result.of(kind).instanceId,
          )
              case final Instance found)
            found.name,
      ];
      messenger?.showSnackBar(
        SnackBar(
          content: Text(
            names.isNotEmpty
                ? 'Found ${names.join(' and ')}'
                : "Bazarr isn't connected to any Radarr or Sonarr set up here",
          ),
        ),
      );
    } catch (_) {
      messenger?.showSnackBar(
        const SnackBar(content: Text("Couldn't read Bazarr's settings")),
      );
    }
  }
}

/// Everything one row and its picker show, from the providers.
class _RowModel {
  _RowModel({
    required this.bazarr,
    required this.kind,
    required this.status,
    required this.arrs,
    required this.bazarrs,
    required this.entries,
  })  : state = status.of(kind),
        stored = bazarr.links[kind.name],
        detectedId = status.detection?.of(kind).instanceId {
    row = linkRowOf(
      bazarrId: bazarr.id,
      state: state,
      stored: stored,
      entries: entries,
    );
  }

  factory _RowModel.watch(WidgetRef ref, Instance bazarr, ServiceKind kind) {
    final List<Instance> instances = ref.watch(activeInstancesProvider);
    return _RowModel(
      bazarr: bazarr,
      kind: kind,
      status: ref.watch(bazarrLinkStatusProvider(bazarr.id)),
      arrs: instances
          .where((Instance i) => i.kind == kind)
          .toList(growable: false),
      bazarrs: instances
          .where((Instance i) => i.kind == ServiceKind.bazarr)
          .toList(growable: false),
      entries: ref.watch(bazarrLinkEntriesProvider(kind)),
    );
  }

  final Instance bazarr;
  final ServiceKind kind;
  final BazarrLinkStatus status;
  final List<Instance> arrs;
  final List<Instance> bazarrs;
  final List<BazarrLinkEntry> entries;
  final LinkState state;
  final String? stored;
  final String? detectedId;
  late final LinkRow row;

  String get label => kind.displayName;

  String get bazarrName =>
      bazarr.name.trim().isEmpty ? 'Bazarr' : bazarr.name.trim();

  String? get address => status.detection?.of(kind).address;

  /// Why the row is not linked.
  String get notLinkedReason {
    if (row.outranked) {
      return row.outrankedByManual
          ? 'Another Bazarr has the detected instance set by hand'
          : 'Another Bazarr is connected to the detected instance too';
    }
    if (status.detection != null) {
      return 'Nothing detected';
    }
    return status.detectError != null
        ? "Couldn't read Bazarr's settings"
        : "Reading Bazarr's settings…";
  }

  /// The badge for [arrId], if any.
  String? badgeOf(String arrId) {
    if (state.how == LinkHow.manual && arrId == state.arrId) {
      return 'Set by you';
    }
    return arrId == detectedId ? 'Detected' : null;
  }

  /// Another Bazarr serving [arrId] (the one pages use), for the "moves the
  /// link" hint.
  String? ownerNameOf(String arrId) {
    final String? owner = bazarrForArr(arrId, entries);
    if (owner == null || owner == bazarr.id) {
      return null;
    }
    return bazarrs.firstWhereOrNull((Instance b) => b.id == owner)?.name;
  }

  String descriptionOf(String arrId) {
    if (arrId == detectedId) {
      return 'Same API key Bazarr uses for $label';
    }
    if (arrId == row.selected) {
      return 'Linked to $bazarrName';
    }
    final String? owner = ownerNameOf(arrId);
    return owner != null
        ? 'Linked to $owner. Picking it here moves the link.'
        : 'Not linked to any Bazarr';
  }
}

class _LinkTile extends ConsumerWidget {
  const _LinkTile({required this.bazarr, required this.kind});

  final Instance bazarr;
  final ServiceKind kind;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final _RowModel model = _RowModel.watch(ref, bazarr, kind);
    final ThemeData theme = Theme.of(context);
    final String? selected = model.row.selected;

    final String choice;
    String? detail;
    String? badge;
    if (selected == null) {
      choice = 'Not linked';
      detail = model.notLinkedReason;
    } else if (selected == Instance.linkNone) {
      choice = 'None';
      detail = "Don't show subtitles on ${model.label} pages";
    } else if (model.state.how == LinkHow.stale) {
      choice = 'Unavailable instance';
      detail = 'Deleted or disabled. Pick another one, or None.';
    } else {
      choice =
          model.arrs.firstWhereOrNull((Instance a) => a.id == selected)?.name ??
              selected;
      badge = model.badgeOf(selected);
    }

    final String? address = model.address;
    final bool hasAddress = address != null && address.isNotEmpty;

    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: Icon(
        ServiceVisuals.icon(kind),
        color: ServiceVisuals.accent(kind),
      ),
      // The badge right of the kind and the address right of the instance,
      // so both line up at the right edge, left of the chevron.
      title: Row(
        children: <Widget>[
          Expanded(child: Text(model.label)),
          if (badge != null) ...<Widget>[
            const SizedBox(width: Insets.sm),
            _LinkBadge(label: badge),
          ],
        ],
      ),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          // The instance name gives way first; the address keeps its full
          // width unless it is longer than most of the row.
          LayoutBuilder(
            builder: (BuildContext context, BoxConstraints constraints) => Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    choice,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (hasAddress) ...<Widget>[
                  const SizedBox(width: Insets.sm),
                  ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: constraints.maxWidth * 0.6,
                    ),
                    child: _AddressChip(address: address),
                  ),
                ],
              ],
            ),
          ),
          if (detail != null) Text(detail),
        ],
      ),
      isThreeLine: detail != null,
      trailing: Icon(
        Icons.chevron_right,
        color: theme.colorScheme.onSurfaceVariant,
      ),
      onTap: () => showModalBottomSheet<void>(
        context: context,
        useRootNavigator: true,
        showDragHandle: true,
        isScrollControlled: true,
        builder: (BuildContext sheetContext) =>
            _LinkPickerSheet(bazarrId: bazarr.id, kind: kind),
      ),
    );
  }
}

/// Where Bazarr connects to this Radarr or Sonarr, e.g. `radarr:7878`, as it
/// is written in Bazarr's settings.
class _AddressChip extends StatelessWidget {
  const _AddressChip({required this.address});

  final String address;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;
    return Semantics(
      label: 'Bazarr connects to $address',
      excludeSemantics: true,
      child: Container(
        padding: const EdgeInsets.symmetric(
          horizontal: Insets.sm,
          vertical: Insets.xxs,
        ),
        decoration: BoxDecoration(
          color: colors.surfaceContainerHighest,
          borderRadius: Radii.chip,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(Icons.lan_outlined, size: 14, color: colors.onSurfaceVariant),
            const SizedBox(width: Insets.xs),
            Flexible(
              child: Text(
                address,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: colors.onSurfaceVariant,
                  fontFamily: 'monospace',
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// "Detected" (primary container) or "Set by you" (secondary container).
class _LinkBadge extends StatelessWidget {
  const _LinkBadge({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = Theme.of(context).colorScheme;
    final bool detected = label == 'Detected';
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: Insets.sm,
        vertical: Insets.xxs,
      ),
      decoration: BoxDecoration(
        color: detected ? colors.primaryContainer : colors.secondaryContainer,
        borderRadius: Radii.chip,
      ),
      child: Text(
        label,
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
              color: detected
                  ? colors.onPrimaryContainer
                  : colors.onSecondaryContainer,
            ),
      ),
    );
  }
}

/// The picker for one row. Watches the live state, so a detection finishing
/// while it is open shows up. A pick is saved before the sheet closes, so
/// the form's Save or another pick never reads the links from before it.
class _LinkPickerSheet extends ConsumerStatefulWidget {
  const _LinkPickerSheet({required this.bazarrId, required this.kind});

  final String bazarrId;
  final ServiceKind kind;

  @override
  ConsumerState<_LinkPickerSheet> createState() => _LinkPickerSheetState();
}

class _LinkPickerSheetState extends ConsumerState<_LinkPickerSheet> {
  ServiceKind get kind => widget.kind;
  String get bazarrId => widget.bazarrId;

  /// A pick is being written; further picks and closing wait for it.
  bool _saving = false;

  @override
  Widget build(BuildContext context) {
    final Instance? bazarr = ref.watch(instanceByIdProvider(bazarrId));
    if (bazarr == null) {
      return const SizedBox.shrink();
    }
    final _RowModel model = _RowModel.watch(ref, bazarr, kind);
    final ThemeData theme = Theme.of(context);
    final String? selected = model.row.selected;
    final String? address = model.address;

    return PopScope(
      canPop: !_saving,
      child: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.only(bottom: Insets.lg),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Padding(
                padding: Insets.pageH,
                child: Text(model.label, style: theme.textTheme.titleMedium),
              ),
              if (address != null && address.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    Insets.lg,
                    Insets.xs,
                    Insets.lg,
                    0,
                  ),
                  child: Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: _AddressChip(address: address),
                  ),
                ),
              const SizedBox(height: Insets.sm),
              // Radios as in the app's other single-choice lists. The rows
              // handle taps themselves, because re-picking the selected row
              // can mean something (back to automatic), which a radio's own
              // tap never reports.
              RadioGroup<String>(
                groupValue: selected ?? _notLinked,
                // Arrow keys on a focused radio. Taps go through the rows.
                onChanged: (String? value) {
                  if (value == Instance.linkNone ||
                      model.arrs.any((Instance a) => a.id == value)) {
                    _pick(context, model, value!);
                  }
                },
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    if (selected == null)
                      _PickOption(
                        value: _notLinked,
                        label: 'Not linked',
                        description: model.notLinkedReason,
                        selected: true,
                        onTap: () => Navigator.of(context).pop(),
                      ),
                    for (final Instance arr in model.arrs)
                      _PickOption(
                        value: arr.id,
                        label: arr.name,
                        description: model.descriptionOf(arr.id),
                        badge: model.badgeOf(arr.id),
                        selected: arr.id == selected,
                        onTap: () => _pick(context, model, arr.id),
                      ),
                    if (model.state.how == LinkHow.stale &&
                        model.stored != null)
                      _PickOption(
                        value: model.stored!,
                        label: 'Unavailable instance',
                        description:
                            'Deleted or disabled. Pick another one, or None.',
                        selected: selected == model.stored,
                        onTap: () => Navigator.of(context).pop(),
                      ),
                    _PickOption(
                      value: Instance.linkNone,
                      label: 'None',
                      description:
                          "Don't show subtitles on ${model.label} pages",
                      selected: selected == Instance.linkNone,
                      onTap: () => _pick(context, model, Instance.linkNone),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _pick(
    BuildContext context,
    _RowModel model,
    String pick,
  ) async {
    if (_saving) {
      return;
    }
    final NavigatorState navigator = Navigator.of(context);
    final ScaffoldMessengerState? messenger =
        ScaffoldMessenger.maybeOf(context);
    final Map<String, String?> plan = planLinkPick(
      kind: kind,
      bazarrId: bazarrId,
      pick: pick,
      bazarrs: model.bazarrs,
      state: model.state,
      detectedId: model.detectedId,
      entries: model.entries,
    );
    final String? profileId = ref.read(activeProfileProvider)?.id;
    final ProfileListController profiles =
        ref.read(profileListProvider.notifier);
    if (plan.isEmpty || profileId == null) {
      navigator.pop();
      return;
    }

    final List<Instance> changed = <Instance>[
      for (final Instance b in model.bazarrs)
        if (plan.containsKey(b.id)) withLink(b, kind, plan[b.id]),
    ];
    setState(() => _saving = true);
    bool saved = false;
    try {
      await profiles.upsertInstances(profileId, changed);
      saved = true;
    } catch (_) {
      // Reported below, once the sheet is closed.
    }
    if (mounted) {
      setState(() => _saving = false);
      navigator.pop();
    }
    if (saved) {
      final String? arrName =
          model.arrs.firstWhereOrNull((Instance a) => a.id == pick)?.name;
      messenger?.showSnackBar(
        SnackBar(
          content: Text(
            pick == Instance.linkNone
                ? '${model.label} unlinked'
                : 'Linked ${arrName ?? model.label}',
          ),
        ),
      );
    } else {
      messenger?.showSnackBar(
        const SnackBar(content: Text("Couldn't save the link")),
      );
    }
  }
}

/// The picker's radio value for "Not linked"; instance ids are never empty.
const String _notLinked = '';

class _PickOption extends StatelessWidget {
  const _PickOption({
    required this.value,
    required this.label,
    required this.description,
    required this.selected,
    required this.onTap,
    this.badge,
  });

  final String value;
  final String label;
  final String description;
  final String? badge;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final String? badge = this.badge;
    return ListTile(
      selected: selected,
      contentPadding: Insets.pageH,
      // Drawn by the enclosing RadioGroup; the tile takes the tap.
      leading: IgnorePointer(child: Radio<String>(value: value)),
      title: Text(label),
      subtitle: Text(description),
      trailing: badge == null ? null : _LinkBadge(label: badge),
      onTap: onTap,
    );
  }
}
