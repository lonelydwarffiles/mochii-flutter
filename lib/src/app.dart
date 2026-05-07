import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'models/camera_feed.dart';
import 'models/handler_event.dart';
import 'services/backend_repository.dart';
import 'widgets/camera_stream_surface.dart';

class MochiiApp extends StatelessWidget {
  MochiiApp({super.key, BackendRepository? repository})
    : repository = repository ?? DefaultBackendRepository();

  final BackendRepository repository;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Mochii Camera Suite',
      debugShowCheckedModeBanner: false,
      themeMode: ThemeMode.dark,
      theme: _buildTheme(Brightness.light),
      darkTheme: _buildTheme(Brightness.dark),
      home: MochiiDashboard(repository: repository),
    );
  }
}

ThemeData _buildTheme(Brightness brightness) {
  final base = ThemeData(
    useMaterial3: true,
    brightness: brightness,
    colorScheme: ColorScheme.fromSeed(
      seedColor: const Color(0xFF8B5CF6),
      brightness: brightness,
    ),
  );

  final glassBorder = OutlineInputBorder(
    borderRadius: BorderRadius.circular(22),
    borderSide: BorderSide(
      color: base.colorScheme.outlineVariant.withValues(alpha: 0.3),
    ),
  );

  return base.copyWith(
    scaffoldBackgroundColor: brightness == Brightness.dark
        ? const Color(0xFF060816)
        : const Color(0xFFF7F8FC),
    textTheme: base.textTheme.apply(
      bodyColor: brightness == Brightness.dark
          ? Colors.white
          : const Color(0xFF111827),
      displayColor: brightness == Brightness.dark
          ? Colors.white
          : const Color(0xFF111827),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: base.colorScheme.surface.withValues(alpha: 0.75),
      border: glassBorder,
      enabledBorder: glassBorder,
      focusedBorder: glassBorder.copyWith(
        borderSide: BorderSide(color: base.colorScheme.primary, width: 1.4),
      ),
      contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: Colors.transparent,
      indicatorColor: base.colorScheme.primary.withValues(alpha: 0.18),
      iconTheme: WidgetStateProperty.resolveWith((states) {
        final color = states.contains(WidgetState.selected)
            ? base.colorScheme.primary
            : base.colorScheme.onSurfaceVariant;
        return IconThemeData(color: color);
      }),
      labelTextStyle: WidgetStateProperty.resolveWith((states) {
        return base.textTheme.labelMedium?.copyWith(
          color: states.contains(WidgetState.selected)
              ? base.colorScheme.primary
              : base.colorScheme.onSurfaceVariant,
          fontWeight: FontWeight.w600,
        );
      }),
    ),
  );
}

class MochiiDashboard extends StatefulWidget {
  const MochiiDashboard({super.key, required this.repository});

  final BackendRepository repository;

  @override
  State<MochiiDashboard> createState() => _MochiiDashboardState();
}

class _MochiiDashboardState extends State<MochiiDashboard> {
  late BackendSettings _settings;
  late final TextEditingController _baseUrlController;
  late final TextEditingController _streamBaseUrlController;
  late final TextEditingController _usernameController;
  late final TextEditingController _passwordController;

  DashboardData? _dashboard;
  AuthSession? _session;
  CameraFeed? _selectedCamera;
  StreamSubscription<HandlerEvent>? _handlerSubscription;
  final List<HandlerEvent> _events = <HandlerEvent>[];

  bool _loading = true;
  bool _authenticating = false;
  int _tabIndex = 0;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    final defaultBackendUrl = _resolveDefaultBackendUrl();
    final defaultStreamBaseUrl = _resolveDefaultStreamBaseUrl(
      defaultBackendUrl,
    );
    _settings = BackendSettings(
      baseUrl: defaultBackendUrl,
      streamBaseUrl: defaultStreamBaseUrl,
    );
    _baseUrlController = TextEditingController(text: defaultBackendUrl);
    _streamBaseUrlController = TextEditingController(
      text: defaultStreamBaseUrl,
    );
    _usernameController = TextEditingController();
    _passwordController = TextEditingController();
    _seedPreviewEvents();
    unawaited(_loadDashboard());
  }

  @override
  void dispose() {
    _handlerSubscription?.cancel();
    _baseUrlController.dispose();
    _streamBaseUrlController.dispose();
    _usernameController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _loadDashboard({bool showLoader = true}) async {
    if (showLoader) {
      setState(() {
        _loading = true;
      });
    }

    try {
      final data = await widget.repository.loadDashboard(
        settings: _settings,
        session: _session,
      );
      if (!mounted) {
        return;
      }
      setState(() {
        _dashboard = data;
        _errorMessage = null;
        _loading = false;
        _selectedCamera = _pickSelectedCamera(data.cameras);
      });
      if (data.previewMode ||
          _session == null ||
          !_session!.supportsHandlerFeed) {
        await _handlerSubscription?.cancel();
        _seedPreviewEvents();
      } else {
        await _listenToHandlerEvents();
      }
    } on BackendException catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _dashboard ??= widget.repository.previewDashboard();
        _selectedCamera = _pickSelectedCamera(_dashboard!.cameras);
        _loading = false;
        _errorMessage = error.message;
      });
      _seedPreviewEvents();
    } catch (_) {
      if (!mounted) {
        return;
      }
      setState(() {
        _dashboard ??= widget.repository.previewDashboard();
        _selectedCamera = _pickSelectedCamera(_dashboard!.cameras);
        _loading = false;
        _errorMessage =
            'We could not reach the backend, so a polished preview is shown instead.';
      });
      _seedPreviewEvents();
    }
  }

  Future<void> _listenToHandlerEvents() async {
    await _handlerSubscription?.cancel();
    _handlerSubscription = widget.repository
        .handlerEvents(settings: _settings, session: _session!)
        .listen(
          (event) {
            if (!mounted) {
              return;
            }
            setState(() {
              _events
                ..insert(0, event)
                ..retainWhereIndexed((index, _) => index < 12);
            });
          },
          onError: (_) {
            if (!mounted) {
              return;
            }
            setState(() {
              _events.insert(
                0,
                HandlerEvent(
                  title: 'Realtime feed paused',
                  message:
                      'The handler WebSocket disconnected. Pull to refresh to reconnect.',
                  timestamp: DateTime.now(),
                  severity: EventSeverity.warning,
                ),
              );
            });
          },
        );
  }

  void _seedPreviewEvents() {
    _events
      ..clear()
      ..addAll(<HandlerEvent>[
        HandlerEvent(
          title: 'Preview ambience ready',
          message: 'Glassmorphism cards and live-feed placeholders are active.',
          timestamp: DateTime.now().subtract(const Duration(minutes: 2)),
          severity: EventSeverity.success,
        ),
        HandlerEvent(
          title: 'Camera pipeline reference loaded',
          message:
              'Supports /api/my-cameras, /api/stream-status, /api/webrtc, and /ws/handler.',
          timestamp: DateTime.now().subtract(const Duration(minutes: 7)),
          severity: EventSeverity.info,
        ),
      ]);
  }

  CameraFeed? _pickSelectedCamera(List<CameraFeed> cameras) {
    if (cameras.isEmpty) {
      return null;
    }
    if (_selectedCamera == null) {
      return cameras.first;
    }
    return cameras.firstWhere(
      (camera) => camera.streamSlug == _selectedCamera!.streamSlug,
      orElse: () => cameras.first,
    );
  }

  Future<void> _signIn() async {
    FocusScope.of(context).unfocus();
    setState(() {
      _authenticating = true;
    });

    try {
      final session = await widget.repository.login(
        settings: _settings,
        username: _usernameController.text.trim(),
        password: _passwordController.text,
      );
      if (!mounted) {
        return;
      }
      setState(() {
        _session = session;
        _authenticating = false;
      });
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Signed in as ${session.role}.')));
      await _loadDashboard();
    } on BackendException catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _authenticating = false;
      });
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(error.message)));
    } catch (_) {
      if (!mounted) {
        return;
      }
      setState(() {
        _authenticating = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Unable to sign in right now.')),
      );
    }
  }

  Future<void> _applySettings() async {
    setState(() {
      _settings = _settings.copyWith(
        baseUrl: _baseUrlController.text.trim(),
        streamBaseUrl: _streamBaseUrlController.text.trim(),
      );
    });
    await _loadDashboard();
  }

  Future<void> _signOut() async {
    await _handlerSubscription?.cancel();
    _handlerSubscription = null;
    setState(() {
      _session = null;
      _errorMessage = null;
    });
    await _loadDashboard();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dashboard = _dashboard;

    return Scaffold(
      body: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: <Color>[
              theme.scaffoldBackgroundColor,
              theme.colorScheme.primary.withValues(alpha: 0.16),
              theme.colorScheme.secondary.withValues(alpha: 0.12),
            ],
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
          ),
        ),
        child: Stack(
          children: <Widget>[
            const Positioned(top: -140, right: -80, child: _GlowOrb(size: 260)),
            const Positioned(
              bottom: -120,
              left: -70,
              child: _GlowOrb(size: 220),
            ),
            SafeArea(
              child: Column(
                children: <Widget>[
                  _HeaderBar(
                    onRefresh: () => _loadDashboard(),
                    onOpenSettings: () => setState(() => _tabIndex = 2),
                    session: _session,
                  ),
                  Expanded(
                    child: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 380),
                      transitionBuilder: (child, animation) {
                        final curved = CurvedAnimation(
                          parent: animation,
                          curve: Curves.easeOutCubic,
                        );
                        return FadeTransition(
                          opacity: curved,
                          child: SlideTransition(
                            position: Tween<Offset>(
                              begin: const Offset(0.03, 0.02),
                              end: Offset.zero,
                            ).animate(curved),
                            child: child,
                          ),
                        );
                      },
                      child: KeyedSubtree(
                        key: ValueKey<int>(_tabIndex),
                        child: _buildSection(context, dashboard),
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(18, 0, 18, 18),
                    child: _GlassPanel(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      child: NavigationBar(
                        selectedIndex: _tabIndex,
                        onDestinationSelected: (index) =>
                            setState(() => _tabIndex = index),
                        destinations: const <NavigationDestination>[
                          NavigationDestination(
                            icon: Icon(Icons.dashboard_customize_outlined),
                            selectedIcon: Icon(Icons.dashboard_customize),
                            label: 'Dashboard',
                          ),
                          NavigationDestination(
                            icon: Icon(Icons.monitor_heart_outlined),
                            selectedIcon: Icon(Icons.monitor_heart),
                            label: 'Activity',
                          ),
                          NavigationDestination(
                            icon: Icon(Icons.tune_outlined),
                            selectedIcon: Icon(Icons.tune),
                            label: 'Settings',
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSection(BuildContext context, DashboardData? dashboard) {
    switch (_tabIndex) {
      case 0:
        return _DashboardSection(
          dashboard: dashboard,
          errorMessage: _errorMessage,
          loading: _loading,
          selectedCamera: _selectedCamera,
          settings: _settings,
          onRetry: () => _loadDashboard(),
          onSelectCamera: (camera) => setState(() => _selectedCamera = camera),
        );
      case 1:
        return _ActivitySection(
          events: _events,
          session: _session,
          previewMode: dashboard?.previewMode ?? true,
        );
      default:
        return _SettingsSection(
          authenticating: _authenticating,
          session: _session,
          onApplySettings: _applySettings,
          onSignIn: _signIn,
          onSignOut: _signOut,
          baseUrlController: _baseUrlController,
          streamBaseUrlController: _streamBaseUrlController,
          usernameController: _usernameController,
          passwordController: _passwordController,
        );
    }
  }
}

class _DashboardSection extends StatelessWidget {
  const _DashboardSection({
    required this.dashboard,
    required this.errorMessage,
    required this.loading,
    required this.selectedCamera,
    required this.settings,
    required this.onRetry,
    required this.onSelectCamera,
  });

  final DashboardData? dashboard;
  final String? errorMessage;
  final bool loading;
  final CameraFeed? selectedCamera;
  final BackendSettings settings;
  final VoidCallback onRetry;
  final ValueChanged<CameraFeed> onSelectCamera;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cameraList = dashboard?.cameras ?? const <CameraFeed>[];
    final featuredCamera =
        selectedCamera ?? (cameraList.isEmpty ? null : cameraList.first);

    return LayoutBuilder(
      builder: (context, constraints) {
        final isWide = constraints.maxWidth > 1024;
        return RefreshIndicator(
          onRefresh: () async => onRetry(),
          color: theme.colorScheme.primary,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
            children: <Widget>[
              _GlassPanel(
                padding: const EdgeInsets.all(24),
                child: Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  runSpacing: 18,
                  spacing: 18,
                  children: <Widget>[
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 600),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            'Camera command center',
                            style: theme.textTheme.displaySmall?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 12),
                          Text(
                            'A polished Flutter dashboard for Mochii live feeds, graceful backend fallbacks, and handler-grade activity telemetry.',
                            style: theme.textTheme.bodyLarge?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                              height: 1.5,
                            ),
                          ),
                          const SizedBox(height: 18),
                          Wrap(
                            spacing: 12,
                            runSpacing: 12,
                            children: <Widget>[
                              _StatChip(
                                label: 'Live now',
                                value: '${dashboard?.liveCount ?? 0}',
                                icon: Icons.wifi_tethering_rounded,
                              ),
                              _StatChip(
                                label: 'Viewers',
                                value: '${dashboard?.totalViewers ?? 0}',
                                icon: Icons.groups_rounded,
                              ),
                              _StatChip(
                                label: 'Mode',
                                value: dashboard?.previewMode == true
                                    ? 'Preview'
                                    : 'Connected',
                                icon: Icons.auto_awesome_rounded,
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 280),
                      child: _GlassPanel(
                        tint: theme.colorScheme.primary.withValues(alpha: 0.18),
                        padding: const EdgeInsets.all(20),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(
                              dashboard?.streamGoalLabel ?? 'Ready to deploy',
                              style: theme.textTheme.titleLarge?.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 10),
                            Text(
                              dashboard?.previewMode == true
                                  ? 'Point the backend URL at Camera-Site and the UI will swap from preview cards to live streams instantly.'
                                  : 'The featured stream embeds the backend player surface so Web, Android, and go2rtc formats stay aligned.',
                              style: theme.textTheme.bodyMedium?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant,
                                height: 1.5,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              if (errorMessage != null) ...<Widget>[
                const SizedBox(height: 16),
                _ErrorBanner(message: errorMessage!, onRetry: onRetry),
              ],
              const SizedBox(height: 18),
              if (loading && dashboard == null)
                const _DashboardSkeleton()
              else if (featuredCamera == null)
                const _GlassPanel(
                  padding: EdgeInsets.all(24),
                  child: Text('No cameras were returned by the backend yet.'),
                )
              else ...<Widget>[
                Flex(
                  direction: isWide ? Axis.horizontal : Axis.vertical,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Expanded(
                      flex: 5,
                      child: _GlassPanel(
                        padding: EdgeInsets.zero,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            AspectRatio(
                              aspectRatio: 16 / 9,
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(28),
                                child: Stack(
                                  children: <Widget>[
                                    Positioned.fill(
                                      child: CameraStreamSurface(
                                        streamUrl: featuredCamera.playerUrl(
                                          settings.normalizedStreamBaseUrl,
                                        ),
                                        enabled:
                                            !(dashboard?.previewMode ?? true) &&
                                            featuredCamera.isLive,
                                      ),
                                    ),
                                    Positioned(
                                      left: 20,
                                      top: 20,
                                      child: _LiveBadge(
                                        isLive: featuredCamera.isLive,
                                      ),
                                    ),
                                    Positioned(
                                      right: 20,
                                      top: 20,
                                      child: _GlassPanel(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 12,
                                          vertical: 8,
                                        ),
                                        tint: Colors.black.withValues(
                                          alpha: 0.22,
                                        ),
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: <Widget>[
                                            const Icon(
                                              Icons.groups_rounded,
                                              size: 18,
                                            ),
                                            const SizedBox(width: 6),
                                            Text(
                                              '${featuredCamera.viewerCount} viewers',
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            Padding(
                              padding: const EdgeInsets.fromLTRB(
                                22,
                                18,
                                22,
                                22,
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: <Widget>[
                                  Text(
                                    featuredCamera.displayName,
                                    style: theme.textTheme.headlineSmall
                                        ?.copyWith(fontWeight: FontWeight.w700),
                                  ),
                                  const SizedBox(height: 8),
                                  Text(
                                    'Stream slug: ${featuredCamera.streamSlug}',
                                    style: theme.textTheme.bodyMedium?.copyWith(
                                      color: theme.colorScheme.onSurfaceVariant,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    SizedBox(width: isWide ? 18 : 0, height: isWide ? 0 : 18),
                    Expanded(
                      flex: 3,
                      child: Column(
                        children: <Widget>[
                          for (final camera in cameraList)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 14),
                              child: _CameraCard(
                                camera: camera,
                                selected:
                                    featuredCamera.streamSlug ==
                                    camera.streamSlug,
                                previewMode: dashboard?.previewMode ?? true,
                                onTap: () => onSelectCamera(camera),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}

class _ActivitySection extends StatelessWidget {
  const _ActivitySection({
    required this.events,
    required this.session,
    required this.previewMode,
  });

  final List<HandlerEvent> events;
  final AuthSession? session;
  final bool previewMode;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
      children: <Widget>[
        _GlassPanel(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                'Realtime activity rail',
                style: theme.textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 10),
              Text(
                session == null
                    ? 'Sign in with a handler or admin account to attach to /ws/handler and receive device status, lock, and vitals events.'
                    : previewMode
                    ? 'Preview mode is active, so curated sample events are shown until the backend responds.'
                    : 'Live handler events are flowing from the backend WebSocket relay.',
                style: theme.textTheme.bodyLarge?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                  height: 1.5,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),
        for (final event in events)
          Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: _EventCard(event: event),
          ),
      ],
    );
  }
}

class _SettingsSection extends StatelessWidget {
  const _SettingsSection({
    required this.authenticating,
    required this.session,
    required this.onApplySettings,
    required this.onSignIn,
    required this.onSignOut,
    required this.baseUrlController,
    required this.streamBaseUrlController,
    required this.usernameController,
    required this.passwordController,
  });

  final bool authenticating;
  final AuthSession? session;
  final Future<void> Function() onApplySettings;
  final Future<void> Function() onSignIn;
  final Future<void> Function() onSignOut;
  final TextEditingController baseUrlController;
  final TextEditingController streamBaseUrlController;
  final TextEditingController usernameController;
  final TextEditingController passwordController;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
      children: <Widget>[
        _GlassPanel(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                'Connection studio',
                style: theme.textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 10),
              Text(
                'Keep backend and stream URLs separate so the app can target the FastAPI host and the go2rtc player surface independently when needed.',
                style: theme.textTheme.bodyLarge?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                  height: 1.5,
                ),
              ),
              const SizedBox(height: 24),
              TextField(
                controller: baseUrlController,
                decoration: const InputDecoration(
                  labelText: 'Backend URL',
                  prefixIcon: Icon(Icons.cloud_outlined),
                ),
              ),
              const SizedBox(height: 14),
              TextField(
                controller: streamBaseUrlController,
                decoration: const InputDecoration(
                  labelText: 'Stream player URL',
                  prefixIcon: Icon(Icons.live_tv_outlined),
                ),
              ),
              const SizedBox(height: 16),
              Wrap(
                spacing: 12,
                runSpacing: 12,
                children: <Widget>[
                  FilledButton.icon(
                    onPressed: onApplySettings,
                    icon: const Icon(Icons.sync_rounded),
                    label: const Text('Reload dashboard'),
                  ),
                  if (session != null)
                    OutlinedButton.icon(
                      onPressed: onSignOut,
                      icon: const Icon(Icons.logout_rounded),
                      label: const Text('Sign out'),
                    ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),
        _GlassPanel(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                'Handler authentication',
                style: theme.textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 14),
              TextField(
                controller: usernameController,
                decoration: const InputDecoration(
                  labelText: 'Username',
                  prefixIcon: Icon(Icons.person_outline_rounded),
                ),
              ),
              const SizedBox(height: 14),
              TextField(
                controller: passwordController,
                obscureText: true,
                decoration: const InputDecoration(
                  labelText: 'Password',
                  prefixIcon: Icon(Icons.lock_outline_rounded),
                ),
              ),
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: authenticating ? null : onSignIn,
                icon: authenticating
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.login_rounded),
                label: Text(session == null ? 'Sign in' : 'Refresh session'),
              ),
              if (session != null) ...<Widget>[
                const SizedBox(height: 16),
                Text(
                  'Active role: ${session!.role}',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.secondary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _HeaderBar extends StatelessWidget {
  const _HeaderBar({
    required this.onRefresh,
    required this.onOpenSettings,
    required this.session,
  });

  final VoidCallback onRefresh;
  final VoidCallback onOpenSettings;
  final AuthSession? session;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 18, 18, 8),
      child: Row(
        children: <Widget>[
          Expanded(
            child: _GlassPanel(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
              child: Row(
                children: <Widget>[
                  DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: <Color>[
                          theme.colorScheme.primary,
                          theme.colorScheme.secondary,
                        ],
                      ),
                      borderRadius: BorderRadius.circular(18),
                    ),
                    child: const Padding(
                      padding: EdgeInsets.all(12),
                      child: Icon(Icons.videocam_rounded, color: Colors.white),
                    ),
                  ),
                  const SizedBox(width: 14),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        'Mochii Camera Suite',
                        style: theme.textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        session == null
                            ? 'Viewer preview'
                            : 'Signed in as ${session!.role}',
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 12),
          _HeaderButton(icon: Icons.refresh_rounded, onTap: onRefresh),
          const SizedBox(width: 10),
          _HeaderButton(icon: Icons.tune_rounded, onTap: onOpenSettings),
        ],
      ),
    );
  }
}

class _HeaderButton extends StatelessWidget {
  const _HeaderButton({required this.icon, required this.onTap});

  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return _GlassPanel(
      padding: EdgeInsets.zero,
      child: IconButton(onPressed: onTap, icon: Icon(icon)),
    );
  }
}

class _GlowOrb extends StatelessWidget {
  const _GlowOrb({required this.size});

  final double size;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return IgnorePointer(
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: RadialGradient(
            colors: <Color>[
              theme.colorScheme.primary.withValues(alpha: 0.35),
              Colors.transparent,
            ],
          ),
        ),
      ),
    );
  }
}

class _GlassPanel extends StatelessWidget {
  const _GlassPanel({
    required this.child,
    this.padding = const EdgeInsets.all(18),
    this.tint,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final Color? tint;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: tint ?? theme.colorScheme.surface.withValues(alpha: 0.72),
        borderRadius: BorderRadius.circular(28),
        border: Border.all(
          color: theme.colorScheme.outlineVariant.withValues(alpha: 0.28),
        ),
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.18),
            blurRadius: 24,
            offset: const Offset(0, 18),
          ),
        ],
      ),
      child: Padding(padding: padding, child: child),
    );
  }
}

class _StatChip extends StatelessWidget {
  const _StatChip({
    required this.label,
    required this.value,
    required this.icon,
  });

  final String label;
  final String value;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return _GlassPanel(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      tint: theme.colorScheme.surface.withValues(alpha: 0.52),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(icon, color: theme.colorScheme.primary),
          const SizedBox(width: 10),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(label, style: theme.textTheme.labelMedium),
              Text(
                value,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _LiveBadge extends StatelessWidget {
  const _LiveBadge({required this.isLive});

  final bool isLive;

  @override
  Widget build(BuildContext context) {
    final color = isLive ? const Color(0xFFEF4444) : const Color(0xFF64748B);
    return _GlassPanel(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      tint: color.withValues(alpha: 0.28),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(Icons.circle, size: 10, color: color),
          const SizedBox(width: 8),
          Text(isLive ? 'LIVE' : 'STANDBY'),
        ],
      ),
    );
  }
}

class _CameraCard extends StatelessWidget {
  const _CameraCard({
    required this.camera,
    required this.selected,
    required this.previewMode,
    required this.onTap,
  });

  final CameraFeed camera;
  final bool selected;
  final bool previewMode;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AnimatedScale(
      duration: const Duration(milliseconds: 220),
      scale: selected ? 1.0 : 0.98,
      child: InkWell(
        borderRadius: BorderRadius.circular(28),
        onTap: onTap,
        child: _GlassPanel(
          tint: selected
              ? theme.colorScheme.primary.withValues(alpha: 0.2)
              : theme.colorScheme.surface.withValues(alpha: 0.72),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Expanded(
                    child: Text(
                      camera.displayName,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  _LiveBadge(isLive: camera.isLive),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                previewMode
                    ? 'Preview placeholder ready for ${camera.streamSlug}'
                    : camera.isLive
                    ? 'Tap to feature this feed on the main stage.'
                    : 'Offline now, but still available in the dashboard roster.',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: <Widget>[
                  Icon(
                    Icons.groups_rounded,
                    color: theme.colorScheme.secondary,
                  ),
                  const SizedBox(width: 8),
                  Text('${camera.viewerCount} viewers'),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _EventCard extends StatelessWidget {
  const _EventCard({required this.event});

  final HandlerEvent event;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = switch (event.severity) {
      EventSeverity.success => const Color(0xFF22C55E),
      EventSeverity.warning => const Color(0xFFF59E0B),
      EventSeverity.info => theme.colorScheme.primary,
    };

    return _GlassPanel(
      padding: const EdgeInsets.all(20),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Container(
            width: 12,
            height: 12,
            margin: const EdgeInsets.only(top: 6),
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  event.title,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  event.message,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                    height: 1.5,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Text(
            _relativeTime(event.timestamp),
            style: theme.textTheme.labelMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

class _ErrorBanner extends StatelessWidget {
  const _ErrorBanner({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return _GlassPanel(
      tint: const Color(0xFFEF4444).withValues(alpha: 0.16),
      padding: const EdgeInsets.all(18),
      child: Row(
        children: <Widget>[
          const Icon(Icons.error_outline_rounded, color: Color(0xFFFCA5A5)),
          const SizedBox(width: 12),
          Expanded(child: Text(message, style: theme.textTheme.bodyMedium)),
          const SizedBox(width: 12),
          FilledButton.tonal(onPressed: onRetry, child: const Text('Retry')),
        ],
      ),
    );
  }
}

class _DashboardSkeleton extends StatelessWidget {
  const _DashboardSkeleton();

  @override
  Widget build(BuildContext context) {
    return Column(
      children: <Widget>[
        const _ShimmerBox(height: 260),
        const SizedBox(height: 18),
        for (int index = 0; index < 3; index++) ...<Widget>[
          const _ShimmerBox(height: 118),
          const SizedBox(height: 14),
        ],
      ],
    );
  }
}

class _ShimmerBox extends StatefulWidget {
  const _ShimmerBox({required this.height});

  final double height;

  @override
  State<_ShimmerBox> createState() => _ShimmerBoxState();
}

class _ShimmerBoxState extends State<_ShimmerBox>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  )..repeat();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, child) {
        return DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(28),
            gradient: LinearGradient(
              colors: <Color>[
                theme.colorScheme.surface.withValues(alpha: 0.4),
                theme.colorScheme.surfaceContainerHighest.withValues(
                  alpha: 0.7,
                ),
                theme.colorScheme.surface.withValues(alpha: 0.4),
              ],
              stops: <double>[
                (_controller.value - 0.3).clamp(0, 1),
                _controller.value.clamp(0, 1),
                (_controller.value + 0.3).clamp(0, 1),
              ],
            ),
          ),
          child: SizedBox(height: widget.height),
        );
      },
    );
  }
}

String _relativeTime(DateTime timestamp) {
  final difference = DateTime.now().difference(timestamp);
  if (difference.inMinutes < 1) {
    return 'just now';
  }
  if (difference.inHours < 1) {
    return '${difference.inMinutes}m ago';
  }
  return '${difference.inHours}h ago';
}

String _resolveDefaultBackendUrl() {
  const definedUrl = String.fromEnvironment('BACKEND_URL');
  if (definedUrl.isNotEmpty) {
    return definedUrl;
  }
  if (kIsWeb && Uri.base.hasAuthority) {
    return Uri.base.origin;
  }
  return 'http://localhost:8000';
}

String _resolveDefaultStreamBaseUrl(String backendUrl) {
  const definedUrl = String.fromEnvironment('STREAM_BASE_URL');
  return definedUrl.isNotEmpty ? definedUrl : backendUrl;
}

extension<T> on List<T> {
  void retainWhereIndexed(bool Function(int index, T value) predicate) {
    final retained = <T>[];
    for (var index = 0; index < length; index++) {
      final value = this[index];
      if (predicate(index, value)) {
        retained.add(value);
      }
    }
    this
      ..clear()
      ..addAll(retained);
  }
}
