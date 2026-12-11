part of '../auth_screen.dart';

// UI and actions for this feature; navigation state is owned by the screen.
extension _AuthCredentialsFormView on _AuthScreenState {
  Widget _credentialsForm(BuildContext context, bool isRegister) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final desktop = constraints.maxWidth >= 860 && !isRegister;
        final gap = desktop ? 14.0 : 24.0;
        final branding = VStack(
          [
            Center(
              child: RecallRobot(size: desktop ? 200 : 110, authScreen: 'M03'),
            ),
            const Center(
              child: Text(
                'RecallAI',
                style: TextStyle(
                  fontSize: 18,
                  color: RecallColors.green,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            Text(
              isRegister ? 'Bắt đầu hành trình học tập' : 'Chào mừng trở lại!',
              textAlign: desktop ? TextAlign.center : TextAlign.start,
              style: Theme.of(context).textTheme.headlineLarge,
            ),
            Muted(
              isRegister
                  ? 'Tạo giao diện tài khoản học tập của bạn.'
                  : 'Đăng nhập để tiếp tục hành trình\nhọc tập của bạn.',
              textAlign: desktop ? TextAlign.center : TextAlign.start,
            ),
          ],
          gap: desktop ? 20 : 24,
          crossAxisAlignment: desktop
              ? CrossAxisAlignment.center
              : CrossAxisAlignment.start,
        );
        final credentials = VStack([
          if (isRegister)
            RecallField(
              'Họ và tên',
              hint: 'Nguyễn Minh Anh',
              onChanged: (value) => fullName = value.trim(),
              validator: (v) =>
                  v == null || v.trim().isEmpty ? 'Nhập họ và tên.' : null,
            ),
          RecallField(
            'Email',
            roomy: true,
            hint: 'Email',
            prefix: const Padding(
              padding: EdgeInsets.all(16),
              child: FigmaImage('imgIconMail', screen: 'M03', width: 20),
            ),
            onChanged: (value) => email = value.trim(),
            validator: validateEmail,
          ),
          RecallField(
            'Mật khẩu',
            roomy: true,
            hint: 'Mật khẩu',
            obscure: hidden,
            prefix: const Padding(
              padding: EdgeInsets.all(16),
              child: FigmaImage('imgIconLock', screen: 'M03', width: 20),
            ),
            trailing: IconButton(
              tooltip: hidden ? 'Hiện mật khẩu' : 'Ẩn mật khẩu',
              onPressed: () => _refresh(() => hidden = !hidden),
              icon: const FigmaImage('imgIconEye', screen: 'M03'),
            ),
            onChanged: (value) => password = value,
            validator: (value) {
              if (value == null || value.isEmpty) return 'Nhập mật khẩu.';
              if (isRegister && value.length < 6) return 'Nhập ít nhất 6 ký tự.';
              return null;
            },
          ),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(
              onPressed: submitting ? null : () => go(context, '/forgot-password'),
              child: const Text('Quên mật khẩu?'),
            ),
          ),
          if (authError case final message?)
            Text(message, style: TextStyle(color: Theme.of(context).colorScheme.error)),
          RecallButton(
            submitting ? 'Đang xử lý…' : (isRegister ? 'Đăng ký' : 'Đăng nhập'),
            fullWidth: true,
            onPressed: submitting ? null : () => _submitCredentials(isRegister),
          ),
          const Row(
            children: [
              Expanded(child: Divider()),
              Padding(
                padding: EdgeInsets.symmetric(horizontal: 24),
                child: Muted('Hoặc'),
              ),
              Expanded(child: Divider()),
            ],
          ),
          RecallButton(
            'Tiếp tục với Google',
            outlined: true,
            fullWidth: true,
            onPressed: submitting || !widget.authApi.supportsGoogleSignIn
                ? null
                : _submitGoogle,
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Muted(isRegister ? 'Đã có tài khoản?' : 'Chưa có tài khoản?'),
              TextButton(
                onPressed: submitting
                    ? null
                    : () => go(context, isRegister ? '/login' : '/register'),
                child: Text(isRegister ? 'Đăng nhập' : 'Đăng ký ngay'),
              ),
            ],
          ),
          Center(
            child: TextButton(
              onPressed: submitting ? null : () => go(context, '/student/dashboard'),
              child: const Text('Xem giao diện mẫu'),
            ),
          ),
        ], gap: gap);
        if (!desktop) {
          return Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 460),
              child: VStack([branding, credentials], gap: 24),
            ),
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(child: branding),
            SizedBox(width: (constraints.maxWidth * .08).clamp(40, 88)),
            Expanded(child: credentials),
          ],
        );
      },
    );
  }

  Future<void> _submitCredentials(bool isRegister) => submitAuth(() async {
    final session = isRegister
        ? await widget.authApi.register(fullName, email, password)
        : await widget.authApi.login(email, password);
    return () {
      password = '';
      if (session == null) {
        feedback(context, 'Hãy kiểm tra email để xác nhận tài khoản rồi đăng nhập.');
        Navigator.of(context).pushReplacementNamed('/login');
        return;
      }
      _finishSignIn(session);
    };
  });

  Future<void> _submitGoogle() => submitAuth(() async {
    final session = await widget.authApi.loginWithGoogle();
    if (session == null) return null;
    return () {
      password = '';
      _finishSignIn(session);
    };
  }, validateForm: false);
}
