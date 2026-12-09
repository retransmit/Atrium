import 'package:core_ui/core_ui.dart';
import 'package:flutter/material.dart';

/// A single-field prompt dialog that owns its [TextEditingController].
///
/// The controller lives for as long as the dialog's own [State], so Flutter
/// disposes it only after the route has finished animating out. Disposing a
/// controller as soon as `showDialog` returns crashes in debug builds, because
/// the dialog's `TextField` is still attached to it during teardown.
class TechnitiumTextPromptDialog extends StatefulWidget {
  const TechnitiumTextPromptDialog({
    required this.title,
    this.actionLabel = 'Save',
    this.labelText,
    this.hintText,
    this.initialValue = '',
    this.maxLines = 1,
    this.keyboardType,
    this.trim = true,
    this.requireNonEmpty = true,
    super.key,
  });

  final String title;
  final String actionLabel;
  final String? labelText;
  final String? hintText;
  final String initialValue;
  final int maxLines;
  final TextInputType? keyboardType;

  /// Whether the submitted text is trimmed before it is returned.
  final bool trim;

  /// When true, pressing [actionLabel] with an empty value keeps the dialog
  /// open instead of closing it.
  final bool requireNonEmpty;

  /// Shows the prompt and resolves to the submitted text, or null on cancel.
  static Future<String?> show(
    BuildContext context, {
    required String title,
    String actionLabel = 'Save',
    String? labelText,
    String? hintText,
    String initialValue = '',
    int maxLines = 1,
    TextInputType? keyboardType,
    bool trim = true,
    bool requireNonEmpty = true,
  }) {
    return showDialog<String>(
      context: context,
      builder: (BuildContext ctx) => TechnitiumTextPromptDialog(
        title: title,
        actionLabel: actionLabel,
        labelText: labelText,
        hintText: hintText,
        initialValue: initialValue,
        maxLines: maxLines,
        keyboardType: keyboardType,
        trim: trim,
        requireNonEmpty: requireNonEmpty,
      ),
    );
  }

  @override
  State<TechnitiumTextPromptDialog> createState() =>
      _TechnitiumTextPromptDialogState();
}

class _TechnitiumTextPromptDialogState extends State<TechnitiumTextPromptDialog> {
  late final TextEditingController _controller =
      TextEditingController(text: widget.initialValue);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final String raw = _controller.text;
    final String value = widget.trim ? raw.trim() : raw;
    if (widget.requireNonEmpty && value.isEmpty) return;
    Navigator.of(context).pop(value);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: SingleChildScrollView(
        child: TextField(
          controller: _controller,
          autofocus: widget.maxLines == 1,
          maxLines: widget.maxLines,
          keyboardType: widget.keyboardType,
          decoration: InputDecoration(
            border: const OutlineInputBorder(),
            labelText: widget.labelText,
            hintText: widget.hintText,
          ),
        ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _submit,
          child: Text(widget.actionLabel),
        ),
      ],
    );
  }
}

/// Values captured by [TechnitiumCreateZoneDialog].
typedef TechnitiumNewZone = ({
  String name,
  String type,
  String? forwarder,
});

/// Dialog for creating a DNS zone.
class TechnitiumCreateZoneDialog extends StatefulWidget {
  const TechnitiumCreateZoneDialog({super.key});

  /// Shows the dialog and resolves to the entered zone, or null on cancel.
  static Future<TechnitiumNewZone?> show(BuildContext context) {
    return showDialog<TechnitiumNewZone>(
      context: context,
      builder: (BuildContext ctx) => const TechnitiumCreateZoneDialog(),
    );
  }

  @override
  State<TechnitiumCreateZoneDialog> createState() =>
      _TechnitiumCreateZoneDialogState();
}

class _TechnitiumCreateZoneDialogState
    extends State<TechnitiumCreateZoneDialog> {
  final TextEditingController _nameController = TextEditingController();
  final TextEditingController _forwarderController = TextEditingController();
  String _zoneType = 'Primary';

  @override
  void dispose() {
    _nameController.dispose();
    _forwarderController.dispose();
    super.dispose();
  }

  void _submit() {
    final String name = _nameController.text.trim();
    if (name.isEmpty) return;
    final String forwarder = _forwarderController.text.trim();
    final TechnitiumNewZone result = (
      name: name,
      type: _zoneType,
      forwarder: forwarder.isEmpty ? null : forwarder,
    );
    Navigator.of(context).pop(result);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Create DNS Zone'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            TextField(
              controller: _nameController,
              autofocus: true,
              decoration: const InputDecoration(
                border: OutlineInputBorder(),
                labelText: 'Zone name',
                hintText: 'e.g. home.arpa',
              ),
            ),
            const SizedBox(height: Insets.sm),
            DropdownButtonFormField<String>(
              initialValue: _zoneType,
              decoration: const InputDecoration(
                border: OutlineInputBorder(),
                labelText: 'Zone type',
              ),
              items: const <String>[
                'Primary',
                'Secondary',
                'Stub',
                'Forwarder',
              ]
                  .map(
                    (String t) =>
                        DropdownMenuItem<String>(value: t, child: Text(t)),
                  )
                  .toList(),
              onChanged: (String? value) {
                if (value != null) setState(() => _zoneType = value);
              },
            ),
            if (_zoneType == 'Forwarder') ...<Widget>[
              const SizedBox(height: Insets.sm),
              TextField(
                controller: _forwarderController,
                decoration: const InputDecoration(
                  border: OutlineInputBorder(),
                  labelText: 'Forwarder address',
                  hintText: '1.1.1.1',
                ),
              ),
            ],
          ],
        ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _submit,
          child: const Text('Create'),
        ),
      ],
    );
  }
}

/// Values captured by [TechnitiumAddRecordDialog].
typedef TechnitiumNewRecord = ({
  String type,
  String domain,
  String value,
  int ttl,
});

/// Dialog for adding a record to a DNS zone.
class TechnitiumAddRecordDialog extends StatefulWidget {
  const TechnitiumAddRecordDialog({required this.zoneName, super.key});

  final String zoneName;

  /// Shows the dialog and resolves to the entered record, or null on cancel.
  static Future<TechnitiumNewRecord?> show(
    BuildContext context, {
    required String zoneName,
  }) {
    return showDialog<TechnitiumNewRecord>(
      context: context,
      builder: (BuildContext ctx) => TechnitiumAddRecordDialog(
        zoneName: zoneName,
      ),
    );
  }

  @override
  State<TechnitiumAddRecordDialog> createState() =>
      _TechnitiumAddRecordDialogState();
}

class _TechnitiumAddRecordDialogState extends State<TechnitiumAddRecordDialog> {
  final TextEditingController _domainController = TextEditingController();
  final TextEditingController _valueController = TextEditingController();
  final TextEditingController _ttlController =
      TextEditingController(text: '3600');
  String _recordType = 'A';

  @override
  void dispose() {
    _domainController.dispose();
    _valueController.dispose();
    _ttlController.dispose();
    super.dispose();
  }

  String get _valueLabel => switch (_recordType) {
        'A' || 'AAAA' => 'IP Address',
        'CNAME' => 'Target Domain',
        'TXT' => 'Text Value',
        'MX' => 'Mail Exchange',
        'PTR' => 'PTR Name',
        'NS' => 'Name Server',
        'FWD' => 'Forwarder Address',
        _ => 'Value',
      };

  void _submit() {
    final String value = _valueController.text.trim();
    if (value.isEmpty) return;
    final TechnitiumNewRecord result = (
      type: _recordType,
      domain: _domainController.text.trim(),
      value: value,
      ttl: int.tryParse(_ttlController.text.trim()) ?? 3600,
    );
    Navigator.of(context).pop(result);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Add DNS Record'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            DropdownButtonFormField<String>(
              initialValue: _recordType,
              decoration: const InputDecoration(
                border: OutlineInputBorder(),
                labelText: 'Type',
              ),
              items: const <String>[
                'A',
                'AAAA',
                'CNAME',
                'TXT',
                'MX',
                'PTR',
                'NS',
                'FWD',
              ]
                  .map(
                    (String t) =>
                        DropdownMenuItem<String>(value: t, child: Text(t)),
                  )
                  .toList(),
              onChanged: (String? value) {
                if (value != null) setState(() => _recordType = value);
              },
            ),
            const SizedBox(height: Insets.sm),
            TextField(
              controller: _domainController,
              decoration: InputDecoration(
                border: const OutlineInputBorder(),
                labelText: 'Name / Subdomain',
                hintText:
                    widget.zoneName.isEmpty ? '@' : widget.zoneName,
              ),
            ),
            const SizedBox(height: Insets.sm),
            TextField(
              controller: _valueController,
              decoration: InputDecoration(
                border: const OutlineInputBorder(),
                labelText: _valueLabel,
              ),
            ),
            const SizedBox(height: Insets.sm),
            TextField(
              controller: _ttlController,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                border: OutlineInputBorder(),
                labelText: 'TTL (seconds)',
              ),
            ),
          ],
        ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _submit,
          child: const Text('Add'),
        ),
      ],
    );
  }
}
