import 'dart:typed_data';

import 'package:core_models/core_models.dart';
import 'package:core_ui/core_ui.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:progress_indicator_m3e/progress_indicator_m3e.dart';

import 'models/rtorrent_torrent.dart';

import 'rtorrent_api.dart';
import 'rtorrent_providers.dart';

/// Opens the add-torrent sheet for [instance].
///
/// The optional arguments prefill the sheet when another app shares torrents
/// with Atrium: [initialLink] for a magnet or `.torrent` URL, or [initialFiles]
/// for one or more `.torrent` files handed over as bytes. A batch shares one
/// directory and one start choice, since answering those per torrent is
/// unusable past a handful.
Future<void> showRtorrentAddSheet(
  BuildContext context,
  Instance instance, {
  String? initialLink,
  List<TorrentFileArg>? initialFiles,
}) {
  return showModalBottomSheet<void>(
    context: context,
    // The sheet is a route too, so it needs the root navigator for the
    // same reason a pushed page does.
    useRootNavigator: true,
    isScrollControlled: true,
    builder: (BuildContext context) => _RtorrentAddSheet(
      instance: instance,
      initialLink: initialLink,
      initialFiles: initialFiles,
    ),
  );
}

/// One `.torrent` handed to the sheet, as bytes plus a name to show.
///
/// A record rather than a class so the app can pass these in without the
/// service packages needing a shared type to depend on.
typedef TorrentFileArg = ({Uint8List bytes, String? name});

enum _AddMode { link, file }

/// A [ConsumerStatefulWidget] rather than a sheet borrowing the caller's `ref`:
/// the list behind it polls every few seconds, and a borrowed ref is pruned on
/// that rebuild, leaving the sheet's controls dead.
class _RtorrentAddSheet extends ConsumerStatefulWidget {
  const _RtorrentAddSheet({
    required this.instance,
    this.initialLink,
    this.initialFiles,
  });

  final Instance instance;
  final String? initialLink;
  final List<TorrentFileArg>? initialFiles;

  @override
  ConsumerState<_RtorrentAddSheet> createState() => _RtorrentAddSheetState();
}

class _RtorrentAddSheetState extends ConsumerState<_RtorrentAddSheet> {
  final TextEditingController _link = TextEditingController();
  final TextEditingController _directory = TextEditingController();
  final TextEditingController _newLabel = TextEditingController();

  /// The label chip picked; `''` is No label. A typed new label wins.
  String _label = '';

  String get _chosenLabel {
    final String typed = _newLabel.text.trim();
    return typed.isNotEmpty ? typed : _label;
  }

  _AddMode _mode = _AddMode.link;
  bool _startPaused = false;
  bool _busy = false;

  final List<TorrentFileArg> _files = <TorrentFileArg>[];

  /// How far through a batch the submit has got, for the button label.
  int _done = 0;

  @override
  void initState() {
    super.initState();
    final List<TorrentFileArg>? shared = widget.initialFiles;
    if (shared != null && shared.isNotEmpty) {
      _mode = _AddMode.file;
      _files.addAll(shared);
    } else if (widget.initialLink != null) {
      _link.text = widget.initialLink!;
    }
  }

  String get _fileLabel => switch (_files.length) {
        0 => 'Choose .torrent files',
        1 => _files.first.name ?? 'One torrent',
        final int n => '$n torrents',
      };

  /// A batch can take a while, so the button counts rather than just spinning.
  String get _addLabel {
    if (!_busy) {
      return _mode == _AddMode.file && _files.length > 1
          ? 'Add ${_files.length}'
          : 'Add';
    }
    if (_mode == _AddMode.file && _files.length > 1) {
      return 'Adding $_done of ${_files.length}...';
    }
    return 'Adding...';
  }

  static String _batchResult(int total, int failed) {
    if (failed == 0) {
      return total == 1 ? 'Sent to rTorrent' : '$total sent to rTorrent';
    }
    if (failed == total) {
      return total == 1 ? 'Add failed' : 'All $total failed';
    }
    return 'Sent ${total - failed} of $total, $failed failed';
  }

  @override
  void dispose() {
    _link.dispose();
    _directory.dispose();
    _newLabel.dispose();
    super.dispose();
  }

  Future<void> _pickFile() async {
    final FilePickerResult? result = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: <String>['torrent'],
    );
    // pickFiles is already multi-select; the old code then threw the result
    // away with singleOrNull, so choosing more than one silently did nothing.
    final List<PlatformFile> picked = result?.files ?? <PlatformFile>[];
    if (picked.isEmpty) return;
    // Read now: on Android the pick is a content:// URI, not a reopenable path.
    final List<TorrentFileArg> read = <TorrentFileArg>[];
    for (final PlatformFile file in picked) {
      read.add((bytes: await file.readAsBytes(), name: file.name));
    }
    if (!mounted) return;
    setState(() {
      _files
        ..clear()
        ..addAll(read);
    });
  }

  bool get _canSubmit {
    if (_busy) return false;
    return switch (_mode) {
      _AddMode.link => _link.text.trim().isNotEmpty,
      _AddMode.file => _files.isNotEmpty,
    };
  }

  Future<void> _submit() async {
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    final NavigatorState navigator = Navigator.of(context);
    // The user can swipe the sheet away while this runs, so everything it
    // needs afterwards is taken now: the form's values, and the app's
    // provider container to refresh the list through (this sheet's ref goes
    // with the sheet).
    final ProviderContainer container =
        ProviderScope.containerOf(context, listen: false);
    final String? dir =
        _directory.text.trim().isEmpty ? null : _directory.text.trim();
    final String label = _chosenLabel;
    final String link = _link.text.trim();
    void close() {
      if (mounted) navigator.pop();
    }

    setState(() => _busy = true);
    try {
      final RtorrentApi api =
          await container.read(rtorrentApiProvider(widget.instance).future);
      switch (_mode) {
        case _AddMode.link:
          await api.addUrl(
            link,
            start: !_startPaused,
            directory: dir,
            label: label,
          );
        case _AddMode.file:
          // One failure does not abandon the rest of the batch; what failed is
          // reported at the end instead.
          int failed = 0;
          for (final TorrentFileArg file in _files) {
            try {
              await api.addFile(
                file.bytes,
                start: !_startPaused,
                directory: dir,
                label: label,
              );
            } catch (_) {
              failed++;
            }
            if (mounted) setState(() => _done++);
          }
          container.invalidate(rtorrentRawTorrentsProvider(widget.instance));
          close();
          messenger.showSnackBar(
            SnackBar(content: Text(_batchResult(_files.length, failed))),
          );
          return;
      }
      container.invalidate(rtorrentRawTorrentsProvider(widget.instance));
      close();
      // The `*_verbose` load commands fault on a bad URI, so reaching here
      // means rTorrent accepted it. It says nothing about the tracker yet.
      messenger.showSnackBar(
        const SnackBar(content: Text('Sent to rTorrent')),
      );
    } catch (e) {
      if (mounted) setState(() => _busy = false);
      messenger.showSnackBar(SnackBar(content: Text('Add failed: $e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final List<RtorrentTorrent> all =
        ref.watch(rtorrentRawTorrentsProvider(widget.instance)).value ??
            const <RtorrentTorrent>[];
    final String? defaultDir =
        ref.watch(rtorrentDefaultDirectoryProvider(widget.instance)).value;
    final List<String> folders = rtorrentFolderSuggestions(all);
    final List<String> labels = rtorrentLabels(all);
    final TextTheme text = Theme.of(context).textTheme;
    return Padding(
      padding: EdgeInsets.only(
        left: Insets.md,
        right: Insets.md,
        top: Insets.md,
        bottom: MediaQuery.viewInsetsOf(context).bottom + Insets.md,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Text('Add torrent', style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: Insets.md),
            SegmentedButton<_AddMode>(
              segments: const <ButtonSegment<_AddMode>>[
                ButtonSegment<_AddMode>(
                  value: _AddMode.link,
                  label: Text('Magnet or URL'),
                  icon: Icon(Icons.link),
                ),
                ButtonSegment<_AddMode>(
                  value: _AddMode.file,
                  label: Text('File'),
                  icon: Icon(Icons.attach_file),
                ),
              ],
              selected: <_AddMode>{_mode},
              onSelectionChanged: _busy
                  ? null
                  : (Set<_AddMode> s) => setState(() => _mode = s.first),
            ),
            const SizedBox(height: Insets.md),
            if (_mode == _AddMode.link)
              TextField(
                controller: _link,
                autofocus: true,
                minLines: 1,
                maxLines: 3,
                decoration: const InputDecoration(
                  border: OutlineInputBorder(),
                  labelText: 'magnet: link or .torrent URL',
                ),
                onChanged: (_) => setState(() {}),
              )
            else
              OutlinedButton.icon(
                onPressed: _busy ? null : _pickFile,
                icon: const Icon(Icons.folder_open),
                label: Text(_fileLabel),
              ),
            const SizedBox(height: Insets.md),
            TextField(
              controller: _directory,
              decoration: InputDecoration(
                border: const OutlineInputBorder(),
                labelText: 'Download folder (optional)',
                hintText: defaultDir == null ? null : 'Default: $defaultDir',
                helperText: 'A path as the server sees it, not your phone',
              ),
            ),
            if (folders.isNotEmpty) ...<Widget>[
              const SizedBox(height: Insets.sm),
              Wrap(
                spacing: Insets.sm,
                runSpacing: Insets.xs,
                children: <Widget>[
                  for (final String f in folders)
                    ActionChip(
                      label: Text(f, overflow: TextOverflow.ellipsis),
                      onPressed: _busy
                          ? null
                          : () => setState(() => _directory.text = f),
                    ),
                ],
              ),
            ],
            const SizedBox(height: Insets.md),
            Text('Label', style: text.titleSmall),
            const SizedBox(height: Insets.sm),
            Wrap(
              spacing: Insets.sm,
              runSpacing: Insets.xs,
              children: <Widget>[
                for (final String l in <String>[...labels, ''])
                  ChoiceChip(
                    label: Text(l.isEmpty ? 'No label' : l),
                    selected: _newLabel.text.trim().isEmpty && _label == l,
                    onSelected: _busy
                        ? null
                        : (_) => setState(() {
                              _label = l;
                              _newLabel.clear();
                            }),
                  ),
              ],
            ),
            const SizedBox(height: Insets.sm),
            TextField(
              controller: _newLabel,
              enabled: !_busy,
              // A label, not a hint, so screen readers still name the field
              // once something is typed in it.
              decoration: const InputDecoration(
                border: OutlineInputBorder(),
                labelText: 'New label',
              ),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: Insets.sm),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: _startPaused,
              onChanged:
                  _busy ? null : (bool v) => setState(() => _startPaused = v),
              title: const Text('Add stopped'),
            ),
            const SizedBox(height: Insets.sm),
            FilledButton.icon(
              onPressed: _canSubmit ? _submit : null,
              icon: _busy
                  ? const SizedBox.square(
                      dimension: 18,
                      child: CircularProgressIndicatorM3E(
                        size: CircularProgressM3ESize.s,
                      ),
                    )
                  : const Icon(Icons.add),
              label: Text(_addLabel),
            ),
          ],
        ),
      ),
    );
  }
}
