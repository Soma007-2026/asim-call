import 'package:flutter/material.dart';

import '../../core/l10n.dart';

final emailRe = RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$');
final usernameRe = RegExp(r'^[a-zA-Z0-9_.]{3,24}$');

String? validateEmail(BuildContext c, String? v) {
  if (v == null || v.trim().isEmpty) return c.tr('err_required');
  if (!emailRe.hasMatch(v.trim())) return c.tr('err_email');
  return null;
}

String? validatePassword(BuildContext c, String? v) {
  if (v == null || v.isEmpty) return c.tr('err_required');
  if (v.length < 8 || !RegExp(r'[A-Za-z]').hasMatch(v) || !RegExp(r'\d').hasMatch(v)) {
    return c.tr('err_password_len');
  }
  return null;
}

/// Centered, max-width form layout used by all auth screens.
class AuthScaffold extends StatelessWidget {
  const AuthScaffold({super.key, required this.title, required this.children, this.showLogo = true});
  final String title;
  final List<Widget> children;
  final bool showLogo;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(),
      body: SafeArea(
        top: false,
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                if (showLogo) ...[
                  Center(child: Image.asset('assets/logo/app_icon.png', width: 72, height: 72)),
                  const SizedBox(height: 16),
                ],
                Text(title,
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800)),
                const SizedBox(height: 24),
                ...children,
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

class PasswordField extends StatefulWidget {
  const PasswordField({super.key, required this.controller, required this.label, this.validator, this.action});
  final TextEditingController controller;
  final String label;
  final String? Function(String?)? validator;
  final TextInputAction? action;
  @override
  State<PasswordField> createState() => _PasswordFieldState();
}

class _PasswordFieldState extends State<PasswordField> {
  bool _hidden = true;
  @override
  Widget build(BuildContext context) => TextFormField(
        controller: widget.controller,
        obscureText: _hidden,
        validator: widget.validator,
        textInputAction: widget.action ?? TextInputAction.next,
        autofillHints: const [AutofillHints.password],
        decoration: InputDecoration(
          labelText: widget.label,
          prefixIcon: const Icon(Icons.lock_outline),
          suffixIcon: IconButton(
            icon: Icon(_hidden ? Icons.visibility_outlined : Icons.visibility_off_outlined),
            onPressed: () => setState(() => _hidden = !_hidden),
          ),
        ),
      );
}

class BusyButton extends StatelessWidget {
  const BusyButton({super.key, required this.busy, required this.label, required this.onPressed});
  final bool busy;
  final String label;
  final VoidCallback onPressed;
  @override
  Widget build(BuildContext context) => FilledButton(
        onPressed: busy ? null : onPressed,
        child: busy
            ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.4))
            : Text(label),
      );
}
