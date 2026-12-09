import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/errors.dart';
import '../../core/l10n.dart';
import '../../core/theme.dart';
import '../../data/models.dart';
import '../../data/repositories.dart';
import '../../services/group_call_manager.dart';
import '../auth/auth_widgets.dart' show BusyButton;

/// Join a room from an invite link (asimcall://join/CODE?t=TOKEN), a pasted
/// link, a code + key, or a direct invitation.
class JoinRoomScreen extends ConsumerStatefulWidget {
  const JoinRoomScreen({super.key, this.initialCode, this.initialToken});
  final String? initialCode;
  final String? initialToken;
  @override
  ConsumerState<JoinRoomScreen> createState() => _JoinRoomScreenState();
}

class _JoinRoomScreenState extends ConsumerState<JoinRoomScreen> {
  late final _code = TextEditingController(text: widget.initialCode ?? '');
  late final _token = TextEditingController(text: widget.initialToken ?? '');
  RoomPreview? _preview;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    if ((widget.initialCode ?? '').isNotEmpty) WidgetsBinding.instance.addPostFrameCallback((_) => _find());
  }

  /// Accepts a full link or a bare code.
  void _parseInput() {
    final text = _code.text.trim();
    final uri = Uri.tryParse(text);
    if (uri != null && uri.scheme.isNotEmpty && uri.pathSegments.isNotEmpty) {
      _code.text = uri.pathSegments.last;
      final t = uri.queryParameters['t'];
      if (t != null) _token.text = t;
    }
  }

  Future<void> _find() async {
    _parseInput();
    if (_code.text.trim().isEmpty) return;
    setState(() {
      _busy = true;
      _preview = null;
    });
    try {
      final p = await ref.read(roomRepo).preview(_code.text.trim(), _token.text.trim().isEmpty ? null : _token.text.trim());
      if (!mounted) return;
      if (p == null) {
        showError(context, AppException('room_not_found'));
      } else {
        setState(() => _preview = p);
      }
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _join() async {
    final p = _preview;
    if (p == null) return;
    setState(() => _busy = true);
    try {
      await GroupCallManager.instance.join(p.id,
          inviteToken: _token.text.trim().isEmpty ? null : _token.text.trim(), type: p.type);
      if (mounted) context.pushReplacement('/group/call');
    } catch (e) {
      // room_full → "عذراً، وصلت المكالمة إلى الحد الأقصى للمشاركين (10 أشخاص)."
      if (mounted) {
        if (toAppException(e).code == 'room_full') {
          await showDialog(
            context: context,
            builder: (ctx) => AlertDialog(
              icon: const Icon(Icons.groups, size: 40, color: Brand.red),
              content: Text(ctx.tr('room_full'), textAlign: TextAlign.center),
              actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: Text(ctx.tr('confirm')))],
            ),
          );
          _find();
        } else {
          showError(context, e);
        }
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  void dispose() {
    _code.dispose();
    _token.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = _preview;
    return Scaffold(
      appBar: AppBar(title: Text(context.tr('join_room_title'))),
      body: ListView(padding: const EdgeInsets.all(20), children: [
        Text(context.tr('join_room_body'), style: TextStyle(color: Theme.of(context).hintColor)),
        const SizedBox(height: 16),
        TextField(
          controller: _code,
          textCapitalization: TextCapitalization.characters,
          decoration: InputDecoration(labelText: context.tr('invite_link_or_code'), prefixIcon: const Icon(Icons.link)),
          onSubmitted: (_) => _find(),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _token,
          decoration: InputDecoration(labelText: context.tr('invite_key'), prefixIcon: const Icon(Icons.key_outlined)),
        ),
        const SizedBox(height: 16),
        OutlinedButton(onPressed: _busy ? null : _find, child: Text(context.tr('find_room'))),
        if (p != null) ...[
          const SizedBox(height: 24),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Column(children: [
                Icon(p.type == CallType.video ? Icons.video_call : Icons.groups, size: 44, color: Brand.teal),
                const SizedBox(height: 8),
                Text(p.name, style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
                Text(context.tr('created_by', {'name': p.creatorName}), style: TextStyle(color: Theme.of(context).hintColor)),
                const SizedBox(height: 10),
                Text(context.tr('participants_count', {'n': p.current, 'max': p.max}),
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      color: p.current >= p.max ? Brand.red : Brand.green,
                    )),
                const SizedBox(height: 16),
                if (p.status != 'active')
                  Text(context.tr('err_room_ended'), style: const TextStyle(color: Brand.red))
                else if (!p.authorized)
                  Text(context.tr('err_not_authorized_for_room'), textAlign: TextAlign.center, style: const TextStyle(color: Brand.red))
                else if (p.current >= p.max)
                  Text(context.tr('room_full'), textAlign: TextAlign.center, style: const TextStyle(color: Brand.red))
                else
                  SizedBox(
                    width: double.infinity,
                    child: BusyButton(busy: _busy, label: context.tr('join'), onPressed: _join),
                  ),
              ]),
            ),
          ),
        ],
      ]),
    );
  }
}
