import 'package:core_ui/core_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../preferences.dart';
import '../saved_addresses.dart';

/// Manage the base addresses (local and external) offered when adding a
/// service. The starred address of each kind pre-fills the add form; every
/// saved address is also offered there as a chip, with the new service's
/// default port filled in.
class SavedAddressesScreen extends ConsumerStatefulWidget {
  const SavedAddressesScreen({super.key});

  @override
  ConsumerState<SavedAddressesScreen> createState() =>
      _SavedAddressesScreenState();
}

class _SavedAddressesScreenState extends ConsumerState<SavedAddressesScreen> {
  final TextEditingController _localInput = TextEditingController();
  final TextEditingController _externalInput = TextEditingController();

  @override
  void dispose() {
    _localInput.dispose();
    _externalInput.dispose();
    super.dispose();
  }

  SnackBar _message(String text) => SnackBar(content: Text(text));

  Future<void> _addLocal() async {
    final String? address = normalizeBaseAddress(
      _localInput.text,
      defaultScheme: 'http',
    );
    if (address == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        _message('Enter a valid address, e.g. 192.168.1.10'),
      );
      return;
    }
    if (ref.read(preferencesProvider).localSavedAddresses.contains(address)) {
      ScaffoldMessenger.of(context).showSnackBar(
        _message('$address is already saved'),
      );
      return;
    }
    await ref
        .read(preferencesProvider.notifier)
        .addLocalSavedAddress(address);
    _localInput.clear();
  }

  Future<void> _addExternal() async {
    final String? address = normalizeBaseAddress(
      _externalInput.text,
      defaultScheme: 'https',
    );
    if (address == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        _message('Enter a valid address, e.g. sonarr.example.com'),
      );
      return;
    }
    if (ref
        .read(preferencesProvider)
        .externalSavedAddresses
        .contains(address)) {
      ScaffoldMessenger.of(context).showSnackBar(
        _message('$address is already saved'),
      );
      return;
    }
    await ref
        .read(preferencesProvider.notifier)
        .addExternalSavedAddress(address);
    _externalInput.clear();
  }

  @override
  Widget build(BuildContext context) {
    final Preferences prefs = ref.watch(preferencesProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Saved addresses')),
      body: ListView(
        padding: Insets.page,
        children: <Widget>[
          _AddressSection(
            title: 'Local addresses',
            subtitle:
                'Pre-filled as the local URL when adding a service, with '
                'that service\'s default port.',
            hint: '192.168.1.10',
            inputKey: const Key('add-local-address-field'),
            controller: _localInput,
            onAdd: _addLocal,
            entries: <_AddressEntry>[
              for (final String address in prefs.localSavedAddresses)
                _AddressEntry(
                  address: address,
                  isDefault: prefs.defaultLocalAddress == address,
                  onSetDefault: () => ref
                      .read(preferencesProvider.notifier)
                      .setDefaultLocalAddress(
                        prefs.defaultLocalAddress == address ? null : address,
                      ),
                  onDelete: () => ref
                      .read(preferencesProvider.notifier)
                      .removeLocalSavedAddress(address),
                ),
            ],
          ),
          const SizedBox(height: Insets.xl),
          _AddressSection(
            title: 'External addresses',
            subtitle:
                'Pre-filled as the external URL when adding a service. '
                'Addresses from services you add are remembered here too.',
            hint: 'sonarr.example.com',
            inputKey: const Key('add-external-address-field'),
            controller: _externalInput,
            onAdd: _addExternal,
            entries: <_AddressEntry>[
              for (final String address in prefs.externalSavedAddresses)
                _AddressEntry(
                  address: address,
                  isDefault: prefs.defaultExternalAddress == address,
                  onSetDefault: () => ref
                      .read(preferencesProvider.notifier)
                      .setDefaultExternalAddress(
                        prefs.defaultExternalAddress == address
                            ? null
                            : address,
                      ),
                  onDelete: () => ref
                      .read(preferencesProvider.notifier)
                      .removeExternalSavedAddress(address),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _AddressEntry {
  const _AddressEntry({
    required this.address,
    required this.isDefault,
    required this.onSetDefault,
    required this.onDelete,
  });

  final String address;
  final bool isDefault;
  final VoidCallback onSetDefault;
  final VoidCallback onDelete;
}

class _AddressSection extends StatelessWidget {
  const _AddressSection({
    required this.title,
    required this.subtitle,
    required this.hint,
    required this.inputKey,
    required this.controller,
    required this.onAdd,
    required this.entries,
  });

  final String title;
  final String subtitle;
  final String hint;
  final Key inputKey;
  final TextEditingController controller;
  final VoidCallback onAdd;
  final List<_AddressEntry> entries;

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
        if (entries.isEmpty)
          Text(
            'None saved yet.',
            style: theme.textTheme.bodyMedium
                ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
          )
        else
          for (final _AddressEntry entry in entries)
            Card(
              margin: const EdgeInsets.only(bottom: Insets.sm),
              elevation: 0,
              color: theme.colorScheme.surfaceContainerLow,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(Radii.md),
                side: BorderSide(
                  color: theme.colorScheme.outlineVariant
                      .withValues(alpha: 0.4),
                ),
              ),
              child: ListTile(
                title: Text(entry.address),
                subtitle: entry.isDefault ? const Text('Default') : null,
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    IconButton(
                      tooltip: entry.isDefault
                          ? 'Clear default'
                          : 'Set as default',
                      icon: Icon(
                        entry.isDefault
                            ? Icons.star
                            : Icons.star_border_outlined,
                        color: entry.isDefault
                            ? theme.colorScheme.primary
                            : null,
                      ),
                      onPressed: entry.onSetDefault,
                    ),
                    IconButton(
                      tooltip: 'Delete ${entry.address}',
                      icon: const Icon(Icons.delete_outline),
                      onPressed: entry.onDelete,
                    ),
                  ],
                ),
              ),
            ),
        const SizedBox(height: Insets.sm),
        Row(
          children: <Widget>[
            Expanded(
              child: TextField(
                key: inputKey,
                controller: controller,
                keyboardType: TextInputType.url,
                autocorrect: false,
                decoration: InputDecoration(
                  border: const OutlineInputBorder(),
                  hintText: hint,
                ),
                onSubmitted: (_) => onAdd(),
              ),
            ),
            const SizedBox(width: Insets.sm),
            FilledButton.icon(
              onPressed: onAdd,
              icon: const Icon(Icons.add),
              label: const Text('Add'),
            ),
          ],
        ),
      ],
    );
  }
}
