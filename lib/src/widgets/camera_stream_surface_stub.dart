import 'package:flutter/material.dart';

class CameraStreamSurface extends StatelessWidget {
  const CameraStreamSurface({
    super.key,
    required this.streamUrl,
    required this.enabled,
  });

  final String streamUrl;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    return _PlaceholderStream(enabled: enabled);
  }
}

class PlaceholderStream extends StatelessWidget {
  const PlaceholderStream({super.key, required this.enabled});

  final bool enabled;

  @override
  Widget build(BuildContext context) {
    return _PlaceholderStream(enabled: enabled);
  }
}

class _PlaceholderStream extends StatelessWidget {
  const _PlaceholderStream({required this.enabled});

  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: enabled
              ? <Color>[
                  theme.colorScheme.primary.withValues(alpha: 0.25),
                  theme.colorScheme.secondary.withValues(alpha: 0.15),
                ]
              : <Color>[
                  theme.colorScheme.surfaceContainerHighest.withValues(
                    alpha: 0.8,
                  ),
                  theme.colorScheme.surface.withValues(alpha: 0.5),
                ],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
      ),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(
              enabled ? Icons.live_tv_rounded : Icons.visibility_rounded,
              color: theme.colorScheme.onSurface,
              size: 42,
            ),
            const SizedBox(height: 12),
            Text(
              enabled ? 'Opening your live camera surface…' : 'Preview mode',
              style: theme.textTheme.titleMedium,
            ),
          ],
        ),
      ),
    );
  }
}
