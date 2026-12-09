import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/errors.dart';
import '../../core/l10n.dart';
import '../../data/repositories.dart';
import 'auth_widgets.dart';

class ForgotPasswordScreen extends ConsumerStatefulWidget {
  const ForgotPasswordScreen({super.key});
  @override
  ConsumerState<ForgotPasswordScreen> createState() => _ForgotPasswordScreenState();
}

class _ForgotPasswordScreenState extends ConsumerState<ForgotPasswordScreen> {
  final _form = GlobalKey<FormState>();
  final _email = TextEditingController();
  bool _busy = false;
  bool _sent = false;

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    setState(() => _busy = true);
    try {
      await ref.read(authRepo).sendPasswordReset(_email.text.trim());
      setState(() => _sent = true);
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  void dispose() {
    _email.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AuthScaffold(
      title: context.tr('forgot_title'),
      children: [
        Text(context.tr(_sent ? 'reset_sent' : 'forgot_body'), textAlign: TextAlign.center, style: const TextStyle(height: 1.5)),
        const SizedBox(height: 20),
        if (!_sent) ...[
          Form(
            key: _form,
            child: TextFormField(
              controller: _email,
              keyboardType: TextInputType.emailAddress,
              decoration: InputDecoration(labelText: context.tr('email'), prefixIcon: const Icon(Icons.mail_outline)),
              validator: (v) => validateEmail(context, v),
            ),
          ),
          const SizedBox(height: 20),
          BusyButton(busy: _busy, label: context.tr('send_link'), onPressed: _submit),
        ] else
          OutlinedButton(onPressed: () => Navigator.of(context).maybePop(), child: Text(context.tr('back_to_login'))),
      ],
    );
  }
}
