import 'package:flutter/foundation.dart';

import 'models/rtorrent_detail.dart';

/// A folder or file in a torrent, built from rTorrent's flat file paths.
@immutable
class RtorrentFileNode {
  const RtorrentFileNode._({
    required this.name,
    required this.path,
    required this.children,
    this.fileIndex,
    this.file,
  });

  final String name;

  /// Path from the torrent's root, without a leading slash.
  final String path;

  /// The file's position in rTorrent's file list, which is how
  /// `f.priority.set` addresses it. Null for a folder.
  final int? fileIndex;
  final RtorrentFile? file;

  /// Folders first, then files, each alphabetical.
  final List<RtorrentFileNode> children;

  bool get isFolder => fileIndex == null;

  Iterable<RtorrentFileNode> get _files sync* {
    if (!isFolder) {
      yield this;
      return;
    }
    for (final RtorrentFileNode c in children) {
      yield* c._files;
    }
  }

  int get sizeBytes => _files.fold(0, (int sum, RtorrentFileNode n) => sum + n.file!.sizeBytes);

  int get fileCount => _files.length;

  List<int> get fileIndexes => <int>[for (final RtorrentFileNode n in _files) n.fileIndex!];

  /// 0 - 1, weighted by size so a big unfinished file is not hidden by many
  /// small finished ones.
  double get progress {
    int total = 0;
    double done = 0;
    for (final RtorrentFileNode n in _files) {
      total += n.file!.sizeBytes;
      done += n.file!.sizeBytes * n.file!.progress;
    }
    return total <= 0 ? 0 : (done / total).clamp(0, 1).toDouble();
  }

  /// The priority every file below shares, or null when they differ.
  int? get priority {
    int? shared;
    for (final RtorrentFileNode n in _files) {
      final int p = n.file!.priority;
      if (shared == null) {
        shared = p;
      } else if (shared != p) {
        return null;
      }
    }
    return shared;
  }
}

/// Builds the folder tree a person expects from the flat path list.
List<RtorrentFileNode> buildRtorrentFileTree(List<RtorrentFile> files) {
  final _Folder root = _Folder('', '');
  for (int i = 0; i < files.length; i++) {
    final List<String> parts =
        files[i].path.split('/').where((String p) => p.isNotEmpty).toList();
    if (parts.isEmpty) continue;
    _Folder at = root;
    for (int d = 0; d < parts.length - 1; d++) {
      final String childPath = at.path.isEmpty ? parts[d] : '${at.path}/${parts[d]}';
      at = at.folders.putIfAbsent(parts[d], () => _Folder(parts[d], childPath));
    }
    at.files.add((i, parts.last, files[i]));
  }
  return root.build();
}

class _Folder {
  _Folder(this.name, this.path);

  final String name;
  final String path;
  final Map<String, _Folder> folders = <String, _Folder>{};
  final List<(int, String, RtorrentFile)> files = <(int, String, RtorrentFile)>[];

  List<RtorrentFileNode> build() {
    int byName(String a, String b) => a.toLowerCase().compareTo(b.toLowerCase());
    final List<_Folder> fs = folders.values.toList()
      ..sort((_Folder a, _Folder b) => byName(a.name, b.name));
    final List<(int, String, RtorrentFile)> leaves = files.toList()
      ..sort(((int, String, RtorrentFile) a, (int, String, RtorrentFile) b) => byName(a.$2, b.$2));
    return <RtorrentFileNode>[
      for (final _Folder f in fs)
        RtorrentFileNode._(name: f.name, path: f.path, children: f.build()),
      for (final (int i, String name, RtorrentFile file) in leaves)
        RtorrentFileNode._(
          name: name,
          path: path.isEmpty ? name : '$path/$name',
          children: const <RtorrentFileNode>[],
          fileIndex: i,
          file: file,
        ),
    ];
  }
}
