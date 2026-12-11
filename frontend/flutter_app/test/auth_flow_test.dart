import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:recallai_frontend/design/recall_theme.dart';
import 'package:recallai_frontend/models/demo_store.dart';
import 'package:recallai_frontend/recall_app.dart';
import 'package:recallai_frontend/services/auth_api.dart';

void main() {
  setUpAll(DesignAssets.load);

  testWidgets('registration without a session returns to login', (tester) async {
    final store = DemoStore();
    addTearDown(store.dispose);
    final client = MockClient((request) async {
      expect(request.url.path, '/api/v1/auth/register');
      expect(jsonDecode(request.body), {
        'full_name': 'Nguyễn Minh Anh',
        'email': 'student@example.com',
        'password': 'test-password',
      });
      return http.Response('{"session":null}', 200);
    });
    addTearDown(client.close);
    await tester.pumpWidget(
      RecallApp(
        initialRoute: '/register',
        store: store,
        authApi: AuthApi(baseUrl: 'https://api.recallai.test', client: client),
      ),
    );
    final fields = find.byType(TextFormField);
    await tester.enterText(fields.at(0), 'Nguyễn Minh Anh');
    await tester.enterText(fields.at(1), 'student@example.com');
    await tester.enterText(fields.at(2), 'test-password');
    await _tapText(tester, 'Đăng ký');
    expect(find.text('Đăng nhập'), findsOneWidget);
    expect(store.authSession, isNull);
  });

  testWidgets('recovery uses the verified token and returns to login', (tester) async {
    final paths = <String>[];
    final client = MockClient((request) async {
      final path = request.url.pathSegments.last;
      paths.add(path);
      final body = jsonDecode(request.body);
      switch (path) {
        case 'forgot-password':
          expect(body['email'], 'student@example.com');
          return http.Response('', 202);
        case 'verify-recovery':
          expect(body['code'], '123456');
          return http.Response('{"recovery_token":"test-recovery-token"}', 200);
        case 'reset-password':
          expect(body['recovery_token'], 'test-recovery-token');
          expect(body['password'], 'new-password');
          return http.Response('', 204);
        default:
          fail('Unexpected auth request: $path');
      }
    });
    addTearDown(client.close);
    await tester.pumpWidget(
      RecallApp(
        initialRoute: '/forgot-password',
        authApi: AuthApi(baseUrl: 'https://api.recallai.test', client: client),
      ),
    );
    final field = find.byType(TextFormField);
    await tester.enterText(field, 'student@example.com');
    await _tapText(tester, 'Gửi mã xác nhận');
    await tester.enterText(field, '123456');
    await _tapText(tester, 'Xác nhận mã');
    await tester.enterText(field, 'new-password');
    await _tapText(tester, 'Lưu mật khẩu mới');

    expect(paths, ['forgot-password', 'verify-recovery', 'reset-password']);
    expect(find.text('Đăng nhập'), findsOneWidget);
  });
}

Future<void> _tapText(WidgetTester tester, String label) async {
  final button = find.text(label);
  await tester.ensureVisible(button);
  await tester.tap(button);
  await tester.pumpAndSettle();
}
