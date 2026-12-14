import 'package:flutter/material.dart';

import '../../core/l10n.dart';
import '../../core/phone.dart';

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

// ------------------------------------------------------------------ phone ---

/// "Email" / "Phone" switch used by sign-up, sign-in and password reset.
class AuthMethodSwitch extends StatelessWidget {
  const AuthMethodSwitch({super.key, required this.usePhone, required this.onChanged});
  final bool usePhone;
  final ValueChanged<bool> onChanged;
  @override
  Widget build(BuildContext context) => SegmentedButton<bool>(
        segments: [
          ButtonSegment(value: false, icon: const Icon(Icons.mail_outline), label: Text(context.tr('email'))),
          ButtonSegment(value: true, icon: const Icon(Icons.phone_iphone), label: Text(context.tr('phone'))),
        ],
        selected: {usePhone},
        onSelectionChanged: (s) => onChanged(s.first),
      );
}

/// Country code picker + national number. [value] returns E.164 or null.
class PhoneField extends StatefulWidget {
  const PhoneField({super.key, required this.controller, this.action, this.required = true});
  final PhoneController controller;
  final TextInputAction? action;
  final bool required;
  @override
  State<PhoneField> createState() => _PhoneFieldState();
}

class PhoneController {
  PhoneController({String? iso, String? initialE164}) {
    country = countryByIso(countryOfE164(initialE164) ?? iso ?? deviceCountry());
    if (initialE164 != null && initialE164.startsWith('+${country.dial}')) {
      number.text = initialE164.substring(country.dial.length + 1);
    }
  }
  late Country country;
  final number = TextEditingController();

  String? get e164 => toE164(number.text, iso: country.iso);
  bool get isEmpty => number.text.trim().isEmpty;
  void dispose() => number.dispose();
}

class _PhoneFieldState extends State<PhoneField> {
  Future<void> _pick() async {
    final c = await showModalBottomSheet<Country>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => _CountrySheet(),
    );
    if (c != null) setState(() => widget.controller.country = c);
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller.country;
    return Directionality(
      // numbers are always written left-to-right, even in Arabic
      textDirection: TextDirection.ltr,
      child: TextFormField(
        controller: widget.controller.number,
        keyboardType: TextInputType.phone,
        textInputAction: widget.action ?? TextInputAction.next,
        autofillHints: const [AutofillHints.telephoneNumberNational],
        decoration: InputDecoration(
          labelText: context.tr('phone'),
          prefixIcon: InkWell(
            onTap: _pick,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Text(c.flag, style: const TextStyle(fontSize: 20)),
                const SizedBox(width: 6),
                Text('+${c.dial}', style: const TextStyle(fontWeight: FontWeight.w600)),
                const Icon(Icons.arrow_drop_down),
              ]),
            ),
          ),
        ),
        validator: (v) {
          if ((v ?? '').trim().isEmpty) return widget.required ? context.tr('err_required') : null;
          return widget.controller.e164 == null ? context.tr('err_phone') : null;
        },
      ),
    );
  }
}

class _CountrySheet extends StatefulWidget {
  @override
  State<_CountrySheet> createState() => _CountrySheetState();
}

class _CountrySheetState extends State<_CountrySheet> {
  String _q = '';
  @override
  Widget build(BuildContext context) {
    final ar = context.isArabic;
    final list = countries
        .where((c) => _q.isEmpty || c.name(ar).toLowerCase().contains(_q) || c.en.toLowerCase().contains(_q) || c.dial.contains(_q))
        .toList();
    return SizedBox(
      height: MediaQuery.of(context).size.height * 0.75,
      child: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: TextField(
            autofocus: false,
            decoration: InputDecoration(prefixIcon: const Icon(Icons.search), hintText: context.tr('search_country')),
            onChanged: (v) => setState(() => _q = v.trim().toLowerCase().replaceAll('+', '')),
          ),
        ),
        Expanded(
          child: ListView.builder(
            itemCount: list.length,
            itemBuilder: (_, i) => ListTile(
              leading: Text(list[i].flag, style: const TextStyle(fontSize: 24)),
              title: Text(list[i].name(ar)),
              trailing: Directionality(textDirection: TextDirection.ltr, child: Text('+${list[i].dial}')),
              onTap: () => Navigator.pop(context, list[i]),
            ),
          ),
        ),
      ]),
    );
  }
}
