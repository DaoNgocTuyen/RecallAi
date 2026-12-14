import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;

enum AccountWorkspace { student, teacher }

class AuthSession {
  const AuthSession._(this.accessToken, this.email, this.fullName, this.workspace);

  factory AuthSession.fromJson(Map<String, dynamic> json) {
    final token = json['access_token'];
    final email = json['email'];
    final name = json['full_name'];
    if (token is! String || email is! String || name is! String) {
      throw const AuthFailure('auth_unavailable');
    }
    final workspace = json['workspace'];
    return AuthSession._(
      token,
      email,
      name,
      workspace == null ? null : _parseWorkspace(workspace),
    );
  }

  final String accessToken, email, fullName;
  final AccountWorkspace? workspace;

  AuthSession withWorkspace(AccountWorkspace value) =>
      AuthSession._(accessToken, email, fullName, value);
}

AccountWorkspace _parseWorkspace(Object? value) => switch (value) {
  'student' => AccountWorkspace.student,
  'teacher' => AccountWorkspace.teacher,
  _ => throw const AuthFailure('auth_unavailable'),
};

class AuthFailure implements Exception {
  const AuthFailure(this.code);

  final String code;

  String get message => switch (code) {
    'invalid_session' => 'Phiên đã hết hạn. Vui lòng đăng nhập lại.',
    'invalid_credentials' => 'Email hoặc mật khẩu không đúng.',
    'email_not_confirmed' => 'Hãy xác nhận email trước khi đăng nhập.',
    'weak_password' => 'Mật khẩu chưa đáp ứng yêu cầu bảo mật.',
    'invalid_recovery_code' => 'Mã xác nhận không đúng hoặc đã hết hạn.',
    'same_password' => 'Hãy chọn mật khẩu khác với mật khẩu hiện tại.',
    'password_reset_failed' => 'Không thể đổi mật khẩu. Nếu mã đã hết hạn, hãy gửi lại yêu cầu.',
    'auth_rate_limited' => 'Bạn đã thử quá nhiều lần. Vui lòng thử lại sau.',
    'invalid_auth_input' => 'Vui lòng kiểm tra lại thông tin đã nhập.',
    'api_not_configured' => 'Chưa cấu hình địa chỉ API xác thực.',
    'google_not_configured' => 'Đăng nhập Google chưa được cấu hình.',
    'google_not_available' => 'Đăng nhập Google cần thiết bị có Google Play services.',
    'google_no_account' => 'Hãy thêm tài khoản Google vào thiết bị rồi thử lại.',
    'google_sign_in_failed' => 'Không thể đăng nhập bằng Google. Vui lòng thử lại.',
    'auth_unavailable' => 'Chưa kết nối được dịch vụ xác thực. Vui lòng thử lại sau.',
    _ => 'Yêu cầu xác thực chưa hoàn tất. Vui lòng thử lại.',
  };
}

class AuthApi {
  const AuthApi({
    this.baseUrl = const String.fromEnvironment('RECALLAI_API_URL'),
    this.client,
  });

  static const _googleChannel = MethodChannel('vn.recallai/google_sign_in');

  final String baseUrl;
  final http.Client? client;

  bool get supportsGoogleSignIn =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  Future<AuthSession?> loginWithGoogle() async {
    if (!supportsGoogleSignIn) {
      throw const AuthFailure('google_not_available');
    }
    final config = await _request('google/config');
    final clientId = config['web_client_id'];
    if (clientId is! String || clientId.isEmpty) {
      throw const AuthFailure('google_not_configured');
    }

    final Map<String, String>? credential;
    try {
      credential = await _googleChannel.invokeMapMethod<String, String>(
        'getCredential',
        {'webClientId': clientId},
      );
    } on PlatformException catch (error) {
      throw AuthFailure(error.code);
    } on MissingPluginException {
      throw const AuthFailure('google_not_available');
    }
    if (credential == null) return null;

    final idToken = credential['idToken'];
    final nonce = credential['nonce'];
    if (idToken == null || nonce == null) {
      throw const AuthFailure('google_sign_in_failed');
    }

    final session = await _request('google', {'id_token': idToken, 'nonce': nonce});
    return AuthSession.fromJson(session);
  }

  Future<AuthSession> login(String email, String password) async {
    final result = await _request('login', {'email': email, 'password': password});
    return AuthSession.fromJson(result);
  }

  Future<AuthSession?> register(String name, String email, String password) async {
    final result = await _request('register', {
      'full_name': name,
      'email': email,
      'password': password,
    });
    final session = result['session'];
    return session is Map<String, dynamic> ? AuthSession.fromJson(session) : null;
  }

  Future<AccountWorkspace> selectWorkspace(
    AuthSession session,
    AccountWorkspace workspace,
  ) async {
    final result = await _request(
      'workspace',
      {'workspace': workspace.name},
      session.accessToken,
    );
    return _parseWorkspace(result['workspace']);
  }

  Future<void> requestRecovery(String email) async {
    await _request('forgot-password', {'email': email});
  }

  Future<String> verifyRecovery(String email, String code) async {
    final result = await _request('verify-recovery', {'email': email, 'code': code});
    final token = result['recovery_token'];
    if (token is! String || token.isEmpty) {
      throw const AuthFailure('auth_unavailable');
    }
    return token;
  }

  Future<void> resetPassword(String recoveryToken, String password) async {
    await _request('reset-password', {
      'recovery_token': recoveryToken,
      'password': password,
    });
  }

  Future<Map<String, dynamic>> _request(
    String path, [
    Map<String, String>? body,
    String? accessToken,
  ]) async {
    if (baseUrl.isEmpty) throw const AuthFailure('api_not_configured');
    final uri = Uri.tryParse('${baseUrl.replaceFirst(RegExp(r'/+$'), '')}/api/v1/auth/$path');
    if (uri == null || !uri.hasAuthority || !['http', 'https'].contains(uri.scheme)) {
      throw const AuthFailure('api_not_configured');
    }

    try {
      final request = body == null
          ? (client?.get ?? http.get)(uri)
          : (client?.post ?? http.post)(
              uri,
              headers: {
                'Content-Type': 'application/json',
                if (accessToken != null) 'Authorization': 'Bearer $accessToken',
              },
              body: jsonEncode(body),
            );
      final response = await request.timeout(const Duration(seconds: 15));
      final decoded = response.body.isEmpty ? null : jsonDecode(response.body);
      final data = decoded is Map<String, dynamic> ? decoded : <String, dynamic>{};
      if (response.statusCode >= 400) {
        final detail = data['detail'];
        throw AuthFailure(detail is String ? detail : 'auth_unavailable');
      }
      return data;
    } on FormatException {
      throw const AuthFailure('auth_unavailable');
    } on http.ClientException {
      throw const AuthFailure('auth_unavailable');
    } on TimeoutException {
      throw const AuthFailure('auth_unavailable');
    }
  }
}
