import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:recallai_frontend/design/recall_theme.dart';
import 'package:recallai_frontend/models/demo_store.dart';
import 'package:recallai_frontend/recall_app.dart';
import 'package:recallai_frontend/screens/account_workspace_screen.dart';
import 'package:recallai_frontend/services/auth_api.dart';

void main() {
  setUpAll(() async {
    await DesignAssets.load();
    await (FontLoader(
      'Inter',
    )..addFont(rootBundle.load('assets/fonts/Inter.ttf'))).load();
  });

  testWidgets('Google login works without filling the email form', (tester) async {
    const clientId = 'recallai-test.apps.googleusercontent.com';
    const channel = MethodChannel('vn.recallai/google_sign_in');
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'getCredential');
      expect(call.arguments, {'webClientId': clientId});
      return {'idToken': 'google-id-token', 'nonce': 'a' * 64};
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    final store = DemoStore();
    addTearDown(store.dispose);
    final client = MockClient((request) async {
      switch (request.url.path) {
        case '/api/v1/auth/google/config':
          expect(request.method, 'GET');
          return http.Response(jsonEncode({'web_client_id': clientId}), 200);
        case '/api/v1/auth/google':
          expect(request.method, 'POST');
          expect(jsonDecode(request.body), {
            'id_token': 'google-id-token',
            'nonce': 'a' * 64,
          });
          return http.Response(
            '{"access_token":"session-token","full_name":"Google Student","email":"student@example.com"}',
            200,
          );
        default:
          fail('Unexpected auth request: ${request.url.path}');
      }
    });
    addTearDown(client.close);

    await tester.pumpWidget(
      RecallApp(
        initialRoute: '/login',
        store: store,
        authApi: AuthApi(baseUrl: 'https://api.recallai.test', client: client),
      ),
    );

    await _tapText(tester, 'Tiếp tục với Google');
    expect(store.authSession?.email, 'student@example.com');
    expect(store.name, 'Google Student');
    expect(find.text('Học sinh / Sinh viên'), findsOneWidget);
  });

  testWidgets('saves the first role and skips selection on the next login', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final store = DemoStore();
    addTearDown(store.dispose);
    String? savedWorkspace;
    var selections = 0;
    final client = MockClient((request) async {
      switch (request.url.pathSegments.last) {
        case 'login':
          return http.Response(jsonEncode({
            'access_token': 'session-token',
            'full_name': 'Test User',
            'email': 'student@example.com',
            'workspace': savedWorkspace,
          }), 200);
        case 'workspace':
          expect(request.headers['Authorization'], 'Bearer session-token');
          expect(jsonDecode(request.body), {'workspace': 'teacher'});
          selections++;
          savedWorkspace = 'teacher';
          return http.Response('{"workspace":"teacher"}', 200);
        default:
          fail('Unexpected auth request: ${request.url.path}');
      }
    });
    addTearDown(client.close);
    await tester.pumpWidget(
      RecallApp(
        initialRoute: '/login',
        store: store,
        authApi: AuthApi(baseUrl: 'https://api.recallai.test', client: client),
      ),
    );

    Future<void> login() async {
      final fields = find.byType(TextFormField);
      await tester.enterText(fields.at(0), 'student@example.com');
      await tester.enterText(fields.at(1), 'test-password');
      await _tapText(tester, 'Đăng nhập');
    }

    await login();
    expect(find.text('Học sinh / Sinh viên'), findsOneWidget);
    await _tapText(tester, 'Giáo viên');
    await _tapText(tester, 'Tiếp tục →');
    expect(store.authSession?.workspace, AccountWorkspace.teacher);
    expect(store.teacher, isTrue);

    final accountMenu = find.byTooltip('Tài khoản');
    await tester.tap(accountMenu);
    await tester.pumpAndSettle();
    expect(find.text('Giao diện sinh viên'), findsNothing);
    await _tapText(tester, 'Đăng xuất');
    expect(store.authSession, isNull);

    await login();
    expect(store.authSession?.workspace, AccountWorkspace.teacher);
    expect(find.text('Bạn là ai\ntrong RecallAI?'), findsNothing);
    expect(selections, 1);
    store.setRole(false);
    expect(store.teacher, isTrue);
    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    navigator.pushNamed('/student/dashboard');
    await tester.pumpAndSettle();
    expect(
      ModalRoute.of(tester.element(accountMenu))?.settings.name,
      '/teacher/dashboard',
    );
  });

  testWidgets('sample documents are visible only in the demo session', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final store = DemoStore();
    addTearDown(store.dispose);
    final client = MockClient((request) async {
      expect(request.url.path, '/api/v1/auth/login');
      return http.Response(jsonEncode({
        'access_token': 'account-token',
        'full_name': 'Test User',
        'email': 'student@example.com',
        'workspace': 'student',
      }), 200);
    });
    addTearDown(client.close);
    await tester.pumpWidget(
      RecallApp(
        initialRoute: '/login',
        store: store,
        authApi: AuthApi(baseUrl: 'https://api.recallai.test', client: client),
      ),
    );

    await _tapText(tester, 'Xem giao diện mẫu');
    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    navigator.pushNamed('/student/documents');
    await tester.pumpAndSettle();
    expect(find.text('Cơ sở dữ liệu.pdf'), findsOneWidget);
    expect(store.fileSelected, isTrue);
    await tester.tap(find.byTooltip('Tài khoản'));
    await tester.pumpAndSettle();
    await _tapText(tester, 'Đăng xuất');

    final fields = find.byType(TextFormField);
    await tester.enterText(fields.first, 'student@example.com');
    await tester.enterText(fields.last, 'test-password');
    await _tapText(tester, 'Đăng nhập');
    expect(store.authSession?.workspace, AccountWorkspace.student);
    expect(store.documents, isEmpty);
    expect(store.source, isEmpty);
    expect(store.fileSelected, isFalse);

    navigator.pushNamed('/student/documents');
    await tester.pumpAndSettle();
    expect(find.text('Chưa có tài liệu'), findsOneWidget);
    expect(find.text('Cơ sở dữ liệu.pdf'), findsNothing);

    navigator.pushNamed('/student/pdf');
    await tester.pumpAndSettle();
    expect(find.text('Chưa có nguồn học liệu'), findsOneWidget);
    expect(find.text('Chọn PDF mẫu'), findsNothing);
    await _tapText(tester, 'Nhập đề từ PDF / ảnh');
    expect(find.text('Chọn PDF / ảnh'), findsOneWidget);
    expect(find.text('Thử đề mẫu có công thức, bảng và hình'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a workspace link requires sign-in or explicit demo entry', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(const RecallApp());
    await tester.pumpAndSettle();

    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    navigator.pushNamed('/student/review');
    await tester.pumpAndSettle();
    expect(find.text('Đăng nhập'), findsOneWidget);
    expect(find.text('Tháng 11, 2026'), findsNothing);

    await _tapText(tester, 'Xem giao diện mẫu');
    navigator.pushNamed('/student/review');
    await tester.pumpAndSettle();
    expect(find.text('Tháng 11, 2026'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final (role, sections) in [
    (
      'student',
      [
        'documents', 'studio', 'upload', 'processing', 'pdf', 'generator',
        'preview', 'quiz', 'results', 'explanation', 'decks', 'flashcards',
        'review', 'analytics', 'weak-topics', 'planner', 'daily', 'classes',
        'join', 'classroom', 'assignments', 'assigned-quiz', 'assigned-results',
      ],
    ),
    (
      'teacher',
      [
        'classes', 'classroom', 'generate', 'questions', 'edit', 'editor',
        'builder', 'exam-config', 'exam-success', 'exam-settings', 'assign',
        'quizzes', 'grading', 'analytics', 'recommendations',
      ],
    ),
  ]) {
    testWidgets('$role accounts never render a demo workspace route', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final store = DemoStore()
        ..examInProgress = true
        ..authSession = AuthSession.fromJson({
          'access_token': 'account-token',
          'full_name': 'Test User',
          'email': 'user@example.com',
          'workspace': role,
        });
      addTearDown(store.dispose);
      await tester.pumpWidget(
        RecallApp(initialRoute: '/$role/dashboard', store: store),
      );
      await tester.pumpAndSettle();
      expect(find.text('Xin chào, Test User'), findsOneWidget);
      expect(find.byType(AccountWorkspaceScreen), findsOneWidget);
      expect(store.examInProgress, isFalse);

      final navigator = tester.state<NavigatorState>(find.byType(Navigator));
      for (final section in sections) {
        navigator.pushReplacementNamed('/$role/$section');
        await tester.pumpAndSettle();
        expect(find.byType(AccountWorkspaceScreen), findsOneWidget, reason: section);
        expect(tester.takeException(), isNull, reason: section);
      }

      await tester.tap(find.byTooltip('Thông báo'));
      await tester.pumpAndSettle();
      expect(find.text('Chưa có thông báo.'), findsOneWidget);
      expect(find.text('24 thẻ cần ôn hôm nay'), findsNothing);
      navigator.pop();
      await tester.pumpAndSettle();

      navigator.pushReplacementNamed('/settings');
      await tester.pumpAndSettle();
      expect(find.text('user@example.com'), findsOneWidget);
      expect(find.text('Nhắc lịch ôn tập'), findsNothing);
      expect(find.text('Lưu thay đổi'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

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
