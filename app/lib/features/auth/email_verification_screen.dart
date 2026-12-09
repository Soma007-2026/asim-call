import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/errors.dart';
import '../../core/l10n.dart';
import '../../core/theme.dart';
import '../../data/repositories.dart';
import 'auth_widgets.dart';

class EmailVerificationScreen extends ConsumerStatefulWidget {
  const EmailVerificationScreen({super.key, required this.email});
  final String email;
  @override
  ConsumerState<EmailVerificationScreen> createState() => _EmailVerificationScreenState();
}

class _EmailVerificationScreenState extends ConsumerState<EmailVerificationScreen> {
  bool _busy = false;

  Future<void> _resend() async {
    setState(() => _busy = true);
    try {
      await ref.read(authRepo).resendVerification(widget.email);
      if (mounted) showInfo(context, context.tr('email_sent'));
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AuthScaffold(
      title: context.tr('verify_email_title'),
      showLogo: false,
      children: [
        const Center(child: Icon(Icons.mark_email_unread_outlined, size: 84, color: Brand.blue)),
        const SizedBox(height: 20),
        Text(
          context.tr('verify_email_body', {'email': widget.email}),
          textAlign: TextAlign.center,
          style: const TextStyle(height: 1.6),
        ),
        const SizedBox(height: 28),
        FilledButton(onPressed: () => context.go('/login'), child: Text(context.tr('i_verified'))),
        const SizedBox(height: 12),
        OutlinedButton(
          onPressed: _busy || widget.email.isEmpty ? null : _resend,
          child: Text(context.tr('resend_email')),
        ),
      ],
    );
  }
}
