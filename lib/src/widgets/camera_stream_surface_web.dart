// ignore_for_file: avoid_web_libraries_in_flutter, deprecated_member_use
import 'dart:html' as html;
import 'dart:ui_web' as ui_web;

import 'package:flutter/widgets.dart';

import 'camera_stream_surface_stub.dart';

class CameraStreamSurface extends StatelessWidget {
  const CameraStreamSurface({
    super.key,
    required this.streamUrl,
    required this.enabled,
  });

  final String streamUrl;
  final bool enabled;

  static final Set<String> _registeredViews = <String>{};

  @override
  Widget build(BuildContext context) {
    if (!enabled) {
      return const PlaceholderStream(enabled: false);
    }

    final viewType = 'camera-stream-${streamUrl.hashCode.abs()}';
    if (_registeredViews.add(viewType)) {
      ui_web.platformViewRegistry.registerViewFactory(viewType, (int _) {
        return html.IFrameElement()
          ..src = streamUrl
          ..style.border = '0'
          ..style.width = '100%'
          ..style.height = '100%'
          ..allow = 'autoplay; fullscreen; clipboard-read; clipboard-write';
      });
    }

    return HtmlElementView(viewType: viewType);
  }
}
