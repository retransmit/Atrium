import 'dart:io';
import 'dart:typed_data';

import 'package:core_networking/core_networking.dart';
import 'package:core_ui/core_ui.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../client_certificate.dart';

/// A certificate file the user picked.
class PickedCertificate {
  const PickedCertificate({required this.bytes, required this.name});

  final Uint8List bytes;
  final String name;
}

/// Opens the system file picker for a .p12 / .pfx file.
///
/// The picker keeps its own copy of the file in the app's cache (Android)
/// or temp folder (iOS). It is removed once read, so the only copy left is
/// the one in secure storage.
Future<PickedCertificate?> pickCertificateFile({
  Future<PlatformFile?> Function()? pick,
  Future<void> Function()? clearPickerCopies,
}) async {
  final PlatformFile? file = await (pick ??
      () => FilePicker.pickFile(
            type: FileType.custom,
            allowedExtensions: const <String>['p12', 'pfx'],
          ))();
  if (file == null) return null;
  try {
    return PickedCertificate(bytes: await file.readAsBytes(), name: file.name);
  } finally {
    try {
      await (clearPickerCopies ?? _clearPickerCopies)();
    } on Object {
      // Best effort: the import itself must not fail over cleanup.
    }
  }
}

Future<void> _clearPickerCopies() async {
  if (!Platform.isAndroid && !Platform.isIOS) return;
  await FilePicker.clearTemporaryFiles();
}

/// Settings > Network > Client certificate: import, replace or remove the
/// certificate presented to servers that require mutual TLS.
class ClientCertificateScreen extends ConsumerStatefulWidget {
  const ClientCertificateScreen({super.key, this.pick = pickCertificateFile});

  final Future<PickedCertificate?> Function() pick;

  @override
  ConsumerState<ClientCertificateScreen> createState() =>
      _ClientCertificateScreenState();
}

class _ClientCertificateScreenState
    extends ConsumerState<ClientCertificateScreen> {
  String? _error;
  bool _busy = false;

  Future<void> _import() async {
    final PickedCertificate? file;
    try {
      file = await widget.pick();
    } on Object {
      if (mounted) setState(() => _error = 'Could not open that file.');
      return;
    }
    if (file == null || !mounted) return;
    final String? password = await _askPassword(file.name);
    if (password == null || !mounted) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref.read(clientCertificateProvider.notifier).import(
            bytes: file.bytes,
            password: password,
            fileName: file.name,
          );
    } on ClientCertificateException {
      _error = 'Wrong password, or not a .p12/.pfx file';
    } on Object {
      _error = 'Could not save the certificate. Try again.';
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<String?> _askPassword(String fileName) => showDialog<String>(
        context: context,
        builder: (BuildContext context) =>
            _PasswordDialog(fileName: fileName),
      );

  Future<void> _remove() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref.read(clientCertificateProvider.notifier).remove();
    } on Object {
      _error = 'Could not remove the certificate. Try again.';
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ClientCertificate? cert = ref.watch(clientCertificateProvider);
    final ThemeData theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Client certificate')),
      body: ListView(
        padding: Insets.pageH.add(const EdgeInsets.symmetric(vertical: 16)),
        children: <Widget>[
          const Text(
            "For servers behind mutual TLS, like Cloudflare's mTLS rules. "
            'Import the .p12 or .pfx file and its password.',
          ),
          const SizedBox(height: Insets.lg),
          if (cert == null)
            Align(
              alignment: Alignment.centerLeft,
              child: FilledButton.icon(
                onPressed: _busy ? null : _import,
                icon: const Icon(Icons.upload_file_outlined),
                label: const Text('Import certificate'),
              ),
            )
          else ...<Widget>[
            Card(
              margin: EdgeInsets.zero,
              child: ListTile(
                leading: const Icon(Icons.verified_user_outlined),
                title: Text(cert.fileName),
                subtitle: Text(
                  'Imported '
                  '${MaterialLocalizations.of(context).formatMediumDate(cert.importedAt.toLocal())}',
                ),
              ),
            ),
            const SizedBox(height: Insets.md),
            Row(
              children: <Widget>[
                OutlinedButton(
                  onPressed: _busy ? null : _import,
                  child: const Text('Replace'),
                ),
                const SizedBox(width: Insets.md),
                TextButton(
                  onPressed: _busy ? null : _remove,
                  child: const Text('Remove'),
                ),
              ],
            ),
          ],
          if (_error != null) ...<Widget>[
            const SizedBox(height: Insets.md),
            Text(
              _error!,
              style: TextStyle(color: theme.colorScheme.error),
            ),
          ],
          const SizedBox(height: Insets.lg),
          Text(
            'Not included in profile exports. Import it again on a new phone. '
            'Turn on "Use client certificate" on each instance that needs it.',
            style: theme.textTheme.bodySmall,
          ),
        ],
      ),
    );
  }
}

/// Asks for the certificate's password. Owns its controller so the dialog's
/// closing animation never touches a disposed one.
class _PasswordDialog extends StatefulWidget {
  const _PasswordDialog({required this.fileName});

  final String fileName;

  @override
  State<_PasswordDialog> createState() => _PasswordDialogState();
}

class _PasswordDialogState extends State<_PasswordDialog> {
  final TextEditingController _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('Certificate password'),
        content: TextField(
          controller: _controller,
          obscureText: true,
          autofocus: true,
          decoration: InputDecoration(
            border: const OutlineInputBorder(),
            labelText: 'Password for ${widget.fileName}',
          ),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(_controller.text),
            child: const Text('Import'),
          ),
        ],
      );
}
