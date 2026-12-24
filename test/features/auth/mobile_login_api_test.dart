import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sign2digital/features/auth/data/mobile_login_api.dart';

class _MemoryStore implements LoginTokenStore {
  _MemoryStore([this.value]);
  String? value;
  @override
  Future<String?> read() async => value;
  @override
  Future<void> write(String token) async => value = token;
  @override
  Future<void> delete() async => value = null;
}

http.Response _ok(Map<String, dynamic> data) =>
    http.Response(jsonEncode({'data': data}), 200,
        headers: {'content-type': 'application/json'});

void main() {
  test('correct backend login only returns a verification challenge', () async {
    final store = _MemoryStore();
    final api = MobileLoginApi(
      baseUrl: Uri.parse('https://sign2digital.test'),
      store: store,
      client: MockClient((request) async {
        expect(request.url.path, '/api/v1/auth/login');
        expect(request.method, 'POST');
        expect(request.headers['Accept'] ?? request.headers['accept'], 'application/json');
        expect(request.headers.containsKey('authorization'), isFalse);
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        expect(body['email'], 'owner@example.com');
        expect(body['password'], 'password-that-is-not-logged');
        return _ok({'challenge_id': 'otp-123', 'purpose': 'login'});
      }),
    );
    final challenge = await api.beginLogin(
        ' Owner@Example.Com ', 'password-that-is-not-logged');
    expect(challenge.id, 'otp-123');
    expect(challenge.purpose, 'login');
    expect(api.isAuthenticated, isFalse);
    expect(store.value, isNull);
    api.dispose();
  });

  test('server-approved email OTP creates an encrypted remembered session',
      () async {
    final store = _MemoryStore();
    final api = MobileLoginApi(
      baseUrl: Uri.parse('https://sign2digital.test'),
      store: store,
      client: MockClient((request) async {
        expect(request.url.path, '/api/v1/auth/otp/verify');
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        expect(body['challenge_id'], 'otp-123');
        expect(body['code'], '123456');
        return _ok({'purpose': 'login', 'access_token': 'server-bearer'});
      }),
    );
    final result = await api.verifyEmailOtp(
      const LoginChallenge(id: 'otp-123', purpose: 'login'),
      '123456', rememberMe: true,
    );
    expect(result.requiresTwoFactor, isFalse);
    expect(api.isAuthenticated, isTrue);
    expect(store.value, 'server-bearer');
    api.dispose();
  });

  test('failed email OTP never authorizes an account', () async {
    final store = _MemoryStore();
    final api = MobileLoginApi(
      baseUrl: Uri.parse('https://sign2digital.test'),
      store: store,
      client: MockClient((request) async =>
          http.Response(jsonEncode({
            'message': 'The given data was invalid.',
            'errors': {'code': ['Invalid or expired code.']},
          }), 422)),
    );
    await expectLater(
      api.verifyEmailOtp(const LoginChallenge(id: 'otp', purpose: 'login'),
          '111111', rememberMe: true),
      throwsA(isA<MobileLoginException>()
          .having((e) => e.message, 'message', 'Invalid or expired code.')),
    );
    expect(api.isAuthenticated, isFalse);
    expect(store.value, isNull);
    api.dispose();
  });

  test('2FA challenge requires separate server verification', () async {
    final store = _MemoryStore();
    final ticket = List.filled(64, 'a').join();
    final api = MobileLoginApi(
      baseUrl: Uri.parse('https://sign2digital.test'),
      store: store,
      client: MockClient((request) async {
        if (request.url.path == '/api/v1/auth/otp/verify') {
          return _ok({
            'purpose': 'login',
            'requires_two_factor': true,
            'two_factor_ticket': ticket,
          });
        }
        expect(request.url.path, '/api/v1/auth/2fa/verify');
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        expect(body['ticket'], ticket);
        expect(body['code'], '123456');
        return _ok({'purpose': 'login', 'access_token': 'after-2fa'});
      }),
    );
    final step = await api.verifyEmailOtp(
      const LoginChallenge(id: 'otp', purpose: 'login'),
      '123456', rememberMe: false,
    );
    expect(step.requiresTwoFactor, isTrue);
    expect(api.isAuthenticated, isFalse);
    await api.verifyTwoFactor(step.twoFactorTicket!, '123456',
        rememberMe: false);
    expect(api.isAuthenticated, isTrue);
    expect(store.value, isNull);
    api.dispose();
  });

  test('remembered bearer requires server validation before navigating',
      () async {
    final store = _MemoryStore('previous-bearer');
    final api = MobileLoginApi(
      baseUrl: Uri.parse('https://sign2digital.test'),
      store: store,
      client: MockClient((request) async {
        expect(request.url.path, '/api/v1/me');
        expect(request.headers['authorization'], 'Bearer previous-bearer');
        return _ok({'user': {'id': 1}});
      }),
    );
    expect(await api.restore(), isTrue);
    expect(api.isAuthenticated, isTrue);
    api.dispose();
  });

  test('rejected saved bearer is erased', () async {
    final store = _MemoryStore('expired-bearer');
    final api = MobileLoginApi(
      baseUrl: Uri.parse('https://sign2digital.test'),
      store: store,
      client: MockClient((_) async => http.Response(
          jsonEncode({'message': 'Unauthenticated.'}), 401)),
    );
    expect(await api.restore(), isFalse);
    expect(store.value, isNull);
    expect(api.isAuthenticated, isFalse);
    api.dispose();
  });

  test('plaintext HTTP endpoints are refused', () {
    expect(() => MobileLoginApi(
      baseUrl: Uri.parse('http://sign2digital.test'), store: _MemoryStore(),
      client: MockClient((_) async => _ok({}))),
      throwsArgumentError);
  });
}
