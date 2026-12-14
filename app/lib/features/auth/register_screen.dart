import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';

import '../../core/email_typo.dart';
import '../../core/errors.dart';
import '../../core/l10n.dart';
import '../../core/settings_controller.dart';
import '../../core/theme.dart';
import '../../data/repositories.dart';
import 'auth_widgets.dart';

class RegisterScreen extends ConsumerStatefulWidget {
  const RegisterScreen({super.key});
  @override
  ConsumerState<RegisterScreen> createState() => _RegisterScreenState();
}

class _RegisterScreenState extends ConsumerState<RegisterScreen> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _username = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _confirm = TextEditingController();
  final _phone = PhoneController();
  bool _usePhone = false;
  File? _avatar;
  bool _busy = false;

  Future<void> _pick(ImageSource src) async {
    final x = await ImagePicker().pickImage(source: src, maxWidth: 800, maxHeight: 800, imageQuality: 85);
    if (x != null) setState(() => _avatar = File(x.path));
  }

  /// Last-chance check before the account is created: a mistyped domain means
  /// the confirmation e-mail never arrives.
  Future<bool> _confirmEmailSpelling() async {
    final fix = suggestEmailFix(_email.text);
    if (fix == null) return true;
    final choice = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(ctx.tr('email_typo_title')),
        content: Text(ctx.tr('email_typo_body', {'typed': _email.text.trim(), 'fix': fix})),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, 'keep'), child: Text(ctx.tr('email_typo_keep'))),
          FilledButton(onPressed: () => Navigator.pop(ctx, 'fix'), child: Text(ctx.tr('email_typo_use'))),
        ],
      ),
    );
    if (choice == 'fix') {
      _email.text = fix;
      return true;
    }
    return choice == 'keep';
  }

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    if (!await _confirmEmailSpelling()) return;
    if (!mounted) return;
    setState(() => _busy = true);
    try {
      await ref.read(authRepo).register(
            fullName: _name.text.trim(),
            username: _username.text.trim().toLowerCase(),
            email: _email.text.trim(),
            password: _password.text,
            phone: _usePhone ? _phone.e164 : null,
          );
      // Uploaded right after the first sign-in (storage writes need an
      // authenticated user) — see AsimCallApp._startSession.
      if (_avatar != null) prefs.setString('pending_avatar', _avatar!.path);
      if (mounted) context.go('/verify-email?email=${Uri.encodeComponent(_email.text.trim())}');
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  void dispose() {
    for (final c in [_name, _username, _email, _password, _confirm]) {
      c.dispose();
    }
    _phone.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AuthScaffold(
      title: context.tr('register'),
      showLogo: false,
      children: [
        Center(
          child: GestureDetector(
            onTap: () => showModalBottomSheet(
              context: context,
              builder: (ctx) => SafeArea(
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  ListTile(
                    leading: const Icon(Icons.photo_library_outlined),
                    title: Text(ctx.tr('choose_photo')),
                    onTap: () {
                      Navigator.pop(ctx);
                      _pick(ImageSource.gallery);
                    },
                  ),
                  ListTile(
                    leading: const Icon(Icons.photo_camera_outlined),
                    title: Text(ctx.tr('take_photo')),
                    onTap: () {
                      Navigator.pop(ctx);
                      _pick(ImageSource.camera);
                    },
                  ),
                  if (_avatar != null)
                    ListTile(
                      leading: const Icon(Icons.delete_outline),
                      title: Text(ctx.tr('remove_photo')),
                      onTap: () {
                        Navigator.pop(ctx);
                        setState(() => _avatar = null);
                      },
                    ),
                ]),
              ),
            ),
            child: Stack(children: [
              CircleAvatar(
                radius: 46,
                backgroundColor: Brand.blue.withValues(alpha: 0.12),
                backgroundImage: _avatar == null ? null : FileImage(_avatar!),
                child: _avatar == null ? const Icon(Icons.person, size: 46, color: Brand.blue) : null,
              ),
              const PositionedDirectional(
                end: 0,
                bottom: 0,
                child: CircleAvatar(radius: 15, backgroundColor: Brand.blue, child: Icon(Icons.camera_alt, size: 16, color: Colors.white)),
              ),
            ]),
          ),
        ),
        const SizedBox(height: 6),
        Center(child: Text(context.tr('profile_picture'), style: TextStyle(color: Theme.of(context).hintColor))),
        const SizedBox(height: 20),
        AuthMethodSwitch(usePhone: _usePhone, onChanged: (v) => setState(() => _usePhone = v)),
        const SizedBox(height: 8),
        Text(context.tr(_usePhone ? 'register_phone_note' : 'register_email_note'),
            textAlign: TextAlign.center, style: TextStyle(color: Theme.of(context).hintColor, fontSize: 13)),
        const SizedBox(height: 16),
        Form(
          key: _form,
          child: AutofillGroup(
            child: Column(children: [
              TextFormField(
                controller: _name,
                textInputAction: TextInputAction.next,
                autofillHints: const [AutofillHints.name],
                decoration: InputDecoration(labelText: context.tr('full_name'), prefixIcon: const Icon(Icons.badge_outlined)),
                validator: (v) {
                  final t = v?.trim() ?? '';
                  return (t.length < 2 || t.length > 80) ? context.tr('err_name') : null;
                },
              ),
              const SizedBox(height: 14),
              TextFormField(
                controller: _username,
                textInputAction: TextInputAction.next,
                autofillHints: const [AutofillHints.newUsername],
                decoration: InputDecoration(
                  labelText: context.tr('username'),
                  prefixIcon: const Icon(Icons.alternate_email),
                ),
                validator: (v) => usernameRe.hasMatch(v?.trim() ?? '') ? null : context.tr('err_username'),
              ),
              const SizedBox(height: 14),
              if (_usePhone) ...[
                PhoneField(controller: _phone),
                const SizedBox(height: 14),
              ],
              TextFormField(
                controller: _email,
                keyboardType: TextInputType.emailAddress,
                textInputAction: TextInputAction.next,
                autofillHints: const [AutofillHints.email],
                decoration: InputDecoration(labelText: context.tr('email'), prefixIcon: const Icon(Icons.mail_outline)),
                validator: (v) => validateEmail(context, v),
              ),
              // Live "Did you mean ...?" hint under the e-mail field.
              ValueListenableBuilder<TextEditingValue>(
                valueListenable: _email,
                builder: (context, value, _) {
                  final fix = suggestEmailFix(value.text);
                  if (fix == null) return const SizedBox.shrink();
                  return Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: TextButton.icon(
                      onPressed: () => _email.value = TextEditingValue(
                        text: fix,
                        selection: TextSelection.collapsed(offset: fix.length),
                      ),
                      icon: const Icon(Icons.auto_fix_high, size: 18),
                      label: Text(
                        context.tr('email_typo_hint', {'fix': fix}),
                        textDirection: TextDirection.ltr,
                      ),
                    ),
                  );
                },
              ),
              const SizedBox(height: 14),
              PasswordField(
                controller: _password,
                label: context.tr('password'),
                validator: (v) => validatePassword(context, v),
              ),
              const SizedBox(height: 14),
              PasswordField(
                controller: _confirm,
                label: context.tr('confirm_password'),
                action: TextInputAction.done,
                validator: (v) => v != _password.text ? context.tr('err_password_match') : null,
              ),
            ]),
          ),
        ),
        const SizedBox(height: 24),
        BusyButton(busy: _busy, label: context.tr('register'), onPressed: _submit),
        const SizedBox(height: 12),
        TextButton(onPressed: () => context.pushReplacement('/login'), child: Text(context.tr('have_account'))),
      ],
    );
  }
}
