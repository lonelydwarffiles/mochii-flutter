import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'services/backend_repository.dart';

enum UserRole { unauthenticated, user, paidUser, handler, admin }

extension UserRoleX on UserRole {
  String get value => switch (this) {
    UserRole.unauthenticated => 'unauthenticated',
    UserRole.user => 'user',
    UserRole.paidUser => 'paid_user',
    UserRole.handler => 'handler',
    UserRole.admin => 'admin',
  };

  static UserRole fromClaim(String? role) {
    return switch (role) {
      'admin' => UserRole.admin,
      'handler' => UserRole.handler,
      'paid_user' => UserRole.paidUser,
      'viewer' => UserRole.user,
      'user' => UserRole.user,
      _ => UserRole.unauthenticated,
    };
  }
}

class AuthStateManager extends ChangeNotifier {
  AuthStateManager({
    required this.repository,
    required this.settings,
    bool initializeWithoutRestore = false,
    FlutterSecureStorage? secureStorage,
  }) : _secureStorage =
           secureStorage ??
           const FlutterSecureStorage(
             aOptions: AndroidOptions(encryptedSharedPreferences: true),
             iOptions: IOSOptions(
               accessibility: KeychainAccessibility.first_unlock,
             ),
             webOptions: WebOptions(
               dbName: 'mochii_auth',
               publicKey: 'mochii_jwt_key',
             ),
           ),
       _initialized = initializeWithoutRestore;

  final BackendRepository repository;
  final BackendSettings settings;
  final FlutterSecureStorage _secureStorage;

  String? _token;
  UserRole _role = UserRole.unauthenticated;
  DateTime? _expiresAt;
  bool _initialized;

  static const _tokenStorageKey = 'mochii.jwt';

  bool get initialized => _initialized;
  String? get token => _token;
  UserRole get role => _role;
  DateTime? get expiresAt => _expiresAt;
  bool get isAuthenticated => _token != null && !isExpired;
  bool get isExpired =>
      _expiresAt != null && DateTime.now().isAfter(_expiresAt!);

  AuthSession? get session {
    if (!isAuthenticated || _token == null) {
      return null;
    }
    return AuthSession(token: _token!, role: _role.value);
  }

  Future<void> restoreSession() async {
    try {
      final storedToken = await _secureStorage.read(key: _tokenStorageKey);
      if (storedToken != null && storedToken.isNotEmpty) {
        _applyToken(storedToken, persist: false);
      }
    } catch (_) {
      await _secureStorage.delete(key: _tokenStorageKey);
      _clearState();
    }

    if (isExpired) {
      await _secureStorage.delete(key: _tokenStorageKey);
      _clearState();
    }

    _initialized = true;
    notifyListeners();
  }

  Future<void> signIn({
    required String username,
    required String password,
  }) async {
    final auth = await repository.login(
      settings: settings,
      username: username,
      password: password,
    );

    _applyToken(auth.token, fallbackRole: auth.role);
    await _secureStorage.write(key: _tokenStorageKey, value: auth.token);
    notifyListeners();
  }

  Future<void> register({
    required String username,
    required String password,
  }) async {
    await repository.register(
      settings: settings,
      username: username,
      password: password,
    );
  }

  Future<void> signOut() async {
    await _secureStorage.delete(key: _tokenStorageKey);
    _clearState();
    notifyListeners();
  }

  Future<void> handleUnauthorized() async {
    await signOut();
  }

  bool canAccessRole(UserRole requiredRole) {
    if (requiredRole == UserRole.unauthenticated) {
      return true;
    }

    return switch (requiredRole) {
      UserRole.admin => role == UserRole.admin,
      UserRole.handler => role == UserRole.handler || role == UserRole.admin,
      UserRole.paidUser =>
        role == UserRole.paidUser ||
            role == UserRole.handler ||
            role == UserRole.admin,
      UserRole.user =>
        role == UserRole.user ||
            role == UserRole.paidUser ||
            role == UserRole.handler ||
            role == UserRole.admin,
      UserRole.unauthenticated => true,
    };
  }

  void _applyToken(String token, {String? fallbackRole, bool persist = true}) {
    _token = token;
    final claims = _decodeClaims(token);
    final roleClaim = (claims['role'] ?? claims['user_role']) as String?;
    _role = UserRoleX.fromClaim(roleClaim ?? fallbackRole);
    final exp = claims['exp'];
    if (exp is int) {
      _expiresAt = DateTime.fromMillisecondsSinceEpoch(exp * 1000);
    } else if (exp is String) {
      final parsed = int.tryParse(exp);
      _expiresAt = parsed == null
          ? null
          : DateTime.fromMillisecondsSinceEpoch(parsed * 1000);
    } else {
      _expiresAt = null;
    }

    if (isExpired) {
      _clearState();
      if (persist) {
        _secureStorage.delete(key: _tokenStorageKey);
      }
    }
  }

  Map<String, dynamic> _decodeClaims(String token) {
    final parts = token.split('.');
    if (parts.length < 2) {
      return <String, dynamic>{};
    }

    try {
      final normalized = base64Url.normalize(parts[1]);
      final decoded = utf8.decode(base64Url.decode(normalized));
      final map = jsonDecode(decoded);
      if (map is Map<String, dynamic>) {
        return map;
      }
    } catch (_) {
      return <String, dynamic>{};
    }

    return <String, dynamic>{};
  }

  void _clearState() {
    _token = null;
    _role = UserRole.unauthenticated;
    _expiresAt = null;
  }
}
