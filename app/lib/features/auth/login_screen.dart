import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/errors.dart';
import '../../core/l10n.dart';
import '../../core/settings_controller.dart';
import '../../data/repositories.dart';
import 'auth_widgets.dart';

class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key});
  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  final _form = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _busy = false;
  late bool _remember = ref.read(settingsProvider).rememberMe;

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    setState(() => _busy = true);
    try {
      ref.read(settingsProvider).rememberMe = _remember;
      await ref.read(authRepo).signIn(_email.text.trim(), _password.text);
      if (mounted) context.go('/home');
    } catch (e) {
      if (!mounted) return;
      if (toAppException(e).code == 'email_not_confirmed') {
        context.push('/verify-email?email=${Uri.encodeComponent(_email.text.trim())}');
      } else {
        showError(context, e);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AuthScaffold(
      title: context.tr('login'),
      children: [
        Form(
          key: _form,
          child: AutofillGroup(
            child: Column(children: [
              TextFormField(
                controller: _email,
                keyboardType: TextInputType.emailAddress,
                textInputAction: TextInputAction.next,
                autofillHints: const [AutofillHints.email],
                decoration: InputDecoration(labelText: context.tr('email'), prefixIcon: const Icon(Icons.mail_outline)),
                validator: (v) => validateEmail(context, v),
              ),
              const SizedBox(height: 14),
              PasswordField(
                controller: _password,
                label: context.tr('password'),
                action: TextInputAction.done,
                validator: (v) => (v == null || v.isEmpty) ? context.tr('err_required') : null,
              ),
            ]),
          ),
        ),
        const SizedBox(height: 6),
        Row(children: [
          Checkbox(value: _remember, onChanged: (v) => setState(() => _remember = v ?? true)),
          Expanded(child: Text(context.tr('remember_me'))),
          TextButton(onPressed: () => context.push('/forgot-password'), child: Text(context.tr('forgot_password'))),
        ]),
        const SizedBox(height: 12),
        BusyButton(busy: _busy, label: context.tr('login'), onPressed: _submit),
        const SizedBox(height: 12),
        TextButton(onPressed: () => context.pushReplacement('/register'), child: Text(context.tr('no_account'))),
      ],
    );
  }
}
