import 'dart:async';

import 'package:core_ui/core_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../preferences.dart';
import '../saved_addresses.dart';

/// The two saved base addresses: one internal, one external. Each pre-fills
/// its URL field when adding a service, with that service's default port.
///
/// Changes save themselves as they're typed (once the text is a valid
/// address, or empty to clear it), like the rest of Settings — no save
/// button to remember.
class SavedAddressesScreen extends ConsumerStatefulWidget {
  const SavedAddressesScreen({super.key});

  @override
  ConsumerState<SavedAddressesScreen> createState() =>
      _SavedAddressesScreenState();
}

class _SavedAddressesScreenState extends ConsumerState<SavedAddressesScreen> {
  final TextEditingController _localInput = TextEditingController();
  final TextEditingController _externalInput = TextEditingController();
  final FocusNode _localFocus = FocusNode();
  final FocusNode _externalFocus = FocusNode();
  Timer? _localTimer;
  Timer? _externalTimer;
  bool _initialized = false;

  // True while the exit flush (and any Retry/Discard dialog it opens) runs.
  // A second Back is ignored, and no debounced autosave may start: the
  // dialog steals focus, and the blur handler's rewrite must not save a
  // value Discard is about to drop. Retry writes through the flush instead.
  bool _exitInFlight = false;

  @override
  void initState() {
    super.initState();
    _localInput.addListener(_scheduleLocalSave);
    _externalInput.addListener(_scheduleExternalSave);
    _localFocus.addListener(_onLocalFocusChange);
    _externalFocus.addListener(_onExternalFocusChange);
  }

  @override
  void dispose() {
    _localTimer?.cancel();
    _externalTimer?.cancel();
    _localInput.removeListener(_scheduleLocalSave);
    _externalInput.removeListener(_scheduleExternalSave);
    _localFocus.removeListener(_onLocalFocusChange);
    _externalFocus.removeListener(_onExternalFocusChange);
    _localInput.dispose();
    _externalInput.dispose();
    _localFocus.dispose();
    _externalFocus.dispose();
    super.dispose();
  }

  void _scheduleLocalSave() {
    if (_exitInFlight) {
      return;
    }
    _localTimer?.cancel();
    _localTimer = Timer(const Duration(milliseconds: 600), () async {
      // A failed background write surfaces on the exit flush's dialog;
      // while typing, just let the next debounce (or the flush) retry.
      try {
        await _autoSave(isLocal: true);
      } catch (_) {}
    });
  }

  void _scheduleExternalSave() {
    if (_exitInFlight) {
      return;
    }
    _externalTimer?.cancel();
    _externalTimer = Timer(const Duration(milliseconds: 600), () async {
      try {
        await _autoSave(isLocal: false);
      } catch (_) {}
    });
  }

  /// Saves the field's address once it parses (or clears it when empty).
  /// Half-typed values are left alone until they become valid.
  Future<void> _autoSave({required bool isLocal}) async {
    if (!mounted) {
      return;
    }
    final String raw = (isLocal ? _localInput : _externalInput).text.trim();
    final Preferences prefs = ref.read(preferencesProvider);
    final String? current =
        isLocal ? prefs.savedLocalAddress : prefs.savedExternalAddress;
    if (raw.isEmpty) {
      if (current != null) {
        await (isLocal
            ? ref
                  .read(preferencesProvider.notifier)
                  .setSavedLocalAddress(null)
            : ref
                  .read(preferencesProvider.notifier)
                  .setSavedExternalAddress(null));
      }
      return;
    }
    final String? address = normalizeBaseAddress(
      raw,
      defaultScheme: 'http',
    );
    if (address == null || address == current) {
      return;
    }
    await (isLocal
        ? ref
              .read(preferencesProvider.notifier)
              .setSavedLocalAddress(address)
        : ref
              .read(preferencesProvider.notifier)
              .setSavedExternalAddress(address));
  }

  /// Saves both fields now (cancelling any pending debounce). Throws if a
  /// settings-box write fails; callers decide how to recover.
  Future<void> _flushPendingSaves() async {
    _localTimer?.cancel();
    _externalTimer?.cancel();
    await _autoSave(isLocal: true);
    await _autoSave(isLocal: false);
  }

  void _onLocalFocusChange() => _normalizeOnBlur(
    _localInput,
    _localFocus,
    isLocal: true,
  );

  void _onExternalFocusChange() => _normalizeOnBlur(
    _externalInput,
    _externalFocus,
    isLocal: false,
  );

  /// On leaving a field, show the address as it was saved.
  void _normalizeOnBlur(
    TextEditingController controller,
    FocusNode focus, {
    required bool isLocal,
  }) {
    if (focus.hasFocus) {
      return;
    }
    final String raw = controller.text.trim();
    if (raw.isEmpty) {
      return;
    }
    final String? address = normalizeBaseAddress(
      raw,
      defaultScheme: 'http',
    );
    if (address == null || address == controller.text) {
      return;
    }
    controller.text = address;
    controller.selection = TextSelection.collapsed(offset: address.length);
  }

  @override
  Widget build(BuildContext context) {
    final Preferences prefs = ref.watch(preferencesProvider);
    if (!_initialized) {
      _initialized = true;
      _localInput.text = prefs.savedLocalAddress ?? '';
      _externalInput.text = prefs.savedExternalAddress ?? '';
    }
    // Flush any pending autosave before leaving: disposal alone would
    // cancel the debounce timers and lose a just-typed valid address.
    return PopScope<Object?>(
      canPop: false,
      onPopInvokedWithResult: (bool didPop, Object? result) async {
        if (didPop || _exitInFlight) {
          return;
        }
        _exitInFlight = true;
        // Keep successful saves awaited before navigating; if a write
        // fails, offer Retry/Discard instead of trapping the user on
        // this screen (canPop stays false either way).
        while (mounted) {
          try {
            await _flushPendingSaves();
            break;
          } catch (_) {
            if (!context.mounted) {
              return;
            }
            final bool? retry = await showDialog<bool>(
              context: context,
              builder: (BuildContext dialogContext) => AlertDialog(
                title: const Text("Couldn't save your addresses"),
                content: const Text(
                  'The addresses could not be written. Try again, or '
                  'discard the pending change and leave.',
                ),
                actions: <Widget>[
                  TextButton(
                    onPressed: () =>
                        Navigator.of(dialogContext).pop(false),
                    child: const Text('Discard'),
                  ),
                  FilledButton(
                    onPressed: () => Navigator.of(dialogContext).pop(true),
                    child: const Text('Retry'),
                  ),
                ],
              ),
            );
            if (retry != true) {
              if (retry == false && context.mounted) {
                Navigator.of(context).pop();
              } else {
                // Dismissed without a choice: stay on the screen and let
                // the next Back start the exit flush afresh.
                _exitInFlight = false;
              }
              return;
            }
          }
        }
        if (context.mounted) {
          Navigator.of(context).pop();
        }
      },
      child: Scaffold(
        appBar: AppBar(title: const Text('Saved addresses')),
        body: ListView(
        padding: Insets.page,
        children: <Widget>[
          _AddressField(
            title: 'Internal address',
            subtitle:
                'Pre-fills the Local URL field when adding a service, '
                'with that service\'s default port.',
            hint: '192.168.1.10',
            fieldKey: const Key('saved-local-address-field'),
            controller: _localInput,
            focusNode: _localFocus,
            onSubmitted: () {
              _localTimer?.cancel();
              _autoSave(isLocal: true);
            },
          ),
          const SizedBox(height: Insets.xl),
          _AddressField(
            title: 'External address',
            subtitle:
                'Pre-fills the External URL field when adding a service: '
                'a Tailscale or VPN address gets the service\'s port, an '
                'https:// address behind a reverse proxy gets none. '
                'Leave empty to clear.',
            hint: '100.64.0.10 or https://home.example.com',
            fieldKey: const Key('saved-external-address-field'),
            controller: _externalInput,
            focusNode: _externalFocus,
            onSubmitted: () {
              _externalTimer?.cancel();
              _autoSave(isLocal: false);
            },
          ),
          ],
        ),
      ),
    );
  }
}

class _AddressField extends StatelessWidget {
  const _AddressField({
    required this.title,
    required this.subtitle,
    required this.hint,
    required this.fieldKey,
    required this.controller,
    required this.focusNode,
    required this.onSubmitted,
  });

  final String title;
  final String subtitle;
  final String hint;
  final Key fieldKey;
  final TextEditingController controller;
  final FocusNode focusNode;
  final VoidCallback onSubmitted;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(title, style: theme.textTheme.titleMedium),
        const SizedBox(height: Insets.xxs),
        Text(
          subtitle,
          style: theme.textTheme.bodySmall
              ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
        ),
        const SizedBox(height: Insets.md),
        TextField(
          key: fieldKey,
          controller: controller,
          focusNode: focusNode,
          keyboardType: TextInputType.url,
          autocorrect: false,
          decoration: InputDecoration(
            border: const OutlineInputBorder(),
            hintText: hint,
          ),
          onSubmitted: (_) => onSubmitted(),
        ),
      ],
    );
  }
}
