import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mochii_flutter/src/app.dart';
import 'package:mochii_flutter/src/models/camera_feed.dart';
import 'package:mochii_flutter/src/models/handler_event.dart';
import 'package:mochii_flutter/src/services/backend_repository.dart';

void main() {
  testWidgets('boots router shell', (tester) async {
    tester.view.physicalSize = const Size(1600, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(MochiiApp(repository: _FakeRepository()));
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.byType(CircularProgressIndicator), findsWidgets);
  });
}

class _FakeRepository implements BackendRepository {
  @override
  Stream<HandlerEvent> handlerEvents({
    required BackendSettings settings,
    required AuthSession session,
  }) {
    return const Stream<HandlerEvent>.empty();
  }

  @override
  Future<AuthSession> login({
    required BackendSettings settings,
    required String username,
    required String password,
  }) async {
    return const AuthSession(token: 'token', role: 'user');
  }

  @override
  Future<void> register({
    required BackendSettings settings,
    required String username,
    required String password,
  }) async {}

  @override
  Future<DashboardData> loadDashboard({
    required BackendSettings settings,
    AuthSession? session,
  }) async {
    return previewDashboard();
  }

  @override
  DashboardData previewDashboard() {
    return const DashboardData(
      cameras: <CameraFeed>[
        CameraFeed(
          displayName: 'Moonlit Atrium',
          streamSlug: 'moonlit-atrium',
          isLive: true,
          viewerCount: 42,
        ),
      ],
      liveCount: 1,
      totalViewers: 42,
      streamGoalLabel: 'Preview mode',
      previewMode: true,
    );
  }
}
