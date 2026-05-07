import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import 'auth_state_manager.dart';
import 'models/camera_feed.dart';
import 'services/backend_repository.dart';
import 'widgets/camera_stream_surface.dart';

class MochiiApp extends StatelessWidget {
  MochiiApp({
    super.key,
    BackendRepository? repository,
    this.restoreSessionOnStartup = true,
  }) : repository = repository ?? DefaultBackendRepository();

  final BackendRepository repository;
  final bool restoreSessionOnStartup;

  @override
  Widget build(BuildContext context) {
    final backendUrl = _resolveDefaultBackendUrl();
    final streamBaseUrl = _resolveDefaultStreamBaseUrl(backendUrl);
    final settings = BackendSettings(
      baseUrl: backendUrl,
      streamBaseUrl: streamBaseUrl,
    );

    return MultiProvider(
      providers: [
        Provider<BackendRepository>.value(value: repository),
        Provider<BackendSettings>.value(value: settings),
        ChangeNotifierProvider<AuthStateManager>(
          create: (_) {
            final manager = AuthStateManager(
              repository: repository,
              settings: settings,
              initializeWithoutRestore: !restoreSessionOnStartup,
            );
            if (restoreSessionOnStartup) {
              manager.restoreSession();
            }
            return manager;
          },
        ),
      ],
      child: const _RouterApp(),
    );
  }
}

class _RouterApp extends StatelessWidget {
  const _RouterApp();

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthStateManager>();

    final router = GoRouter(
      refreshListenable: auth,
      initialLocation: '/loading',
      redirect: (context, state) {
        final location = state.matchedLocation;

        if (!auth.initialized && location != '/loading') {
          return '/loading';
        }

        if (auth.initialized && location == '/loading') {
          return '/dashboard';
        }

        if (location == '/login' || location == '/register') {
          if (auth.isAuthenticated) {
            return '/dashboard';
          }
          return null;
        }

        if (location == '/handler') {
          if (!auth.isAuthenticated) {
            return '/login';
          }
          if (!auth.canAccessRole(UserRole.handler)) {
            return '/unauthorized';
          }
        }

        if (location == '/admin') {
          if (!auth.isAuthenticated) {
            return '/login';
          }
          if (!auth.canAccessRole(UserRole.admin)) {
            return '/unauthorized';
          }
        }

        if (auth.isExpired && location != '/login') {
          auth.handleUnauthorized();
          return '/login';
        }

        return null;
      },
      routes: <RouteBase>[
        GoRoute(path: '/loading', builder: (_, _) => const _LoadingScreen()),
        GoRoute(path: '/login', builder: (_, _) => const _LoginScreen()),
        GoRoute(path: '/register', builder: (_, _) => const _RegisterScreen()),
        GoRoute(
          path: '/dashboard',
          builder: (_, _) => const _DashboardScreen(),
        ),
        GoRoute(path: '/handler', builder: (_, _) => const _HandlerScreen()),
        GoRoute(path: '/admin', builder: (_, _) => const _AdminScreen()),
        GoRoute(
          path: '/unauthorized',
          builder: (_, _) => const _UnauthorizedScreen(),
        ),
      ],
    );

    return MaterialApp.router(
      title: 'Mochii Camera Suite',
      debugShowCheckedModeBanner: false,
      themeMode: ThemeMode.dark,
      theme: ThemeData.dark(useMaterial3: true),
      darkTheme: ThemeData.dark(useMaterial3: true),
      routerConfig: router,
    );
  }
}

class _LoadingScreen extends StatelessWidget {
  const _LoadingScreen();

  @override
  Widget build(BuildContext context) {
    return const Scaffold(body: Center(child: CircularProgressIndicator()));
  }
}

class _LoginScreen extends StatefulWidget {
  const _LoginScreen();

  @override
  State<_LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<_LoginScreen> {
  final _usernameController = TextEditingController();
  final _passwordController = TextEditingController();
  bool _loading = false;
  String? _error;

  @override
  void dispose() {
    _usernameController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      await context.read<AuthStateManager>().signIn(
        username: _usernameController.text.trim(),
        password: _passwordController.text,
      );
      if (!mounted) {
        return;
      }
      context.go('/dashboard');
    } on BackendException catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _error = error.message;
      });
    } catch (_) {
      if (!mounted) {
        return;
      }
      setState(() {
        _error = 'Login failed. Please try again.';
      });
    } finally {
      if (mounted) {
        setState(() {
          _loading = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Sign in')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                TextField(
                  controller: _usernameController,
                  decoration: const InputDecoration(labelText: 'Username'),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _passwordController,
                  obscureText: true,
                  decoration: const InputDecoration(labelText: 'Password'),
                ),
                const SizedBox(height: 16),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: _loading ? null : _submit,
                    child: _loading
                        ? const CircularProgressIndicator()
                        : const Text('Login'),
                  ),
                ),
                TextButton(
                  onPressed: () => context.go('/register'),
                  child: const Text('Create account'),
                ),
                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      _error!,
                      style: const TextStyle(color: Colors.redAccent),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _RegisterScreen extends StatefulWidget {
  const _RegisterScreen();

  @override
  State<_RegisterScreen> createState() => _RegisterScreenState();
}

class _RegisterScreenState extends State<_RegisterScreen> {
  final _usernameController = TextEditingController();
  final _passwordController = TextEditingController();
  bool _loading = false;
  String? _error;

  @override
  void dispose() {
    _usernameController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      await context.read<AuthStateManager>().register(
        username: _usernameController.text.trim(),
        password: _passwordController.text,
      );
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Registration succeeded. Please sign in.'),
        ),
      );
      context.go('/login');
    } on BackendException catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _error = error.message;
      });
    } catch (_) {
      if (!mounted) {
        return;
      }
      setState(() {
        _error = 'Registration failed. Please try again.';
      });
    } finally {
      if (mounted) {
        setState(() {
          _loading = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Register')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                TextField(
                  controller: _usernameController,
                  decoration: const InputDecoration(labelText: 'Username'),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _passwordController,
                  obscureText: true,
                  decoration: const InputDecoration(labelText: 'Password'),
                ),
                const SizedBox(height: 16),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: _loading ? null : _submit,
                    child: _loading
                        ? const CircularProgressIndicator()
                        : const Text('Register'),
                  ),
                ),
                TextButton(
                  onPressed: () => context.go('/login'),
                  child: const Text('Back to sign in'),
                ),
                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      _error!,
                      style: const TextStyle(color: Colors.redAccent),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _UnauthorizedScreen extends StatelessWidget {
  const _UnauthorizedScreen();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Unauthorized')),
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            const Text('You are not allowed to view this route.'),
            const SizedBox(height: 12),
            FilledButton(
              onPressed: () => context.go('/dashboard'),
              child: const Text('Go to dashboard'),
            ),
          ],
        ),
      ),
    );
  }
}

class _DashboardScreen extends StatefulWidget {
  const _DashboardScreen();

  @override
  State<_DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<_DashboardScreen> {
  final _questionController = TextEditingController();
  final List<String> _droolLog = <String>[
    'Welcome to Mochii',
    'Waiting for your question',
  ];
  bool _loading = true;
  String? _error;
  DashboardData? _dashboard;

  @override
  void initState() {
    super.initState();
    _loadDashboard();
  }

  @override
  void dispose() {
    _questionController.dispose();
    super.dispose();
  }

  Future<void> _loadDashboard() async {
    final repository = context.read<BackendRepository>();
    final settings = context.read<BackendSettings>();
    final auth = context.read<AuthStateManager>();

    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final data = await repository.loadDashboard(
        settings: settings,
        session: auth.session,
      );
      if (!mounted) {
        return;
      }
      setState(() {
        _dashboard = data;
      });
    } on BackendException catch (error) {
      if (!mounted) {
        return;
      }
      if (error.message.toLowerCase().contains('session')) {
        await auth.handleUnauthorized();
      }
      setState(() {
        _dashboard = repository.previewDashboard();
        _error = error.message;
      });
    } catch (_) {
      if (!mounted) {
        return;
      }
      setState(() {
        _dashboard = repository.previewDashboard();
        _error = 'Unable to load dashboard data.';
      });
    } finally {
      if (mounted) {
        setState(() {
          _loading = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthStateManager>();
    final settings = context.watch<BackendSettings>();
    final role = auth.role;
    final cameras = _dashboard?.cameras ?? const <CameraFeed>[];

    return Scaffold(
      appBar: AppBar(
        title: Text('Dashboard (${role.value})'),
        actions: <Widget>[
          IconButton(
            onPressed: _loadDashboard,
            icon: const Icon(Icons.refresh),
          ),
          if (!auth.isAuthenticated)
            TextButton(
              onPressed: () => context.go('/login'),
              child: const Text('Login'),
            )
          else
            TextButton(
              onPressed: () async {
                await context.read<AuthStateManager>().signOut();
                if (context.mounted) {
                  context.go('/login');
                }
              },
              child: const Text('Logout'),
            ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: _loadDashboard,
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: <Widget>[
                  if (_error != null)
                    Card(
                      color: Colors.red.shade900,
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Text(_error!),
                      ),
                    ),
                  _QuestionAndStoreSection(
                    questionController: _questionController,
                    droolLog: _droolLog,
                  ),
                  if (role != UserRole.unauthenticated)
                    const SizedBox(height: 12),
                  if (role == UserRole.user ||
                      role == UserRole.paidUser ||
                      role == UserRole.handler ||
                      role == UserRole.admin)
                    _SfwStreamsSection(cameras: cameras, settings: settings),
                  if (role == UserRole.paidUser ||
                      role == UserRole.admin) ...<Widget>[
                    const SizedBox(height: 12),
                    _NsfwAndGallerySection(
                      cameras: cameras,
                      settings: settings,
                    ),
                  ],
                  if (role == UserRole.handler ||
                      role == UserRole.admin) ...<Widget>[
                    const SizedBox(height: 12),
                    const _HandlerControlsSection(),
                  ],
                  if (role == UserRole.admin) ...<Widget>[
                    const SizedBox(height: 12),
                    const _AdminManagementSection(),
                  ],
                  if (auth.canAccessRole(UserRole.handler)) ...<Widget>[
                    const SizedBox(height: 12),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: FilledButton.tonal(
                        onPressed: () => context.go('/handler'),
                        child: const Text('Open handler route'),
                      ),
                    ),
                  ],
                  if (auth.canAccessRole(UserRole.admin)) ...<Widget>[
                    const SizedBox(height: 8),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: FilledButton.tonal(
                        onPressed: () => context.go('/admin'),
                        child: const Text('Open admin route'),
                      ),
                    ),
                  ],
                ],
              ),
            ),
    );
  }
}

class _QuestionAndStoreSection extends StatefulWidget {
  const _QuestionAndStoreSection({
    required this.questionController,
    required this.droolLog,
  });

  final TextEditingController questionController;
  final List<String> droolLog;

  @override
  State<_QuestionAndStoreSection> createState() =>
      _QuestionAndStoreSectionState();
}

class _QuestionAndStoreSectionState extends State<_QuestionAndStoreSection> {
  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            const Text('Ask a question'),
            const SizedBox(height: 8),
            TextField(
              controller: widget.questionController,
              decoration: const InputDecoration(
                hintText: 'Type your question...',
              ),
            ),
            const SizedBox(height: 8),
            FilledButton(
              onPressed: () {
                final text = widget.questionController.text.trim();
                if (text.isEmpty) {
                  return;
                }
                setState(() {
                  widget.droolLog.insert(0, 'Question asked: $text');
                });
                widget.questionController.clear();
              },
              child: const Text('Submit question'),
            ),
            const SizedBox(height: 16),
            const Text('Store links'),
            const SizedBox(height: 8),
            const Wrap(
              spacing: 8,
              children: <Widget>[
                Chip(label: Text('Play Store')),
                Chip(label: Text('App Store')),
                Chip(label: Text('Web Store')),
              ],
            ),
            const SizedBox(height: 16),
            const Text('Drool log'),
            const SizedBox(height: 8),
            for (final line in widget.droolLog.take(5))
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text('• $line'),
              ),
          ],
        ),
      ),
    );
  }
}

class _SfwStreamsSection extends StatelessWidget {
  const _SfwStreamsSection({required this.cameras, required this.settings});

  final List<CameraFeed> cameras;
  final BackendSettings settings;

  @override
  Widget build(BuildContext context) {
    final list = cameras.isEmpty
        ? <CameraFeed>[
            const CameraFeed(
              displayName: 'SFW Stream',
              streamSlug: 'sfw-preview',
              isLive: false,
              viewerCount: 0,
            ),
          ]
        : cameras;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            const Text('SFW Live Streams'),
            const SizedBox(height: 10),
            for (final camera in list.take(2)) ...<Widget>[
              SizedBox(
                height: 220,
                child: CameraStreamSurface(
                  streamUrl: camera.playerUrl(settings.normalizedStreamBaseUrl),
                  enabled: camera.isLive,
                ),
              ),
              const SizedBox(height: 6),
              Text(camera.displayName),
              const SizedBox(height: 12),
            ],
          ],
        ),
      ),
    );
  }
}

class _NsfwAndGallerySection extends StatelessWidget {
  const _NsfwAndGallerySection({required this.cameras, required this.settings});

  final List<CameraFeed> cameras;
  final BackendSettings settings;

  @override
  Widget build(BuildContext context) {
    final nsfw = cameras.length > 1
        ? cameras[1]
        : const CameraFeed(
            displayName: 'NSFW Stream',
            streamSlug: 'nsfw-preview',
            isLive: false,
            viewerCount: 0,
          );

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            const Text('NSFW Stream'),
            const SizedBox(height: 8),
            SizedBox(
              height: 220,
              child: CameraStreamSurface(
                streamUrl: nsfw.playerUrl(settings.normalizedStreamBaseUrl),
                enabled: nsfw.isLive,
              ),
            ),
            const SizedBox(height: 12),
            const Text('Uploaded content gallery'),
            const SizedBox(height: 8),
            GridView.count(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              crossAxisCount: 3,
              childAspectRatio: 1.2,
              children: const <Widget>[
                Card(child: Center(child: Text('Upload 1'))),
                Card(child: Center(child: Text('Upload 2'))),
                Card(child: Center(child: Text('Upload 3'))),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _HandlerControlsSection extends StatefulWidget {
  const _HandlerControlsSection();

  @override
  State<_HandlerControlsSection> createState() =>
      _HandlerControlsSectionState();
}

class _HandlerControlsSectionState extends State<_HandlerControlsSection> {
  double power = 35;
  bool lock = false;
  bool shareWithTeamA = false;
  bool shareWithTeamB = true;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            const Text('Interactive device controls'),
            const SizedBox(height: 8),
            Text('Power: ${power.toStringAsFixed(0)}%'),
            Slider(
              value: power,
              min: 0,
              max: 100,
              onChanged: (value) => setState(() => power = value),
            ),
            SwitchListTile(
              value: lock,
              onChanged: (value) => setState(() => lock = value),
              title: const Text('Lock device state'),
            ),
            const Divider(),
            const Text('Share/unshare device access'),
            CheckboxListTile(
              value: shareWithTeamA,
              onChanged: (value) =>
                  setState(() => shareWithTeamA = value ?? false),
              title: const Text('Share with User Group A'),
            ),
            CheckboxListTile(
              value: shareWithTeamB,
              onChanged: (value) =>
                  setState(() => shareWithTeamB = value ?? false),
              title: const Text('Share with User Group B'),
            ),
          ],
        ),
      ),
    );
  }
}

class _AdminManagementSection extends StatelessWidget {
  const _AdminManagementSection();

  @override
  Widget build(BuildContext context) {
    return const Card(
      child: Padding(
        padding: EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text('Admin management tab'),
            SizedBox(height: 8),
            ListTile(
              leading: Icon(Icons.manage_accounts),
              title: Text('Manage user roles'),
              subtitle: Text('Promote/demote users and handlers.'),
            ),
            ListTile(
              leading: Icon(Icons.devices),
              title: Text('Manage devices'),
              subtitle: Text('Audit and moderate device share rules.'),
            ),
          ],
        ),
      ),
    );
  }
}

class _HandlerScreen extends StatelessWidget {
  const _HandlerScreen();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Handler Route'),
        leading: IconButton(
          onPressed: () => context.go('/dashboard'),
          icon: const Icon(Icons.arrow_back),
        ),
      ),
      body: const Padding(
        padding: EdgeInsets.all(16),
        child: _HandlerControlsSection(),
      ),
    );
  }
}

class _AdminScreen extends StatelessWidget {
  const _AdminScreen();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Admin Route'),
        leading: IconButton(
          onPressed: () => context.go('/dashboard'),
          icon: const Icon(Icons.arrow_back),
        ),
      ),
      body: const Padding(
        padding: EdgeInsets.all(16),
        child: _AdminManagementSection(),
      ),
    );
  }
}

String _resolveDefaultBackendUrl() {
  const definedUrl = String.fromEnvironment('BACKEND_URL');
  if (definedUrl.isNotEmpty) {
    return definedUrl;
  }
  return 'http://localhost:8000';
}

String _resolveDefaultStreamBaseUrl(String backendUrl) {
  const definedUrl = String.fromEnvironment('STREAM_BASE_URL');
  return definedUrl.isNotEmpty ? definedUrl : backendUrl;
}
