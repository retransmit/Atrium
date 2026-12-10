import 'package:core_models/core_models.dart';
import 'package:core_ui/core_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:progress_indicator_m3e/progress_indicator_m3e.dart';

import 'models/rtorrent_detail.dart';
import 'rtorrent_api.dart';
import 'rtorrent_file_tree.dart';
import 'rtorrent_format.dart';
import 'rtorrent_providers.dart';

/// The torrent's files as a folder tree, each row with its progress and a
/// priority pill. A folder's pill sets every file inside it.
class RtorrentFilesTab extends ConsumerStatefulWidget {
  const RtorrentFilesTab({
    required this.instance,
    required this.hash,
    required this.detail,
    super.key,
  });

  final Instance instance;
  final String hash;
  final RtorrentDetail detail;

  @override
  ConsumerState<RtorrentFilesTab> createState() => _RtorrentFilesTabState();
}

class _RtorrentFilesTabState extends ConsumerState<RtorrentFilesTab> {
  /// Folders the user opened or closed, by path, against the default: top
  /// level open, deeper ones closed.
  final Map<String, bool> _open = <String, bool>{};
  bool _busy = false;

  bool _isOpen(RtorrentFileNode n, int depth) => _open[n.path] ?? depth == 0;

  Future<void> _setPriority(RtorrentFileNode n, int priority) async {
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    setState(() => _busy = true);
    try {
      final RtorrentApi api =
          await ref.read(rtorrentApiProvider(widget.instance).future);
      if (n.isFolder) {
        await api.setFilePriorities(widget.hash, n.fileIndexes, priority);
      } else {
        await api.setFilePriority(widget.hash, n.fileIndex!, priority);
      }
      // The user may have left the tab while this ran; the change went
      // through, and the next poll shows it.
      if (mounted) {
        ref.invalidate(
          rtorrentDetailProvider(RtorrentDetailArgs(widget.instance, widget.hash)),
        );
      }
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('Could not update: $e')));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (widget.detail.files.isEmpty) {
      return const EmptyView(
        icon: Icons.insert_drive_file_outlined,
        title: 'No files',
        message: 'rTorrent has no file list for this torrent yet.',
      );
    }
    final List<(RtorrentFileNode, int)> rows = <(RtorrentFileNode, int)>[];
    void walk(List<RtorrentFileNode> nodes, int depth) {
      for (final RtorrentFileNode n in nodes) {
        rows.add((n, depth));
        if (n.isFolder && _isOpen(n, depth)) walk(n.children, depth + 1);
      }
    }

    walk(buildRtorrentFileTree(widget.detail.files), 0);
    return ListView.builder(
      padding: const EdgeInsets.symmetric(vertical: Insets.sm),
      itemCount: rows.length,
      itemBuilder: (BuildContext context, int i) {
        final (RtorrentFileNode n, int depth) = rows[i];
        return _Row(
          node: n,
          depth: depth,
          open: n.isFolder && _isOpen(n, depth),
          busy: _busy,
          onToggle: n.isFolder
              ? () => setState(() => _open[n.path] = !_isOpen(n, depth))
              : null,
          onPriority: (int p) => _setPriority(n, p),
        );
      },
    );
  }
}

/// Levels of indentation shown; deeper folders line up with the last one.
const int _maxIndent = 5;

/// Width of one level of indentation, and of the chevron slot, so a guide
/// line drawn under a folder's chevron runs down past its children.
const double _step = 20;

/// An icon for a file, picked from its extension.
IconData _fileIcon(String name) {
  final int dot = name.lastIndexOf('.');
  final String ext = dot < 0 ? '' : name.substring(dot + 1).toLowerCase();
  return switch (ext) {
    'mkv' || 'mp4' || 'avi' || 'mov' || 'm4v' || 'wmv' || 'webm' || 'ts' || 'm2ts' =>
      Icons.movie_outlined,
    'mp3' || 'flac' || 'm4a' || 'aac' || 'ogg' || 'opus' || 'wav' || 'alac' =>
      Icons.music_note_outlined,
    'jpg' || 'jpeg' || 'png' || 'gif' || 'webp' || 'bmp' => Icons.image_outlined,
    'srt' || 'ass' || 'ssa' || 'sub' || 'idx' || 'vtt' => Icons.subtitles_outlined,
    'iso' || 'img' || 'bin' || 'cue' => Icons.album_outlined,
    'zip' || 'rar' || '7z' || 'tar' || 'gz' || 'xz' || 'bz2' || 'zst' =>
      Icons.folder_zip_outlined,
    'txt' || 'nfo' || 'md' || 'pdf' || 'epub' || 'log' => Icons.description_outlined,
    _ => Icons.insert_drive_file_outlined,
  };
}

class _Row extends StatelessWidget {
  const _Row({
    required this.node,
    required this.depth,
    required this.open,
    required this.busy,
    required this.onToggle,
    required this.onPriority,
  });

  final RtorrentFileNode node;
  final int depth;
  final bool open;
  final bool busy;
  final VoidCallback? onToggle;
  final ValueChanged<int> onPriority;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final TextStyle? meta =
        theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant);
    final RtorrentFileNode n = node;
    // Indentation stops growing past a few levels, so a deeply nested
    // torrent still leaves room for the name and the pill.
    final int levels = depth < _maxIndent ? depth : _maxIndent;
    final bool skipped = !n.isFolder && n.priority == 0;
    return InkWell(
      onTap: onToggle,
      child: Stack(
        children: <Widget>[
          // One line per level, under the chevron of each folder above.
          for (int l = 0; l < levels; l++)
            Positioned(
              key: ValueKey<String>('rt-tree-guide-$l'),
              left: Insets.md + l * _step + _step / 2,
              top: 0,
              bottom: 0,
              width: 1,
              child: ColoredBox(color: scheme.outlineVariant),
            ),
          Padding(
            padding: EdgeInsets.fromLTRB(
              Insets.md + levels * _step,
              Insets.sm,
              Insets.sm,
              Insets.sm,
            ),
            child: Row(
              children: <Widget>[
                // The chevron slot is kept for files too, so names line up.
                SizedBox(
                  width: _step,
                  child: n.isFolder
                      ? Icon(
                          open ? Icons.expand_more : Icons.chevron_right,
                          size: 20,
                          color: scheme.onSurfaceVariant,
                        )
                      : null,
                ),
                const SizedBox(width: Insets.xxs),
                Icon(
                  n.isFolder
                      ? (open ? Icons.folder_open : Icons.folder_outlined)
                      : _fileIcon(n.name),
                  size: 20,
                  color: n.isFolder ? scheme.primary : scheme.onSurfaceVariant,
                ),
                const SizedBox(width: Insets.sm),
                Expanded(
                  child: _Text(node: n, skipped: skipped, meta: meta),
                ),
                const SizedBox(width: Insets.sm),
                _PriorityPill(
                  name: n.name,
                  priority: n.priority,
                  enabled: !busy,
                  onPicked: onPriority,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// The name, then for a folder its totals and for a file its own bar.
class _Text extends StatelessWidget {
  const _Text({required this.node, required this.skipped, required this.meta});

  final RtorrentFileNode node;
  final bool skipped;
  final TextStyle? meta;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final RtorrentFileNode n = node;
    final String pct = '${(n.progress * 100).toStringAsFixed(0)}%';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          n.name,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          // A skipped file is not downloaded, so it reads as faded.
          style: TextStyle(
            color: skipped
                ? scheme.onSurface.withValues(alpha: 0.5)
                : scheme.onSurface,
            fontWeight: n.isFolder ? FontWeight.w500 : null,
          ),
        ),
        if (n.isFolder)
          Text(
            '$pct · ${n.fileCount} ${n.fileCount == 1 ? 'file' : 'files'} · '
            '${rtFmtBytes(n.sizeBytes)}',
            style: meta,
          )
        else ...<Widget>[
          const SizedBox(height: Insets.xxs),
          LinearProgressIndicatorM3E(
            value: n.progress,
            // A file's own progress never animates, so it stays flat.
            shape: ProgressM3EShape.flat,
            size: LinearProgressM3ESize.s,
          ),
          const SizedBox(height: Insets.xxs),
          Text('$pct · ${rtFmtBytes(n.sizeBytes)}', style: meta),
        ],
      ],
    );
  }
}

/// Skip, Normal or High (Mixed for a folder whose files differ). Three
/// states, not a checkbox: rTorrent tells high from normal, a tick cannot.
class _PriorityPill extends StatelessWidget {
  const _PriorityPill({
    required this.name,
    required this.priority,
    required this.enabled,
    required this.onPicked,
  });

  final String name;
  final int? priority;
  final bool enabled;
  final ValueChanged<int> onPicked;

  static String label(int? p) => switch (p) {
        null => 'Mixed',
        0 => 'Skip',
        2 => 'High',
        _ => 'Normal',
      };

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final (Color bg, Color fg) = switch (priority) {
      0 => (scheme.surfaceContainerHighest, scheme.onSurfaceVariant),
      2 => (scheme.primaryContainer, scheme.onPrimaryContainer),
      _ => (scheme.secondaryContainer, scheme.onSecondaryContainer),
    };
    return PopupMenuButton<int>(
      tooltip: 'Priority for $name',
      enabled: enabled,
      useRootNavigator: true,
      initialValue: priority,
      itemBuilder: (BuildContext context) => const <PopupMenuEntry<int>>[
        PopupMenuItem<int>(value: 0, child: Text('Skip')),
        PopupMenuItem<int>(value: 1, child: Text('Normal')),
        PopupMenuItem<int>(value: 2, child: Text('High')),
      ],
      onSelected: onPicked,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: Insets.md, vertical: Insets.xs),
        decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(16)),
        child: Text(
          label(priority),
          style: theme.textTheme.labelMedium?.copyWith(color: fg),
        ),
      ),
    );
  }
}
