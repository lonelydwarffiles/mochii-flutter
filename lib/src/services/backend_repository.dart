import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:web_socket_channel/web_socket_channel.dart';

import '../models/camera_feed.dart';
import '../models/handler_event.dart';

class BackendSettings {
  const BackendSettings({required this.baseUrl, String? streamBaseUrl})
    : streamBaseUrl = streamBaseUrl ?? baseUrl;

  final String baseUrl;
  final String streamBaseUrl;

  String get normalizedBaseUrl =>
      baseUrl.trim().replaceFirst(RegExp(r'/$'), '');
  String get normalizedStreamBaseUrl =>
      streamBaseUrl.trim().replaceFirst(RegExp(r'/$'), '');

  BackendSettings copyWith({String? baseUrl, String? streamBaseUrl}) {
    return BackendSettings(
      baseUrl: baseUrl ?? this.baseUrl,
      streamBaseUrl: streamBaseUrl ?? this.streamBaseUrl,
    );
  }
}

class AuthSession {
  const AuthSession({required this.token, required this.role});

  final String token;
  final String role;

  bool get supportsHandlerFeed => role == 'admin' || role == 'handler';
}

class DashboardData {
  const DashboardData({
    required this.cameras,
    required this.liveCount,
    required this.totalViewers,
    required this.streamGoalLabel,
    required this.previewMode,
  });

  final List<CameraFeed> cameras;
  final int liveCount;
  final int totalViewers;
  final String? streamGoalLabel;
  final bool previewMode;
}

abstract class BackendRepository {
  Future<AuthSession> login({
    required BackendSettings settings,
    required String username,
    required String password,
  });

  Future<void> register({
    required BackendSettings settings,
    required String username,
    required String password,
  });

  Future<DashboardData> loadDashboard({
    required BackendSettings settings,
    AuthSession? session,
  });

  Stream<HandlerEvent> handlerEvents({
    required BackendSettings settings,
    required AuthSession session,
  });

  DashboardData previewDashboard();
}

class DefaultBackendRepository implements BackendRepository {
  DefaultBackendRepository({http.Client? client})
    : _client = client ?? http.Client();

  final http.Client _client;

  @override
  Future<AuthSession> login({
    required BackendSettings settings,
    required String username,
    required String password,
  }) async {
    final uri = Uri.parse('${settings.normalizedBaseUrl}/api/auth/login');
    final response = await _client.post(
      uri,
      headers: const {'Content-Type': 'application/json'},
      body: jsonEncode({'username': username, 'password': password}),
    );

    if (response.statusCode < 200 || response.statusCode >= 300) {
      final message = _extractMessage(response.body) ?? 'Unable to sign in.';
      throw BackendException(message);
    }

    final json = jsonDecode(response.body) as Map<String, dynamic>;
    final token = json['access_token'] as String?;
    if (token == null || token.isEmpty) {
      throw const BackendException(
        'The backend did not return an access token.',
      );
    }

    return AuthSession(
      token: token,
      role: (json['role'] as String?)?.trim().isNotEmpty == true
          ? json['role'] as String
          : 'viewer',
    );
  }

  @override
  Future<void> register({
    required BackendSettings settings,
    required String username,
    required String password,
  }) async {
    final uri = Uri.parse('${settings.normalizedBaseUrl}/api/auth/register');
    final response = await _client.post(
      uri,
      headers: const {'Content-Type': 'application/json'},
      body: jsonEncode({'username': username, 'password': password}),
    );

    if (response.statusCode < 200 || response.statusCode >= 300) {
      final message =
          _extractMessage(response.body) ?? 'Unable to create your account.';
      throw BackendException(message);
    }
  }

  @override
  Future<DashboardData> loadDashboard({
    required BackendSettings settings,
    AuthSession? session,
  }) async {
    final statusFuture = _client.get(
      Uri.parse('${settings.normalizedBaseUrl}/api/stream-status'),
    );
    final goalFuture = _client.get(
      Uri.parse('${settings.normalizedBaseUrl}/api/stream/goal'),
    );

    http.Response? camerasResponse;
    if (session != null) {
      camerasResponse = await _client.get(
        Uri.parse('${settings.normalizedBaseUrl}/api/my-cameras'),
        headers: {'Authorization': 'Bearer ${session.token}'},
      );
      if (camerasResponse.statusCode == 401 ||
          camerasResponse.statusCode == 403) {
        throw const BackendException(
          'Your session no longer has access to the camera list.',
        );
      }
    }

    final statusResponse = await statusFuture;
    if (statusResponse.statusCode < 200 || statusResponse.statusCode >= 300) {
      throw BackendException(
        _extractMessage(statusResponse.body) ?? 'Could not load stream status.',
      );
    }

    final statusJson = jsonDecode(statusResponse.body) as Map<String, dynamic>;
    final streamsJson =
        (statusJson['streams'] as Map?)?.cast<String, dynamic>() ??
        const <String, dynamic>{};

    final goalResponse = await goalFuture;
    String? streamGoalLabel;
    if (goalResponse.statusCode >= 200 && goalResponse.statusCode < 300) {
      final goalJson = jsonDecode(goalResponse.body) as Map<String, dynamic>;
      final enabled = goalJson['enabled'] == true;
      final goalHours = goalJson['goal_hours'];
      streamGoalLabel = enabled && goalHours != null
          ? '$goalHours hour stream goal'
          : null;
    }

    final cameras = <CameraFeed>[];
    if (camerasResponse != null &&
        camerasResponse.statusCode >= 200 &&
        camerasResponse.statusCode < 300) {
      final cameraList = jsonDecode(camerasResponse.body) as List<dynamic>;
      for (final rawItem in cameraList) {
        if (rawItem is! Map<String, dynamic>) {
          continue;
        }
        final slug = rawItem['stream_slug'] as String?;
        if (slug == null || slug.isEmpty) {
          continue;
        }
        final status = (streamsJson[slug] as Map?)?.cast<String, dynamic>();
        cameras.add(
          CameraFeed(
            displayName:
                (rawItem['display_name'] as String?) ?? _prettySlug(slug),
            streamSlug: slug,
            isLive: status?['is_live'] == true,
            viewerCount: (status?['viewer_count'] as num?)?.toInt() ?? 0,
          ),
        );
      }
    }

    if (cameras.isEmpty) {
      for (final entry in streamsJson.entries) {
        final status =
            (entry.value as Map?)?.cast<String, dynamic>() ??
            const <String, dynamic>{};
        cameras.add(
          CameraFeed(
            displayName: _prettySlug(entry.key),
            streamSlug: entry.key,
            isLive: status['is_live'] == true,
            viewerCount: (status['viewer_count'] as num?)?.toInt() ?? 0,
          ),
        );
      }
    }

    cameras.sort((a, b) {
      if (a.isLive != b.isLive) {
        return a.isLive ? -1 : 1;
      }
      return a.displayName.compareTo(b.displayName);
    });

    return DashboardData(
      cameras: cameras,
      liveCount: cameras.where((camera) => camera.isLive).length,
      totalViewers: cameras.fold<int>(
        0,
        (sum, camera) => sum + camera.viewerCount,
      ),
      streamGoalLabel: streamGoalLabel,
      previewMode: false,
    );
  }

  @override
  Stream<HandlerEvent> handlerEvents({
    required BackendSettings settings,
    required AuthSession session,
  }) async* {
    final wsUri = _buildWsUri(settings.normalizedBaseUrl, session.token);
    final channel = WebSocketChannel.connect(wsUri);

    try {
      await for (final dynamic message in channel.stream) {
        if (message is! String) {
          continue;
        }
        final decoded = jsonDecode(message) as Map<String, dynamic>;
        final event = _eventFromPayload(decoded);
        if (event != null) {
          yield event;
        }
      }
    } finally {
      await channel.sink.close();
    }
  }

  @override
  DashboardData previewDashboard() {
    const previewCameras = <CameraFeed>[
      CameraFeed(
        displayName: 'Moonlit Atrium',
        streamSlug: 'moonlit-atrium',
        isLive: true,
        viewerCount: 42,
      ),
      CameraFeed(
        displayName: 'Neon Studio',
        streamSlug: 'neon-studio',
        isLive: true,
        viewerCount: 17,
      ),
      CameraFeed(
        displayName: 'Zen Courtyard',
        streamSlug: 'zen-courtyard',
        isLive: false,
        viewerCount: 0,
      ),
    ];

    return DashboardData(
      cameras: previewCameras,
      liveCount: previewCameras.where((camera) => camera.isLive).length,
      totalViewers: previewCameras.fold<int>(
        0,
        (sum, camera) => sum + camera.viewerCount,
      ),
      streamGoalLabel: 'Preview mode',
      previewMode: true,
    );
  }

  Uri _buildWsUri(String baseUrl, String token) {
    final uri = Uri.parse(baseUrl);
    final scheme = uri.scheme == 'https' ? 'wss' : 'ws';
    return uri.replace(
      scheme: scheme,
      path: '/ws/handler',
      queryParameters: {'token': token},
    );
  }

  HandlerEvent? _eventFromPayload(Map<String, dynamic> payload) {
    final type = payload['type'] as String?;
    final now = DateTime.now();
    switch (type) {
      case 'snapshot':
        final devices = (payload['devices'] as List?)?.length ?? 0;
        return HandlerEvent(
          title: 'Realtime feed connected',
          message: '$devices devices synced into the activity rail.',
          timestamp: now,
          severity: EventSeverity.success,
        );
      case 'status_update':
        return HandlerEvent(
          title: 'Device status refreshed',
          message:
              'Device ${payload['device_id'] ?? 'unknown'} reported fresh telemetry.',
          timestamp: now,
          severity: EventSeverity.info,
        );
      case 'vitals_update':
        final alert = payload['alert_status'];
        return HandlerEvent(
          title: 'Vitals update',
          message: alert == null
              ? 'Device ${payload['device_id'] ?? 'unknown'} is tracking normally.'
              : 'Device ${payload['device_id'] ?? 'unknown'} raised $alert.',
          timestamp: now,
          severity: alert == null ? EventSeverity.info : EventSeverity.warning,
        );
      case 'lock':
        return HandlerEvent(
          title: 'Remote lock changed',
          message:
              'Device ${payload['device_id'] ?? 'unknown'} lock state is now ${payload['is_locked'] == 1 ? 'enabled' : 'disabled'}.',
          timestamp: now,
          severity: payload['is_locked'] == 1
              ? EventSeverity.warning
              : EventSeverity.success,
        );
      case 'ping':
      case null:
        return null;
      default:
        return HandlerEvent(
          title: 'Backend event',
          message: type.replaceAll('_', ' '),
          timestamp: now,
          severity: EventSeverity.info,
        );
    }
  }
}

class BackendException implements Exception {
  const BackendException(this.message);

  final String message;

  @override
  String toString() => message;
}

String _prettySlug(String slug) {
  return slug
      .split(RegExp(r'[-_]'))
      .where((part) => part.isNotEmpty)
      .map((part) => '${part[0].toUpperCase()}${part.substring(1)}')
      .join(' ');
}

String? _extractMessage(String body) {
  try {
    final decoded = jsonDecode(body);
    if (decoded is Map<String, dynamic>) {
      final detail = decoded['detail'];
      if (detail is String && detail.trim().isNotEmpty) {
        return detail;
      }
      final message = decoded['message'];
      if (message is String && message.trim().isNotEmpty) {
        return message;
      }
    }
  } catch (_) {
    return null;
  }
  return null;
}
