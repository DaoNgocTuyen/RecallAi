import 'package:flutter/material.dart';
import 'package:recallai_frontend/design/recall_theme.dart';
import 'package:recallai_frontend/models/demo_store.dart';
import 'package:recallai_frontend/services/auth_api.dart';
import 'package:recallai_frontend/widgets/recall_widgets.dart';

part 'splash/splash_page.dart';
part 'onboarding/onboarding_page.dart';
part 'login/login_page.dart';
part 'register/register_page.dart';
part 'role_selection/role_selection_page.dart';
part 'role_selection/widgets/role_card.dart';
part 'widgets/credentials_form.dart';
part 'widgets/password_recovery.dart';

class AuthScreen extends StatefulWidget {
  const AuthScreen({super.key, required this.path, required this.authApi});
  final String path;
  final AuthApi authApi;
  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<AuthScreen> {
  final formKey = GlobalKey<FormState>();
  bool hidden = true, teacher = false;
  int step = 0;
  bool submitting = false;
  String fullName = '', email = '', password = '', recoveryCode = '';
  String? recoveryToken, authError;
  _RecoveryStep recoveryStep = _RecoveryStep.email;
  @override
  Widget build(BuildContext context) {
    final isSplash = widget.path == '/splash',
        isOnboard = widget.path == '/onboarding',
        isRole = widget.path == '/role',
        isRegister = widget.path == '/register';
    final width = MediaQuery.sizeOf(context).width;
    final responsiveAuth = isRole || isRegister || widget.path == '/login';
    return Scaffold(
      body: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              RecallColors.mint,
              RecallColors.background,
              RecallColors.cyan,
            ],
          ),
        ),
        child: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: responsiveAuth
                    ? (isRole ? 920 : 1120)
                    : (width < 600 ? double.infinity : 460),
              ),
              child: SingleChildScrollView(
                padding: EdgeInsets.symmetric(
                  horizontal: responsiveAuth ? (width * .035).clamp(24, 48) : 24,
                  vertical: responsiveAuth ? 24 : 32,
                ),
                child: Form(
                  key: formKey,
                  child: VStack([
                    if (isSplash) ...[
                      _splashPage(context),
                    ] else if (isOnboard) ...[
                      _onboardingPage(context),
                    ] else if (isRole) ...[
                      _roleLayout(context),
                    ] else if (widget.path == '/forgot-password') ...[
                      _passwordRecovery(context),
                    ] else ...[
                      isRegister ? _registerPage(context) : _loginPage(context),
                    ],
                  ], gap: 24),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _refresh(VoidCallback update) => setState(update);

  String? validateEmail(String? value) =>
      value == null || !value.trim().contains('@') ? 'Nhập email hợp lệ.' : null;

  void _finishSignIn(AuthSession session) {
    final store = DemoScope.of(context);
    store.authSession = session;
    store.demoEnabled = false;
    final workspace = session.workspace;
    store.update();
    Navigator.of(context).pushNamedAndRemoveUntil(
      workspace == null ? '/role' : '/${workspace.name}/dashboard',
      (_) => false,
    );
  }

  Future<void> _saveWorkspace() async {
    final store = DemoScope.of(context);
    final session = store.authSession;
    if (session == null) {
      store.setRole(teacher);
      go(context, teacher ? '/teacher/dashboard' : '/student/dashboard');
      return;
    }
    await submitAuth(() async {
      final selected = await widget.authApi.selectWorkspace(
        session,
        teacher ? AccountWorkspace.teacher : AccountWorkspace.student,
      );
      return () => _finishSignIn(session.withWorkspace(selected));
    }, validateForm: false);
  }

  Future<void> submitAuth(
    Future<VoidCallback?> Function() request, {
    bool validateForm = true,
  }) async {
    if (submitting || (validateForm && !formKey.currentState!.validate())) return;
    setState(() {
      submitting = true;
      authError = null;
    });
    try {
      final onSuccess = await request();
      if (mounted) onSuccess?.call();
    } on AuthFailure catch (error) {
      if (mounted) setState(() => authError = error.message);
    } finally {
      if (mounted) setState(() => submitting = false);
    }
  }
}
