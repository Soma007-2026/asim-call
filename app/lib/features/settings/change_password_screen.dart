import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/errors.dart';
import '../../core/l10n.dart';
import '../../data/repositories.dart';
import '../auth/auth_widgets.dart';

class ChangePasswordScreen extends ConsumerStatefulWidget {
  const ChangePasswordScreen({super.key});
  @override
  ConsumerState<ChangePasswordScreen> createState() => _ChangePasswordScreenState();
}

class _ChangePasswordScreenState extends ConsumerState<ChangePasswordScreen> {
  final _form = GlobalKey<FormState>();
  final _current = TextEditingController();
  final _next = TextEditingController();
  final _confirm = TextEditingController();
  bool _busy = false;

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    setState(() => _busy = true);
    try {
      await ref.read(authRepo).changePassword(_current.text, _next.text);
      if (!mounted) return;
      showInfo(context, context.tr('password_changed'));
      Navigator.of(context).pop();
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  void dispose() {
    _current.dispose();
    _next.dispose();
    _confirm.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(context.tr('change_password'))),
      body: ListView(padding: const EdgeInsets.all(24), children: [
        Form(
          key: _form,
          child: Column(children: [
            PasswordField(
              controller: _current,
              label: context.tr('current_password'),
              validator: (v) => (v == null || v.isEmpty) ? context.tr('err_required') : null,
            ),
            const SizedBox(height: 14),
            PasswordField(controller: _next, label: context.tr('new_password'), validator: (v) => validatePassword(context, v)),
            const SizedBox(height: 14),
            PasswordField(
              controller: _confirm,
              label: context.tr('confirm_password'),
              action: TextInputAction.done,
              validator: (v) => v != _next.text ? context.tr('err_password_match') : null,
            ),
          ]),
        ),
        const SizedBox(height: 24),
        BusyButton(busy: _busy, label: context.tr('save'), onPressed: _submit),
      ]),
    );
  }
}
