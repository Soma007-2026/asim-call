import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import '../../core/errors.dart';
import '../../core/l10n.dart';
import '../../core/widgets.dart';
import '../../data/repositories.dart';
import '../auth/auth_widgets.dart';

class EditProfileScreen extends ConsumerStatefulWidget {
  const EditProfileScreen({super.key});
  @override
  ConsumerState<EditProfileScreen> createState() => _EditProfileScreenState();
}

class _EditProfileScreenState extends ConsumerState<EditProfileScreen> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _username = TextEditingController();
  bool _loaded = false;
  bool _busy = false;

  Future<void> _photo(ImageSource src) async {
    final x = await ImagePicker().pickImage(source: src, maxWidth: 800, maxHeight: 800, imageQuality: 85);
    if (x == null) return;
    setState(() => _busy = true);
    try {
      await ref.read(userRepo).uploadAvatar(File(x.path));
      ref.invalidate(myProfileProvider);
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _save(String currentUsername) async {
    if (!_form.currentState!.validate()) return;
    setState(() => _busy = true);
    try {
      final repo = ref.read(userRepo);
      final newUsername = _username.text.trim().toLowerCase();
      if (newUsername != currentUsername.toLowerCase() &&
          !await ref.read(authRepo).isUsernameAvailable(newUsername)) {
        throw AppException('username_taken');
      }
      await repo.updateMe({'full_name': _name.text.trim(), 'username': newUsername});
      ref.read(refreshTick.notifier).state++;
      if (mounted) {
        showInfo(context, context.tr('saved'));
        Navigator.of(context).pop();
      }
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _username.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final me = ref.watch(myProfileProvider);
    return Scaffold(
      appBar: AppBar(title: Text(context.tr('edit_profile'))),
      body: me.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => EmptyState(icon: Icons.error_outline, text: errorText(context, e)),
        data: (p) {
          if (!_loaded) {
            _name.text = p.fullName;
            _username.text = p.username;
            _loaded = true;
          }
          return ListView(padding: const EdgeInsets.all(24), children: [
            Center(child: UserAvatar(name: p.fullName, url: p.profileImage, radius: 56)),
            const SizedBox(height: 8),
            Wrap(alignment: WrapAlignment.center, spacing: 8, children: [
              TextButton.icon(
                onPressed: _busy ? null : () => _photo(ImageSource.gallery),
                icon: const Icon(Icons.photo_library_outlined),
                label: Text(context.tr('choose_photo')),
              ),
              TextButton.icon(
                onPressed: _busy ? null : () => _photo(ImageSource.camera),
                icon: const Icon(Icons.photo_camera_outlined),
                label: Text(context.tr('take_photo')),
              ),
              if (p.profileImage != null)
                TextButton.icon(
                  onPressed: _busy
                      ? null
                      : () async {
                          await ref.read(userRepo).removeAvatar();
                          ref.invalidate(myProfileProvider);
                        },
                  icon: const Icon(Icons.delete_outline),
                  label: Text(context.tr('remove_photo')),
                ),
            ]),
            const SizedBox(height: 16),
            Form(
              key: _form,
              child: Column(children: [
                TextFormField(
                  controller: _name,
                  decoration: InputDecoration(labelText: context.tr('full_name'), prefixIcon: const Icon(Icons.badge_outlined)),
                  validator: (v) {
                    final t = v?.trim() ?? '';
                    return (t.length < 2 || t.length > 80) ? context.tr('err_name') : null;
                  },
                ),
                const SizedBox(height: 14),
                TextFormField(
                  controller: _username,
                  decoration: InputDecoration(labelText: context.tr('username'), prefixIcon: const Icon(Icons.alternate_email)),
                  validator: (v) => usernameRe.hasMatch(v?.trim() ?? '') ? null : context.tr('err_username'),
                ),
                const SizedBox(height: 14),
                TextFormField(
                  initialValue: p.email,
                  enabled: false,
                  decoration: InputDecoration(
                    labelText: context.tr('email'),
                    prefixIcon: const Icon(Icons.mail_outline),
                    helperText: context.tr('privacy_note'),
                  ),
                ),
              ]),
            ),
            const SizedBox(height: 24),
            BusyButton(busy: _busy, label: context.tr('save'), onPressed: () => _save(p.username)),
          ]);
        },
      ),
    );
  }
}
