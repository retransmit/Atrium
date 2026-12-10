import 'package:flutter/material.dart';

/// The actions for the selected torrents, docked at the bottom of the screen
/// while anything is selected.
class RtorrentSelectionBar extends StatelessWidget {
  const RtorrentSelectionBar({
    required this.onStart,
    required this.onStop,
    required this.onRecheck,
    required this.onLabel,
    required this.onRemove,
    super.key,
  });

  final VoidCallback onStart;
  final VoidCallback onStop;
  final VoidCallback onRecheck;
  final VoidCallback onLabel;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return BottomAppBar(
      padding: EdgeInsets.zero,
      child: Row(
        children: <Widget>[
          _Action(icon: Icons.play_arrow, label: 'Start', onTap: onStart),
          _Action(icon: Icons.stop, label: 'Stop', onTap: onStop),
          _Action(
            icon: Icons.fact_check_outlined,
            label: 'Recheck',
            onTap: onRecheck,
          ),
          _Action(icon: Icons.label_outline, label: 'Label', onTap: onLabel),
          _Action(
            icon: Icons.delete_outline,
            label: 'Remove',
            onTap: onRemove,
            color: scheme.error,
          ),
        ],
      ),
    );
  }
}

class _Action extends StatelessWidget {
  const _Action({
    required this.icon,
    required this.label,
    required this.onTap,
    this.color,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final Color fg = color ?? Theme.of(context).colorScheme.onSurfaceVariant;
    return Expanded(
      child: Tooltip(
        message: label,
        child: InkResponse(
          onTap: onTap,
          radius: 32,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: <Widget>[
              Icon(icon, color: fg),
              // Scales down rather than cutting the word on a small phone at
              // large text.
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  label,
                  maxLines: 1,
                  style: Theme.of(context)
                      .textTheme
                      .labelMedium
                      ?.copyWith(color: fg),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
