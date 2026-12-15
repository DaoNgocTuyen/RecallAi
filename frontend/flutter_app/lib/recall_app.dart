import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'design/recall_theme.dart';
import 'models/demo_store.dart';
import 'screens/account_workspace_screen.dart';
import 'screens/auth/auth_screen.dart';
import 'screens/student/student_screen.dart';
import 'screens/teacher/teacher_screen.dart';
import 'screens/teacher/exams/creation/exam_creation_screen.dart';
import 'screens/settings/settings_screen.dart';
import 'services/auth_api.dart';
import 'features/exam_import/exam_import_screen.dart';
import 'features/exam_import/services/exam_import_api.dart';

class RecallApp extends StatefulWidget {
  const RecallApp({
    super.key,
    this.initialRoute,
    this.store,
    this.authApi = const AuthApi(),
  });
  final String? initialRoute;
  final DemoStore? store;
  final AuthApi authApi;
  @override
  State<RecallApp> createState() => _RecallAppState();
}

class _RecallAppState extends State<RecallApp> {
  late final DemoStore store = widget.store ?? DemoStore();
  @override
  void dispose() {
    if (widget.store == null) store.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => DemoScope(
    store: store,
    child: MaterialApp(
      title: 'RecallAI — Học chủ động, nhớ lâu hơn',
      debugShowCheckedModeBanner: false,
      theme: recallTheme(),
      locale: const Locale('vi'),
      supportedLocales: const [Locale('vi'), Locale('en')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      initialRoute:
          widget.initialRoute ??
          (Uri.base.fragment.isNotEmpty ? Uri.base.fragment : '/login'),
      onGenerateRoute: (settings) {
        final path = _accountRoute(settings.name ?? '/login');
        final Widget screen;
        if (path == '/exam-import') {
          screen = ExamImportScreen(
            allowSample: store.authSession == null && _demoAllowed,
            api: ExamImportApi(
              baseUrl: widget.authApi.baseUrl,
              client: widget.authApi.client,
            ),
          );
        } else if (path == '/settings') {
          screen = const SettingsScreen();
        } else if (store.authSession case final session?
            when path.startsWith('/student/') || path.startsWith('/teacher/')) {
          screen = AccountWorkspaceScreen(
            path: path,
            session: session,
            authApi: widget.authApi,
          );
        } else if (path.startsWith('/student/')) {
          screen = StudentScreen(path: path);
        } else if (const [
          '/teacher/builder',
          '/teacher/exam-config',
          '/teacher/exam-success',
          '/teacher/exam-settings',
        ].contains(path)) {
          screen = ExamCreationScreen(path: path);
        } else if (path.startsWith('/teacher/')) {
          screen = TeacherScreen(path: path);
        } else {
          screen = AuthScreen(path: path, authApi: widget.authApi);
        }
        return MaterialPageRoute<void>(
          settings: RouteSettings(name: path, arguments: settings.arguments),
          builder: (_) => screen,
        );
      },
    ),
  );

  // An explicit initial route is also used by dedicated UI previews.
  bool get _demoAllowed => store.demoEnabled || widget.initialRoute != null;

  String _accountRoute(String path) {
    final session = store.authSession;
    if (path == '/demo' || path == '/demo/exam-import') {
      if (session == null) store.demoEnabled = true;
      if (path == '/demo/exam-import') return _accountRoute('/exam-import');
      final workspace = session?.workspace;
      if (session != null && workspace == null) return '/role';
      return '/${workspace?.name ?? 'student'}/dashboard';
    }

    final student = path.startsWith('/student/');
    final teacher = path.startsWith('/teacher/');
    if (session == null) {
      if (!_demoAllowed &&
          (student || teacher || path == '/settings' || path == '/role')) {
        return '/login';
      }
      return path;
    }
    final workspace = session.workspace;
    if (workspace == null) {
      return student || teacher || path == '/settings' || path == '/exam-import'
          ? '/role'
          : path;
    }
    if (workspace == AccountWorkspace.student &&
        const {
          '/student/pdf',
          '/student/generator',
          '/student/preview',
        }.contains(path)) {
      return '/student/studio';
    }
    if (path == '/role' ||
        (student && workspace == AccountWorkspace.teacher) ||
        (teacher && workspace == AccountWorkspace.student)) {
      return '/${workspace.name}/dashboard';
    }
    return path;
  }
}
