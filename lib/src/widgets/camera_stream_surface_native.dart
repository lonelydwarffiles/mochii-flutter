import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';

import 'camera_stream_surface_stub.dart';

class CameraStreamSurface extends StatefulWidget {
  const CameraStreamSurface({
    super.key,
    required this.streamUrl,
    required this.enabled,
  });

  final String streamUrl;
  final bool enabled;

  @override
  State<CameraStreamSurface> createState() => _CameraStreamSurfaceState();
}

class _CameraStreamSurfaceState extends State<CameraStreamSurface> {
  WebViewController? _controller;

  bool get _supportsWebView =>
      defaultTargetPlatform == TargetPlatform.android &&
      WebViewPlatform.instance != null;

  @override
  void initState() {
    super.initState();
    if (_supportsWebView) {
      _controller = WebViewController()
        ..setJavaScriptMode(JavaScriptMode.unrestricted)
        ..setBackgroundColor(Colors.transparent);
      _loadIfNeeded();
    }
  }

  @override
  void didUpdateWidget(covariant CameraStreamSurface oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_supportsWebView && _controller == null) {
      _controller = WebViewController()
        ..setJavaScriptMode(JavaScriptMode.unrestricted)
        ..setBackgroundColor(Colors.transparent);
    }
    if (widget.streamUrl != oldWidget.streamUrl ||
        widget.enabled != oldWidget.enabled) {
      _loadIfNeeded();
    }
  }

  Future<void> _loadIfNeeded() async {
    if (!_supportsWebView || !widget.enabled || _controller == null) {
      return;
    }
    await _controller!.loadRequest(Uri.parse(widget.streamUrl));
  }

  @override
  Widget build(BuildContext context) {
    if (!_supportsWebView) {
      return PlaceholderStream(enabled: widget.enabled);
    }
    if (!widget.enabled) {
      return const PlaceholderStream(enabled: false);
    }
    return WebViewWidget(controller: _controller!);
  }
}
