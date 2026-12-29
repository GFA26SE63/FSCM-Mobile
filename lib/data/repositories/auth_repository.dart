import 'package:flutter/foundation.dart' show debugPrint;
import 'package:fscm_mobile/data/models/otp_request_result.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:io' show Platform;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:fscm_mobile/core/auth/session.dart';
import 'package:fscm_mobile/core/config/device_identity.dart';
import 'package:fscm_mobile/core/auth/google_auth_service.dart';
import 'package:fscm_mobile/core/network/api_client.dart';
import 'package:fscm_mobile/core/network/api_exception.dart';
import 'package:fscm_mobile/core/storage/token_store.dart';
import 'package:fscm_mobile/data/local/local_providers.dart';
import 'package:fscm_mobile/data/remote/auth_api.dart';

enum AuthStatus { unknown, unauthenticated, authenticated }

class AuthState {
  const AuthState({required this.status, this.session, this.error});

  const AuthState.unknown() : this(status: AuthStatus.unknown);

  final AuthStatus status;
  final Session? session;

  /// Last login error (Vietnamese), shown on the login screen.
  final String? error;

  AppUser? get user => session?.user;
  bool get isAuthenticated => status == AuthStatus.authenticated;
}

final authControllerProvider = StateNotifierProvider<AuthController, AuthState>(
    (ref) => AuthController(ref));

/// Signed-in user, or null.
final currentUserProvider =
    Provider<AppUser?>((ref) => ref.watch(authControllerProvider).user);

/// Login / logout + session restore. The API client reads the bearer token
/// from [TokenStore]; a 401 anywhere logs the user out.
class AuthController extends StateNotifier<AuthState> {
  AuthController(this._ref) : super(const AuthState.unknown()) {
    _permissionTimer = Timer.periodic(const Duration(seconds: 30), (_) {
      if (state.isAuthenticated) unawaited(verifySessionOnResume());
    });
    _unauthorizedSub = _ref.read(apiClientProvider).onUnauthorized.listen((_) {
      if (state.isAuthenticated) {
        unawaited(_handleSessionExpired());
      }
    });
    _sessionRefreshedSub =
        _ref.read(apiClientProvider).onSessionRefreshed.listen((newSession) {
      if (state.isAuthenticated) {
        // Only the token changed: keep the same user object so nothing watching it reloads.
        final current = state.session!.user;
        state = AuthState(
            status: AuthStatus.authenticated,
            session: _sameUser(newSession.user, current)
                ? newSession.copyWith(user: current)
                : newSession);
        _refreshProfile();
      }
    });
  }

  final Ref _ref;
  Timer? _permissionTimer;
  StreamSubscription<void>? _unauthorizedSub;
  StreamSubscription<Session>? _sessionRefreshedSub;

  TokenStore get _tokens => _ref.read(tokenStoreProvider);

  static bool _sameUser(AppUser a, AppUser b) =>
      jsonEncode(a.toJson()) == jsonEncode(b.toJson());

  void _refreshProfile() {
    if (state.isAuthenticated) {
      unawaited(verifySessionOnResume());
    }
  }

  Future<void> _handleSessionExpired() async {
    await _tokens.clear();
    await _ref.read(appDatabaseProvider).clearCache();
    state = const AuthState(
      status: AuthStatus.unauthenticated,
      error: 'Phiên đăng nhập đã hết hạn. Vui lòng đăng nhập lại.',
    );
  }

  /// Called once from the splash screen.
  Future<void> restore() async {
    final json = await _tokens.load();
    if (json == null) {
      state = const AuthState(status: AuthStatus.unauthenticated);
      return;
    }
    final session = Session.fromJson(json);
    if (session.isExpired) {
      if (session.refreshToken.isNotEmpty && !session.isRefreshTokenExpired) {
        final refreshed = await _ref.read(apiClientProvider).tryRefreshToken();
        if (refreshed) {
          final newJson = await _tokens.load();
          if (newJson != null) {
            final refreshedSession = Session.fromJson(newJson);
            state = AuthState(
                status: AuthStatus.authenticated, session: refreshedSession);
            _refreshProfile();
            unawaited(_registerDevice());
            return;
          }
        }
      }
      await _tokens.clear();
      state = const AuthState(
        status: AuthStatus.unauthenticated,
        error: 'Phiên đăng nhập đã hết hạn. Vui lòng đăng nhập lại.',
      );
      return;
    }
    state = AuthState(status: AuthStatus.authenticated, session: session);
    _refreshProfile();
    unawaited(_registerDevice());
  }

  Future<bool> login(String phone, String password) async {
    try {
      final session = await _ref
          .read(authApiProvider)
          .login(phone: phone.trim(), password: password.trim());
      await _tokens.save(session.toJson());
      state = AuthState(status: AuthStatus.authenticated, session: session);
      _refreshProfile();
      unawaited(_registerDevice());
      return true;
    } on ApiException catch (e) {
      if (e.code == 'retailer_activation_required') rethrow;
      state = AuthState(status: AuthStatus.unauthenticated, error: e.message);
      return false;
    }
  }

  Future<bool> requiresActivation(String identifier) =>
      _ref.read(authApiProvider).requiresActivation(identifier.trim());

  Future<OtpRequestResult> requestActivationOtp(String phone) =>
      _ref.read(authApiProvider).requestOtp(phone.trim());

  Future<String> verifyActivationOtp(String phone, String code) => _ref
      .read(authApiProvider)
      .verifyOtp(phone: phone.trim(), code: code.trim());

  Future<void> requestPasswordReset(String email) =>
      _ref.read(authApiProvider).requestPasswordReset(email);

  Future<bool> completeActivation(String setupToken, String password) async {
    try {
      final session = await _ref
          .read(authApiProvider)
          .setPassword(setupToken: setupToken, password: password.trim());
      await _tokens.save(session.toJson());
      state = AuthState(status: AuthStatus.authenticated, session: session);
      _refreshProfile();
      unawaited(_registerDevice());
      return true;
    } on ApiException catch (error) {
      state =
          AuthState(status: AuthStatus.unauthenticated, error: error.message);
      return false;
    }
  }

  Future<bool> loginWithGoogle() async {
    try {
      final googleIdToken = await GoogleAuthService.instance.acquireIdToken();
      final session =
          await _ref.read(authApiProvider).exchangeGoogle(googleIdToken);
      await _tokens.save(session.toJson());
      state = AuthState(status: AuthStatus.authenticated, session: session);
      _refreshProfile();
      unawaited(_registerDevice());
      return true;
    } on ApiException catch (e) {
      state = AuthState(status: AuthStatus.unauthenticated, error: e.message);
      return false;
    } on Object catch (e) {
      debugPrint('Google sign-in failed: ${e.runtimeType}');
      state = const AuthState(
        status: AuthStatus.unauthenticated,
        error: 'Đăng nhập Google thất bại. Vui lòng thử lại.',
      );
      return false;
    }
  }

  /// Refreshes the server-side session and scope when the app resumes or a
  /// protected request receives 403.
  Future<void> verifySessionOnResume() async {
    if (!state.isAuthenticated) return;
    final expectedSession = state.session!;
    try {
      final user = await _ref.read(authApiProvider).me();
      // A late /me response must not replace a logout, another login or a
      // refreshed session. Refresh starts its own verification above.
      if (!mounted || !identical(state.session, expectedSession)) return;
      if (user.id != expectedSession.user.id) return;
      // AppUser has no ==: a fresh state every 30 s re-ran every provider watching the user, so
      // screens reloaded on their own. Only publish when the profile/grants really changed.
      if (_sameUser(user, expectedSession.user)) return;
      final updated = expectedSession.copyWith(user: user);
      state = AuthState(status: AuthStatus.authenticated, session: updated);
      await _tokens.save(updated.toJson());
    } on ApiException catch (error) {
      if (!mounted || !identical(state.session, expectedSession)) return;
      if (error.kind == ApiErrorKind.unauthorized ||
          error.kind == ApiErrorKind.forbidden) {
        await logout(callServer: false);
      }
    }
  }

  Future<bool> changePassword({
    required String currentPassword,
    required String newPassword,
    required String confirmPassword,
  }) async {
    final userId = state.user?.id;
    if (userId == null) return false;
    final api = _ref.read(authApiProvider);
    final session = await api.changePassword(
      currentPassword: currentPassword,
      newPassword: newPassword,
      confirmPassword: confirmPassword,
    );
    if (!mounted || state.user?.id != userId || session.user.id != userId) {
      try {
        await api.logout(session.refreshToken);
      } on ApiException {
        // The original session is no longer active on this device.
      }
      return false;
    }
    final current = state.user!;
    final updated = _sameUser(current, session.user)
        ? session.copyWith(user: current)
        : session;
    final saved = _tokens.save(updated.toJson());
    state = AuthState(status: AuthStatus.authenticated, session: updated);
    await saved;
    return true;
  }

  Future<void> logout({bool callServer = true}) async {
    if (callServer) {
      try {
        await _ref.read(authApiProvider).logout(_tokens.refreshToken ?? '');
      } on ApiException {
        // Logging out must work offline.
      }
    }
    await _tokens.clear();
    // Cached business data goes away; unsynced offline orders are kept.
    await _ref.read(appDatabaseProvider).clearCache();
    state = const AuthState(status: AuthStatus.unauthenticated);
  }

  Future<void> _registerDevice() async {
    try {
      final identity = _ref.read(deviceIdentityProvider);
      await _ref.read(authApiProvider).registerDevice(
            installId: identity.installId,
            platform: Platform.isIOS ? 'ios' : 'android',
          );
    } on Object {
      // Push registration is best effort.
    }
  }

  @override
  void dispose() {
    _permissionTimer?.cancel();
    unawaited(_unauthorizedSub?.cancel());
    unawaited(_sessionRefreshedSub?.cancel());
    super.dispose();
  }
}
