import 'package:flutter/material.dart';

import 'models/rtorrent_torrent.dart';
import 'rtorrent_torrent_row.dart';

/// A torrent's main action (Start or Stop, whichever applies) with the rest
/// one tap away behind the arrow, as one M3 Expressive split button.
class RtorrentSplitButton extends StatelessWidget {
  const RtorrentSplitButton({
    required this.torrent,
    required this.actions,
    super.key,
  });

  final RtorrentTorrent torrent;
  final RtorrentRowActions actions;

  static const double _height = 48;
  static const Radius _outer = Radius.circular(22);

  Future<void> _openMenu(BuildContext context) async {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final RenderBox button = context.findRenderObject()! as RenderBox;
    final RenderBox overlay = Navigator.of(context, rootNavigator: true)
        .overlay!
        .context
        .findRenderObject()! as RenderBox;
    final Offset topLeft = button.localToGlobal(Offset.zero, ancestor: overlay);

    PopupMenuItem<String> item(
      String value,
      IconData icon,
      String label, {
      Color? color,
    }) =>
        PopupMenuItem<String>(
          value: value,
          // A ListTile, as in the row menu, so a long label wraps instead of
          // overflowing the menu's width.
          child: ListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            leading: Icon(icon, color: color),
            title: Text(label, style: color == null ? null : TextStyle(color: color)),
          ),
        );

    final String? picked = await showMenu<String>(
      context: context,
      useRootNavigator: true,
      position: RelativeRect.fromRect(
        Rect.fromLTWH(topLeft.dx, topLeft.dy + button.size.height, button.size.width, 0),
        Offset.zero & overlay.size,
      ),
      items: <PopupMenuEntry<String>>[
        item('recheck', Icons.fact_check_outlined, 'Check hash'),
        item('reannounce', Icons.campaign_outlined, 'Ask tracker for peers'),
        item('priority', Icons.low_priority, 'Priority'),
        item('label', Icons.label_outline, 'Label'),
        item('location', Icons.drive_file_move_outline, 'Set location'),
        // Only worth offering while the files are held open.
        if (torrent.isOpen) item('close', Icons.eject_outlined, 'Close'),
        const PopupMenuDivider(),
        item('remove', Icons.delete_outline, 'Remove', color: scheme.error),
      ],
    );
    switch (picked) {
      case 'recheck':
        actions.onRecheck();
      case 'reannounce':
        actions.onReannounce();
      case 'priority':
        actions.onPriority();
      case 'label':
        actions.onLabel();
      case 'location':
        actions.onSetLocation();
      case 'close':
        actions.onClose();
      case 'remove':
        actions.onRemove();
    }
  }

  @override
  Widget build(BuildContext context) {
    final bool stopped = torrent.state == 0;
    ButtonStyle style(BorderRadius r, {EdgeInsets? padding}) => FilledButton.styleFrom(
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          minimumSize: const Size(_height, _height),
          maximumSize: const Size(double.infinity, _height),
          padding: padding,
          shape: RoundedRectangleBorder(borderRadius: r),
        );
    return Row(
      children: <Widget>[
        Expanded(
          child: FilledButton.icon(
            style: style(
              // Square where the two segments meet, so they read as one button.
              const BorderRadius.horizontal(left: _outer),
            ),
            onPressed: actions.onStartStop,
            icon: Icon(stopped ? Icons.play_arrow : Icons.stop),
            label: Text(stopped ? 'Start' : 'Stop'),
          ),
        ),
        const SizedBox(width: 2),
        Builder(
          builder: (BuildContext buttonContext) => Tooltip(
            message: 'More actions',
            child: SizedBox(
              width: _height,
              child: FilledButton(
                style: style(
                  const BorderRadius.horizontal(right: _outer),
                  padding: EdgeInsets.zero,
                ),
                onPressed: () => _openMenu(buttonContext),
                child: const Icon(Icons.arrow_drop_down),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
