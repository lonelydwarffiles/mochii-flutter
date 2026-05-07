export 'camera_stream_surface_stub.dart'
    if (dart.library.html) 'camera_stream_surface_web.dart'
    if (dart.library.io) 'camera_stream_surface_native.dart';
