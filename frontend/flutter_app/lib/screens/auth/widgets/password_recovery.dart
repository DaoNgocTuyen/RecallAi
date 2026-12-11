part of '../auth_screen.dart';

enum _RecoveryStep { email, code, password }

extension _PasswordRecoveryView on _AuthScreenState {
  Widget _passwordRecovery(BuildContext context) {
    return VStack([
      Text(
        'Đặt lại mật khẩu',
        style: Theme.of(context).textTheme.headlineLarge,
      ),
      if (recoveryStep == _RecoveryStep.email)
        RecallField(
          'Email',
          key: const ValueKey('recovery-email'),
          hint: 'Nhập email của bạn',
          onChanged: (value) => email = value.trim(),
          validator: validateEmail,
        ),
      if (recoveryStep == _RecoveryStep.code) ...[
        const Muted('Nếu email đã đăng ký, bạn sẽ nhận được mã xác nhận.'),
        RecallField(
          'Mã xác nhận',
          key: const ValueKey('recovery-code'),
          onChanged: (value) => recoveryCode = value.trim(),
          validator: (value) => RegExp(r'^\d{6,10}$').hasMatch(value?.trim() ?? '')
              ? null
              : 'Nhập mã trong email.',
        ),
      ],
      if (recoveryStep == _RecoveryStep.password)
        RecallField(
          'Mật khẩu mới',
          key: const ValueKey('recovery-password'),
          obscure: true,
          onChanged: (value) => password = value,
          validator: (value) =>
              value == null || value.length < 6 ? 'Nhập ít nhất 6 ký tự.' : null,
        ),
      if (authError case final message?)
        Text(message, style: TextStyle(color: Theme.of(context).colorScheme.error)),
      RecallButton(
        submitting
            ? 'Đang xử lý…'
            : switch (recoveryStep) {
                _RecoveryStep.email => 'Gửi mã xác nhận',
                _RecoveryStep.code => 'Xác nhận mã',
                _RecoveryStep.password => 'Lưu mật khẩu mới',
              },
        fullWidth: true,
        onPressed: submitting ? null : () => _submitRecovery(context),
      ),
      TextButton(
        onPressed: submitting ? null : () => go(context, '/login'),
        child: const Text('Quay lại đăng nhập'),
      ),
    ], gap: 20);
  }

  Future<void> _submitRecovery(BuildContext context) => submitAuth(() async {
    switch (recoveryStep) {
      case _RecoveryStep.email:
        await widget.authApi.requestRecovery(email);
        return () => _refresh(() => recoveryStep = _RecoveryStep.code);
      case _RecoveryStep.code:
        final token = await widget.authApi.verifyRecovery(email, recoveryCode);
        // A recovery token belongs only to this form. It never becomes a login session.
        return () => _refresh(() {
          recoveryToken = token;
          recoveryStep = _RecoveryStep.password;
        });
      case _RecoveryStep.password:
        await widget.authApi.resetPassword(recoveryToken!, password);
        return () {
          recoveryToken = null;
          password = '';
          feedback(context, 'Đã đổi mật khẩu. Hãy đăng nhập lại.');
          signOut(context);
        };
    }
  });
}
