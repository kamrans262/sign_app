import 'dart:async';
import 'dart:convert';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;

/// The existing production backend. Override via --dart-define for other deployments.
abstract final class MobileLoginConfig {
  static final Uri baseUrl = Uri.parse(const String.fromEnvironment(
    'SIGN_API_BASE_URL',
    defaultValue: 'https://forestgreen-pigeon-673192.hostingersite.com',
  ));
}

class MobileLoginException implements Exception {
  const MobileLoginException(this.message, {this.statusCode});
  final String message;
  final int? statusCode;
  @override
  String toString() => message;
}

class LoginChallenge {
  const LoginChallenge({required this.id, required this.purpose});
  final String id;
  final String purpose;

  factory LoginChallenge.fromJson(Map<String, dynamic> data) {
    final id = data['challenge_id'];
    final purpose = data['purpose'];
    if (id is! String || id.isEmpty ||
        (purpose != 'login' && purpose != 'register')) {
      throw const MobileLoginException('Invalid sign-in challenge received.');
    }
    return LoginChallenge(id: id, purpose: purpose as String);
  }
}

class LoginVerification {
  const LoginVerification({this.twoFactorTicket});
  final String? twoFactorTicket;
  bool get requiresTwoFactor => twoFactorTicket != null;
}

abstract class LoginTokenStore {
  Future<String?> read();
  Future<void> write(String token);
  Future<void> delete();
}

class SecureLoginTokenStore implements LoginTokenStore {
  const SecureLoginTokenStore();
  static const _storage = FlutterSecureStorage();
  static const _key = 'sign2digital.mobile.auth.bearer';
  @override
  Future<String?> read() => _storage.read(key: _key);
  @override
  Future<void> write(String token) => _storage.write(key: _key, value: token);
  @override
  Future<void> delete() => _storage.delete(key: _key);
}

/// A password alone never grants access. OTP and optional 2FA are server-verified.
class MobileLoginApi {
  /// Maintains the verified session when the login route is replaced by Home.
  static final MobileLoginApi shared = MobileLoginApi();

  MobileLoginApi({Uri? baseUrl, http.Client? client, LoginTokenStore? store})
      : _base = baseUrl ?? MobileLoginConfig.baseUrl,
        _client = client ?? http.Client(),
        _ownsClient = client == null,
        _store = store ?? const SecureLoginTokenStore() {
    if (_base.scheme != 'https' || _base.host.isEmpty ||
        _base.userInfo.isNotEmpty || _base.hasQuery || _base.hasFragment) {
      throw ArgumentError('Sign2Digital authentication requires an HTTPS API host.');
    }
  }

  final Uri _base;
  final http.Client _client;
  final bool _ownsClient;
  final LoginTokenStore _store;
  String? _sessionToken;
  bool get isAuthenticated => _sessionToken?.isNotEmpty == true;
  /// For future authenticated modules; never write or log this value.
  String? get bearerToken => _sessionToken;

  Future<Map<String, dynamic>> _request(String method, String path,
      {Map<String, dynamic>? body, String? bearer}) async {
    http.Response response;
    try {
      final headers = <String, String>{
        'Accept': 'application/json',
        if (body != null) 'Content-Type': 'application/json',
        if (bearer != null) 'Authorization': 'Bearer $bearer',
      };
      response = await (method == 'GET'
          ? _client.get(_base.resolve(path), headers: headers)
          : _client.post(_base.resolve(path), headers: headers,
              body: jsonEncode(body ?? {}))).timeout(const Duration(seconds: 20));
    } on TimeoutException {
      throw const MobileLoginException('Connection timed out. Please try again.');
    } on Exception {
      throw const MobileLoginException(
          'Unable to reach Sign2Digital. Check your internet connection.');
    }

    Map<String, dynamic>? json;
    try {
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (decoded is Map<String, dynamic>) json = decoded;
    } on FormatException {
      // Proxy HTML responses cannot be accepted as authentication results.
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      String? message;
      final errors = json?['errors'];
      if (errors is Map) {
        for (final value in errors.values) {
          if (value is List && value.isNotEmpty && value.first is String) {
            message = value.first as String;
            break;
          }
        }
      }
      if (message == null && json?['message'] is String) {
        message = json!['message'] as String;
      }
      if (message == null || message.trim().isEmpty) {
        message = 'Sign-in failed (HTTP ${response.statusCode}).';
      }
      throw MobileLoginException(message, statusCode: response.statusCode);
    }
    final data = json?['data'];
    if (data is! Map<String, dynamic>) {
      throw const MobileLoginException('Invalid response from Sign2Digital.');
    }
    return data;
  }

  /// Trust a saved bearer only after /me confirms it is still valid.
  Future<bool> restore() async {
    String? token;
    try {
      token = await _store.read();
    } catch (_) {
      return false;
    }
    if (token == null || token.isEmpty) return false;
    try {
      await _request('GET', '/api/v1/me', bearer: token);
      _sessionToken = token;
      return true;
    } on MobileLoginException catch (error) {
      if (error.statusCode == 401 || error.statusCode == 403) {
        try {
          await _store.delete();
        } catch (_) {
          // Do not disclose stored credentials or keychain failures.
        }
      }
      return false;
    }
  }

  Future<LoginChallenge> beginLogin(String email, String password) async {
    _sessionToken = null;
    // Never restore credentials from a different account after switching.
    try {
      await _store.delete();
    } catch (_) {
      // There is no unencrypted fallback.
    }
    final data = await _request('POST', '/api/v1/auth/login', body: {
      'email': email.trim().toLowerCase(),
      'password': password,
    });
    return LoginChallenge.fromJson(data);
  }

  Future<LoginChallenge> resend(LoginChallenge challenge) async {
    final data = await _request('POST', '/api/v1/auth/otp/resend',
        body: {'challenge_id': challenge.id});
    final next = LoginChallenge.fromJson(data);
    if (next.purpose != challenge.purpose) {
      throw const MobileLoginException('Unexpected verification challenge.');
    }
    return next;
  }

  Future<LoginVerification> verifyEmailOtp(LoginChallenge challenge, String code,
      {required bool rememberMe}) async {
    final data = await _request('POST', '/api/v1/auth/otp/verify', body: {
      'challenge_id': challenge.id,
      'code': code,
      'device_name': 'Sign2Digital Flutter',
    });
    if (data['purpose'] != challenge.purpose) {
      throw const MobileLoginException('Verification response does not match.');
    }
    if (data['requires_two_factor'] == true) {
      final ticket = data['two_factor_ticket'];
      if (ticket is! String || !RegExp(r'^[a-f0-9]{64}$').hasMatch(ticket)) {
        throw const MobileLoginException('Invalid authenticator challenge.');
      }
      return LoginVerification(twoFactorTicket: ticket);
    }
    await _acceptToken(data['access_token'], rememberMe: rememberMe);
    return const LoginVerification();
  }

  Future<void> verifyTwoFactor(String ticket, String code,
      {required bool rememberMe}) async {
    final data = await _request('POST', '/api/v1/auth/2fa/verify',
        body: {'ticket': ticket, 'code': code.trim()});
    if (data['purpose'] != 'login') {
      throw const MobileLoginException('Unexpected authenticator response.');
    }
    await _acceptToken(data['access_token'], rememberMe: rememberMe);
  }

  Future<void> _acceptToken(Object? raw, {required bool rememberMe}) async {
    if (raw is! String || raw.isEmpty) {
      throw const MobileLoginException('Missing authentication token.');
    }
    try {
      await _store.delete();
    } catch (_) {
      // Never store bearer tokens in unencrypted preferences.
    }
    _sessionToken = raw;
    if (rememberMe) {
      try {
        await _store.write(raw);
      } catch (_) {
        // Valid in-memory session remains available for this app launch.
      }
    }
  }

  void dispose() {
    if (_ownsClient) _client.close();
  }
}
