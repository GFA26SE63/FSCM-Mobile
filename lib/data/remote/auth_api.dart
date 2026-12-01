import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:fscm_mobile/data/models/otp_request_result.dart';

import 'package:fscm_mobile/core/auth/session.dart';
import 'package:fscm_mobile/core/network/api_client.dart';
import 'package:fscm_mobile/core/network/endpoints.dart';
import 'package:fscm_mobile/data/models/json_utils.dart';

final authApiProvider =
    Provider<AuthApi>((ref) => AuthApi(ref.watch(apiClientProvider)));

/// Mobile auth facade in front of FSCM identity + `GET /me`,
/// `POST /devices` (push registration).
class AuthApi {
  AuthApi(this._client);

  final ApiClient _client;

  Future<bool> requiresActivation(String identifier) async {
    final data = await _client.post(Endpoints.authLoginLookup,
        body: <String, dynamic>{'identifier': identifier});
    return asMap(data)['requiresActivation'] == true;
  }

  /// Phone + password. Accounts are created by Admin; first login uses OTP
  /// (see [requestOtp] / [verifyOtp] / [setPassword]).
  Future<Session> login(
      {required String phone, required String password}) async {
    final data = await _client.post(
      Endpoints.authLogin,
      body: <String, dynamic>{'identifier': phone, 'password': password.trim()},
    );
    return Session.fromJson(asMap(data));
  }

  Future<Session> exchangeGoogle(String googleIdToken) async {
    final data = await _client.post(
      Endpoints.authGoogleExchange,
      headers: <String, String>{
        'Authorization': 'Bearer $googleIdToken',
      },
    );
    return Session.fromJson(asMap(data));
  }

  Future<OtpRequestResult> requestOtp(String phone) async {
    final data = await _client.post(Endpoints.authOtpRequest,
        body: <String, dynamic>{'identifier': phone});
    return OtpRequestResult.fromJson(asMap(data));
  }

  /// Returns a short-lived setup token used by [setPassword].
  Future<String> verifyOtp(
      {required String phone, required String code}) async {
    final data = await _client.post(
      Endpoints.authOtpVerify,
      body: <String, dynamic>{'identifier': phone, 'code': code},
    );
    return asStr(asMap(data)['setupToken']);
  }

  Future<Session> setPassword(
      {required String setupToken, required String password}) async {
    final data = await _client.post(
      Endpoints.authSetPassword,
      body: <String, dynamic>{
        'setupToken': setupToken,
        'password': password.trim()
      },
    );
    return Session.fromJson(asMap(data));
  }

<<<<<<< HEAD
  /// Emails a one-time link to the shared Web reset-password page. The server
  /// answers the same way whether or not the email belongs to an account.
  Future<void> requestPasswordReset(String email) async {
    await _client.post(Endpoints.authPasswordResetRequest,
        body: <String, dynamic>{'email': email.trim()});
=======
  Future<void> verifyCurrentPassword(String currentPassword) async {
    await _client.post(Endpoints.authPasswordChangeVerify,
        body: <String, dynamic>{'currentPassword': currentPassword});
  }

  Future<Session> changePassword({
    required String currentPassword,
    required String newPassword,
    required String confirmPassword,
  }) async {
    final data = await _client
        .post(Endpoints.authPasswordChange, body: <String, dynamic>{
      'currentPassword': currentPassword,
      'newPassword': newPassword,
      'confirmPassword': confirmPassword,
    });
    return Session.fromJson(asMap(data));
>>>>>>> c79b05622b0010557a6d8e81d03a03e1064b203d
  }

  Future<AppUser> me() async {
    final data = await _client.get(Endpoints.me);
    return AppUser.fromJson(asMap(data));
  }

  Future<void> registerDevice({
    required String installId,
    required String platform,
    String? pushToken,
  }) async {
    await _client.post(
      Endpoints.devices,
      body: <String, dynamic>{
        'installId': installId,
        'platform': platform,
        'pushToken': pushToken,
      },
    );
  }

  Future<void> logout(String refreshToken) async {
    await _client.post(Endpoints.authLogout,
        body: <String, dynamic>{'refreshToken': refreshToken});
  }

  Future<Session> refresh(String refreshToken) async {
    final data = await _client.post(
      Endpoints.authRefresh,
      body: <String, dynamic>{'refreshToken': refreshToken},
    );
    return Session.fromJson(asMap(data));
  }
}
