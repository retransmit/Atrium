import 'package:core_models/core_models.dart';
import 'package:core_profile/core_profile.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'docker_shell.dart';
import 'ssh_connector.dart';
import 'terminal_hub.dart';
import 'terminal_screen.dart';

/// Lifecycle controls for a service with container shell access configured.
class ContainerActions extends ConsumerStatefulWidget {
  const ContainerActions({required this.instance, super.key});

  final Instance instance;

  @override
  ConsumerState<ContainerActions> createState() => _ContainerActionsState();
}

class _ContainerActionsState extends ConsumerState<ContainerActions> {
  DockerAction? _pending;
  bool _executing = false;

  Future<void> _run(Instance host, DockerAction action) async {
    if (_pending != null) return;
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    final HostSession session = ref.read(terminalHubProvider).session(host.id);
    final String container = widget.instance.dockerContainer.trim();
    setState(() => _pending = action);
    try {
      if (action == DockerAction.stop ||
          action == DockerAction.restart ||
          action == DockerAction.pause) {
        final bool? confirmed = await showDialog<bool>(
          context: context,
          builder: (BuildContext context) => AlertDialog(
            title: Text('${_label(action)}?'),
            content: Text(
              'This will interrupt $container and may affect active tasks.',
            ),
            actions: <Widget>[
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: Text(_label(action)),
              ),
            ],
          ),
        );
        if (confirmed != true || !mounted) return;
      }
      setState(() => _executing = true);
      await session.runDockerAction(
        host,
        (HostKeyPrompt prompt) => mounted
            ? confirmHostKey(context, prompt)
            : Future<bool>.value(false),
        action,
        container,
      );
      if (messenger.mounted) {
        messenger.showSnackBar(
          SnackBar(
              content: Text('Docker ${action.name} completed: $container')),
        );
      }
    } on Object catch (e) {
      if (messenger.mounted) {
        messenger.showSnackBar(
          SnackBar(content: Text('Could not ${action.name} $container: $e')),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _pending = null;
          _executing = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final Instance instance = widget.instance;
    final Instance? host =
        dockerHostFor(instance, ref.watch(activeInstancesProvider));
    if (instance.kind == ServiceKind.dockerHost ||
        instance.dockerContainer.trim().isEmpty ||
        host == null) {
      return const SizedBox.shrink();
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        const Divider(),
        for (final DockerAction action in DockerAction.values)
          ListTile(
            leading: Icon(_icon(action)),
            title: Text(_label(action)),
            trailing: _executing && _pending == action
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : null,
            onTap: _pending == null ? () => _run(host, action) : null,
          ),
      ],
    );
  }

  static String _label(DockerAction action) => switch (action) {
        DockerAction.start => 'Start container',
        DockerAction.stop => 'Stop container',
        DockerAction.restart => 'Restart container',
        DockerAction.pause => 'Pause container',
        DockerAction.unpause => 'Unpause container',
      };

  static IconData _icon(DockerAction action) => switch (action) {
        DockerAction.start => Icons.play_arrow_rounded,
        DockerAction.stop => Icons.stop_rounded,
        DockerAction.restart => Icons.restart_alt_rounded,
        DockerAction.pause => Icons.pause_rounded,
        DockerAction.unpause => Icons.play_circle_outline_rounded,
      };
}
