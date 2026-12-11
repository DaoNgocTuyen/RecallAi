import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

class AuthSession {
  const AuthSession._(this.accessToken, this.email, this.fullName);

  factory AuthSession.fromJson(Map<String, dynamic> json) {
    final token = json['access_token'];
    final email = json['email'];
    final name = json['full_name'];
    if (token is! String || email is! String || name is! String) {
      throw const AuthFailure('auth_unavailable');
    }
    return AuthSession._(token, email, name);
  }

  final String accessToken, email, fullName;
}

class AuthFailure implements Exception {
  const AuthFailure(this.code);

  final String code;

  String get message => switch (code) {
    'invalid_credentials' => 'Email hoặc mật khẩu không đúng.',
    'email_not_confirmed' => 'Hãy xác nhận email trước khi đăng nhập.',
    'weak_password' => 'Mật khẩu chưa đáp ứng yêu cầu bảo mật.',
    'invalid_recovery_code' => 'Mã xác nhận không đúng hoặc đã hết hạn.',
    'same_password' => 'Hãy chọn mật khẩu khác với mật khẩu hiện tại.',
    'password_reset_failed' => 'Không thể đổi mật khẩu. Nếu mã đã hết hạn, hãy gửi lại yêu cầu.',
    'auth_rate_limited' => 'Bạn đã thử quá nhiều lần. Vui lòng thử lại sau.',
    'invalid_auth_input' => 'Vui lòng kiểm tra lại thông tin đã nhập.',
    'api_not_configured' => 'Chưa cấu hình địa chỉ API xác thực.',
    'auth_unavailable' => 'Chưa kết nối được dịch vụ xác thực. Vui lòng thử lại sau.',
    _ => 'Yêu cầu xác thực chưa hoàn tất. Vui lòng thử lại.',
  };
}

class AuthApi {
  const AuthApi({
    this.baseUrl = const String.fromEnvironment('RECALLAI_API_URL'),
    this.client,
  });

  final String baseUrl;
  final http.Client? client;

  Future<AuthSession> login(String email, String password) async {
    final result = await _post('login', {'email': email, 'password': password});
    return AuthSession.fromJson(result);
  }

  Future<AuthSession?> register(String name, String email, String password) async {
    final result = await _post('register', {
      'full_name': name,
      'email': email,
      'password': password,
    });
    final session = result['session'];
    return session is Map<String, dynamic> ? AuthSession.fromJson(session) : null;
  }

  Future<void> requestRecovery(String email) async {
    await _post('forgot-password', {'email': email});
  }

  Future<String> verifyRecovery(String email, String code) async {
    final result = await _post('verify-recovery', {'email': email, 'code': code});
    final token = result['recovery_token'];
    if (token is! String || token.isEmpty) {
      throw const AuthFailure('auth_unavailable');
    }
    return token;
  }

  Future<void> resetPassword(String recoveryToken, String password) async {
    await _post('reset-password', {
      'recovery_token': recoveryToken,
      'password': password,
    });
  }

  Future<Map<String, dynamic>> _post(String path, Map<String, String> body) async {
    if (baseUrl.isEmpty) throw const AuthFailure('api_not_configured');
    final uri = Uri.tryParse('${baseUrl.replaceFirst(RegExp(r'/+$'), '')}/api/v1/auth/$path');
    if (uri == null || !uri.hasAuthority || !['http', 'https'].contains(uri.scheme)) {
      throw const AuthFailure('api_not_configured');
    }

    final send = client?.post ?? http.post;
    try {
      final response = await send(
        uri,
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode(body),
      ).timeout(const Duration(seconds: 15));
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
