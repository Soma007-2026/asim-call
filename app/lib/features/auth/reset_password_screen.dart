import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/errors.dart';
import '../../core/l10n.dart';
import '../../data/repositories.dart';
import 'auth_widgets.dart';

/// Opened from the password-reset email link (Supabase emits
/// AuthChangeEvent.passwordRecovery → router goes here), and from an
/// invitation link (invited): the invited person picks a password first.
class ResetPasswordScreen extends ConsumerStatefulWidget {
  const ResetPasswordScreen({super.key, this.invited = false});
  final bool invited;
  @override
  ConsumerState<ResetPasswordScreen> createState() => _ResetPasswordScreenState();
}

class _ResetPasswordScreenState extends ConsumerState<ResetPasswordScreen> {
  final _form = GlobalKey<FormState>();
  final _password = TextEditingController();
  final _confirm = TextEditingController();
  bool _busy = false;

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    setState(() => _busy = true);
    try {
      await ref.read(authRepo).setNewPassword(_password.text);
      if (!mounted) return;
      showInfo(context, context.tr('password_changed'));
      final router = GoRouter.of(context);
      router.go('/home');
      // Invited accounts start with a generated name: let them fix it.
      if (widget.invited) router.push('/settings/profile');
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  void dispose() {
    _password.dispose();
    _confirm.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AuthScaffold(
      title: context.tr(widget.invited ? 'invite_welcome_title' : 'set_new_password'),
      children: [
        if (widget.invited) ...[
          Text(context.tr('invite_welcome_body'), textAlign: TextAlign.center),
          const SizedBox(height: 16),
        ],
        Form(
          key: _form,
          child: Column(children: [
            PasswordField(controller: _password, label: context.tr('new_password'), validator: (v) => validatePassword(context, v)),
            const SizedBox(height: 14),
            PasswordField(
              controller: _confirm,
              label: context.tr('confirm_password'),
              action: TextInputAction.done,
              validator: (v) => v != _password.text ? context.tr('err_password_match') : null,
            ),
          ]),
        ),
        const SizedBox(height: 24),
        BusyButton(busy: _busy, label: context.tr('save'), onPressed: _submit),
      ],
    );
  }
}
