class CameraFeed {
  const CameraFeed({
    required this.displayName,
    required this.streamSlug,
    required this.isLive,
    required this.viewerCount,
  });

  final String displayName;
  final String streamSlug;
  final bool isLive;
  final int viewerCount;

  String playerUrl(String streamBaseUrl) {
    final trimmedBase = streamBaseUrl.trim().replaceFirst(RegExp(r'/$'), '');
    final uri = Uri.parse('$trimmedBase/stream.html').replace(
      queryParameters: <String, String>{
        'src': streamSlug,
        'mode': 'mse',
        'autoplay': '1',
        'muted': '1',
      },
    );
    return uri.toString();
  }

  CameraFeed copyWith({
    String? displayName,
    String? streamSlug,
    bool? isLive,
    int? viewerCount,
  }) {
    return CameraFeed(
      displayName: displayName ?? this.displayName,
      streamSlug: streamSlug ?? this.streamSlug,
      isLive: isLive ?? this.isLive,
      viewerCount: viewerCount ?? this.viewerCount,
    );
  }
}
