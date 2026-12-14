import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgresChangeEvent;

import '../../core/errors.dart';
import '../../core/l10n.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/chat_models.dart';
import '../../data/chat_repository.dart';
import '../../data/models.dart';
import '../../data/repositories.dart';
import '../../services/call_manager.dart';
import '../../services/chat_service.dart';
import '../../services/group_call_manager.dart';
import '../common/user_tile.dart';
import 'chat_actions.dart';
import 'message_bubble.dart';

class ChatScreen extends ConsumerStatefulWidget {
  const ChatScreen({super.key, required this.conversationId});
  final String conversationId;
  @override
  ConsumerState<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends ConsumerState<ChatScreen> {
  final _repo = ChatRepository.instance;
  final _scroll = ScrollController();
  final _text = TextEditingController();
  final _recorder = AudioRecorder();
  final _highlightKey = GlobalKey();

  ConversationInfo? _info;
  List<ChatMessage> _messages = []; // newest first
  final List<ChatMessage> _pending = []; // being sent from this device
  bool _loading = true;
  bool _loadingMore = false;
  bool _noMore = false;
  Object? _error;
  ChatMessage? _replyTo;
  String? _highlight;

  StreamSubscription<ChatEvent>? _sub;
  Timer? _refreshDebounce;
  DateTime? _recStart;
  Timer? _recTicker;

  String get _id => widget.conversationId;

  @override
  void initState() {
    super.initState();
    ChatService.instance.openConversationId = _id;
    _scroll.addListener(_onScroll);
    _text.addListener(() => setState(() {}));
    _sub = ChatService.instance.events.stream.where((e) => e.conversationId == _id).listen(_onEvent);
    _load();
  }

  @override
  void dispose() {
    if (ChatService.instance.openConversationId == _id) ChatService.instance.openConversationId = null;
    _sub?.cancel();
    _refreshDebounce?.cancel();
    _recTicker?.cancel();
    _recorder.dispose();
    _scroll.dispose();
    _text.dispose();
    super.dispose();
  }

  // ------------------------------------------------------------- data ---
  Future<void> _load() async {
    try {
      final results = await Future.wait([_repo.info(_id), _repo.messages(_id)]);
      if (!mounted) return;
      setState(() {
        _info = results[0] as ConversationInfo?;
        _messages = results[1] as List<ChatMessage>;
        _noMore = _messages.length < 50;
        _loading = false;
      });
      _markRead();
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = e;
          _loading = false;
        });
      }
    }
  }

  void _markRead() {
    _repo.markRead(_id).then((_) {
      if (mounted) ref.read(chatTick.notifier).state++;
    }).catchError((Object _) {});
  }

  void _onEvent(ChatEvent e) {
    // messages carry no sender name / reply text in the realtime payload:
    // re-read the newest page (debounced) and merge.
    _refreshDebounce?.cancel();
    _refreshDebounce = Timer(const Duration(milliseconds: 250), () async {
      try {
        final results = await Future.wait([_repo.info(_id), _repo.messages(_id, limit: 30)]);
        if (!mounted) return;
        final latest = results[1] as List<ChatMessage>;
        final byId = {for (final m in _messages) m.id: m};
        for (final m in latest) {
          byId[m.id] = m;
        }
        final merged = byId.values.toList()..sort((a, b) => b.createdAt.compareTo(a.createdAt));
        setState(() {
          _info = (results[0] as ConversationInfo?) ?? _info;
          _messages = merged;
        });
        if (e.type == PostgresChangeEvent.insert && e.record['sender_id'] != currentUserId) _markRead();
      } catch (err) {
        debugPrint('chat refresh: $err');
      }
    });
  }

  void _onScroll() {
    if (_loadingMore || _noMore || _messages.isEmpty) return;
    if (_scroll.position.pixels > _scroll.position.maxScrollExtent - 400) _loadMore();
  }

  Future<bool> _loadMore() async {
    if (_loadingMore || _noMore || _messages.isEmpty) return false;
    setState(() => _loadingMore = true);
    try {
      final older = await _repo.messages(_id, before: _messages.last.createdAt);
      if (!mounted) return false;
      setState(() {
        _messages = [..._messages, ...older.where((o) => !_messages.any((m) => m.id == o.id))];
        _noMore = older.length < 50;
      });
      return older.isNotEmpty;
    } catch (_) {
      return false;
    } finally {
      if (mounted) setState(() => _loadingMore = false);
    }
  }

  MessageStatus _statusOf(ChatMessage m) {
    if (m.localStatus != null) return m.localStatus!;
    final read = _info?.othersReadAt;
    final delivered = _info?.othersDeliveredAt;
    if (read != null && !m.createdAt.isAfter(read)) return MessageStatus.read;
    if (delivered != null && !m.createdAt.isAfter(delivered)) return MessageStatus.delivered;
    return MessageStatus.sent;
  }

  // ---------------------------------------------------------- sending ---
  Future<void> _send(Future<ChatMessage> Function() send, ChatMessage placeholder) async {
    final reply = _replyTo;
    setState(() {
      _pending.insert(0, placeholder);
      _replyTo = null;
    });
    _scrollToBottom();
    try {
      final sent = await send();
      if (!mounted) return;
      setState(() {
        _pending.remove(placeholder);
        if (!_messages.any((m) => m.id == sent.id)) {
          _messages = [
            ChatMessage.fromJson({
              'id': sent.id,
              'conversation_id': sent.conversationId,
              'sender_id': sent.senderId,
              'kind': sent.kind,
              'body': sent.body,
              'media_path': sent.mediaPath,
              'media_name': sent.mediaName,
              'media_size': sent.mediaSize,
              'media_mime': sent.mediaMime,
              'duration_ms': sent.durationMs,
              'latitude': sent.latitude,
              'longitude': sent.longitude,
              'reply_to': sent.replyTo,
              'reply_kind': reply?.kind,
              'reply_body': reply?.body,
              'reply_sender_name': reply?.senderName,
              'forwarded': sent.forwarded,
              'created_at': sent.createdAt.toUtc().toIso8601String(),
            }),
            ..._messages,
          ];
        }
      });
      ref.read(chatTick.notifier).state++;
    } catch (e) {
      if (!mounted) return;
      setState(() {
        final i = _pending.indexOf(placeholder);
        if (i >= 0) _pending[i] = placeholder.copyWith(localStatus: MessageStatus.failed);
      });
      showError(context, e);
    }
  }

  ChatMessage _placeholder(String kind, {String? body, String? localFile, String? name, int? size, int? durationMs, double? lat, double? lng}) =>
      ChatMessage(
        id: 'local-${DateTime.now().microsecondsSinceEpoch}',
        conversationId: _id,
        senderId: currentUserId,
        kind: kind,
        body: body,
        mediaName: name,
        mediaSize: size,
        durationMs: durationMs,
        latitude: lat,
        longitude: lng,
        replyTo: _replyTo?.id,
        replyKind: _replyTo?.kind,
        replyBody: _replyTo?.body,
        replySenderName: _replyTo?.senderName,
        createdAt: DateTime.now(),
        localStatus: MessageStatus.sending,
        localFilePath: localFile,
      );

  void _sendText() {
    final t = _text.text.trim();
    if (t.isEmpty) return;
    _text.clear();
    final reply = _replyTo?.id;
    _send(() => _repo.sendText(_id, t, replyTo: reply), _placeholder('text', body: t));
  }

  Future<void> _sendFile(File f, String kind, {String? name, int? durationMs}) async {
    final size = await f.length();
    if (size > maxChatFileBytes) {
      if (mounted) showInfo(context, context.tr('err_file_too_large'));
      return;
    }
    final reply = _replyTo?.id;
    await _send(
      () => _repo.sendFile(_id, f, kind: kind, name: name, durationMs: durationMs, replyTo: reply),
      _placeholder(kind, localFile: f.path, name: name, size: size, durationMs: durationMs),
    );
  }

  Future<void> _attach() async {
    final choice = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Wrap(children: [
          ListTile(leading: const Icon(Icons.photo, color: Brand.blue), title: Text(ctx.tr('choose_photo')), onTap: () => Navigator.pop(ctx, 'gallery')),
          ListTile(leading: const Icon(Icons.photo_camera, color: Brand.teal), title: Text(ctx.tr('take_photo')), onTap: () => Navigator.pop(ctx, 'camera')),
          ListTile(leading: const Icon(Icons.videocam, color: Brand.red), title: Text(ctx.tr('attach_video')), onTap: () => Navigator.pop(ctx, 'video')),
          ListTile(leading: const Icon(Icons.insert_drive_file, color: Colors.deepPurple), title: Text(ctx.tr('attach_file')), onTap: () => Navigator.pop(ctx, 'file')),
          ListTile(leading: const Icon(Icons.location_on, color: Brand.green), title: Text(ctx.tr('attach_location')), onTap: () => Navigator.pop(ctx, 'location')),
        ]),
      ),
    );
    if (choice == null || !mounted) return;
    try {
      switch (choice) {
        case 'gallery' || 'camera':
          final x = await ImagePicker().pickImage(
            source: choice == 'camera' ? ImageSource.camera : ImageSource.gallery,
            maxWidth: 2048,
            maxHeight: 2048,
            imageQuality: 82,
          );
          if (x != null) await _sendFile(File(x.path), 'image', name: x.name);
        case 'video':
          final x = await ImagePicker().pickVideo(source: ImageSource.gallery, maxDuration: const Duration(minutes: 10));
          if (x != null) await _sendFile(File(x.path), 'video', name: x.name);
        case 'file':
          final r = await FilePicker.platform.pickFiles();
          final p = r?.files.single.path;
          if (p != null) await _sendFile(File(p), 'file', name: r!.files.single.name);
        case 'location':
          await _sendLocation();
      }
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  Future<void> _sendLocation() async {
    if (!await Geolocator.isLocationServiceEnabled()) {
      if (mounted) showInfo(context, context.tr('location_off'));
      return;
    }
    var perm = await Geolocator.checkPermission();
    if (perm == LocationPermission.denied) perm = await Geolocator.requestPermission();
    if (perm == LocationPermission.denied || perm == LocationPermission.deniedForever) {
      if (mounted) showInfo(context, context.tr('err_permissions'));
      return;
    }
    if (mounted) showInfo(context, context.tr('getting_location'));
    final pos = await Geolocator.getCurrentPosition(
      locationSettings: const LocationSettings(accuracy: LocationAccuracy.high, timeLimit: Duration(seconds: 25)),
    );
    final reply = _replyTo?.id;
    await _send(() => _repo.sendLocation(_id, pos.latitude, pos.longitude, replyTo: reply),
        _placeholder('location', lat: pos.latitude, lng: pos.longitude));
  }

  // ------------------------------------------------------- voice notes ---
  Future<void> _startRecording() async {
    if (CallManager.instance.isActive || GroupCallManager.instance.isActive) {
      showInfo(context, context.tr('no_voice_in_call'));
      return;
    }
    try {
      if (!await _recorder.hasPermission()) {
        if (mounted) showInfo(context, context.tr('err_permissions'));
        return;
      }
      final dir = await getTemporaryDirectory();
      final path = '${dir.path}/voice_${DateTime.now().millisecondsSinceEpoch}.m4a';
      await _recorder.start(const RecordConfig(encoder: AudioEncoder.aacLc, bitRate: 64000, sampleRate: 44100), path: path);
      HapticFeedback.mediumImpact();
      setState(() => _recStart = DateTime.now());
      _recTicker = Timer.periodic(const Duration(milliseconds: 500), (_) {
        if (mounted) setState(() {});
        if (_recStart != null && DateTime.now().difference(_recStart!) > const Duration(minutes: 15)) _stopRecording(true);
      });
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  Future<void> _stopRecording(bool send) async {
    final started = _recStart;
    _recTicker?.cancel();
    setState(() => _recStart = null);
    final path = await _recorder.stop();
    if (path == null) return;
    final f = File(path);
    final ms = started == null ? 0 : DateTime.now().difference(started).inMilliseconds;
    if (!send || ms < 800) {
      if (await f.exists()) await f.delete();
      return;
    }
    await _sendFile(f, 'audio', name: 'voice.m4a', durationMs: ms);
  }

  // ---------------------------------------------------------- actions ---
  Future<void> _messageMenu(ChatMessage m) async {
    if (m.localStatus != null) {
      if (m.localStatus == MessageStatus.failed) setState(() => _pending.remove(m));
      return;
    }
    final mine = m.senderId == currentUserId;
    final canEveryone = mine && !m.deleted && DateTime.now().difference(m.createdAt) < const Duration(days: 2);
    final choice = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Wrap(children: [
          if (!m.deleted && (_info?.canSend ?? false))
            ListTile(leading: const Icon(Icons.reply), title: Text(ctx.tr('reply')), onTap: () => Navigator.pop(ctx, 'reply')),
          if (!m.deleted && (m.body ?? '').isNotEmpty)
            ListTile(leading: const Icon(Icons.copy), title: Text(ctx.tr('copy')), onTap: () => Navigator.pop(ctx, 'copy')),
          if (!m.deleted)
            ListTile(leading: const Icon(Icons.shortcut), title: Text(ctx.tr('forward')), onTap: () => Navigator.pop(ctx, 'forward')),
          ListTile(leading: const Icon(Icons.delete_outline), title: Text(ctx.tr('delete_for_me')), onTap: () => Navigator.pop(ctx, 'del_me')),
          if (canEveryone)
            ListTile(
              leading: Icon(Icons.delete_forever, color: Theme.of(ctx).colorScheme.error),
              title: Text(ctx.tr('delete_for_everyone'), style: TextStyle(color: Theme.of(ctx).colorScheme.error)),
              onTap: () => Navigator.pop(ctx, 'del_all'),
            ),
        ]),
      ),
    );
    if (choice == null || !mounted) return;
    try {
      switch (choice) {
        case 'reply':
          setState(() => _replyTo = m);
        case 'copy':
          await Clipboard.setData(ClipboardData(text: m.body ?? ''));
          if (mounted) showInfo(context, context.tr('copied'));
        case 'forward':
          await _forward(m);
        case 'del_me':
          await _repo.delete(m.id, forEveryone: false);
          setState(() => _messages.removeWhere((x) => x.id == m.id));
          ref.read(chatTick.notifier).state++;
        case 'del_all':
          if (!await confirmDialog(context, context.tr('delete_for_everyone_confirm'), danger: true)) return;
          await _repo.delete(m.id, forEveryone: true, mediaPath: m.mediaPath);
          _onEvent(ChatEvent(PostgresChangeEvent.update, {'conversation_id': _id}));
      }
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  Future<void> _forward(ChatMessage m) async {
    final convs = await _repo.conversations();
    if (!mounted) return;
    final targets = await showModalBottomSheet<Set<String>>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _ForwardSheet(conversations: convs),
    );
    if (targets == null || targets.isEmpty) return;
    for (final t in targets) {
      await _repo.forward(m, t);
    }
    ref.read(chatTick.notifier).state++;
    if (mounted) showInfo(context, context.tr('forwarded_done'));
  }

  Future<void> _call(CallType type) async {
    final info = _info;
    if (info == null) return;
    if (!info.isGroup && info.otherUserId != null) {
      await startCall(
        context,
        UserSummary(id: info.otherUserId!, fullName: info.title, username: '', profileImage: info.avatar),
        type,
      );
      return;
    }
    // group chat → group call, everyone in the chat is invited (max 10 seats)
    try {
      final members = await _repo.members(_id);
      final ids = members.where((m) => m.userId != currentUserId).map((m) => m.userId).take(9).toList();
      final (room, _) = await RoomRepository().create(info.title, type, ids);
      await GroupCallManager.instance.join(room.id, type: type);
      if (mounted) context.push('/group/call');
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  Future<void> _searchInChat() async {
    final id = await context.push<String>('/chat-search?conv=$_id');
    if (id == null || !mounted) return;
    var tries = 0;
    while (!_messages.any((m) => m.id == id) && tries < 10 && await _loadMore()) {
      tries++;
    }
    setState(() => _highlight = id);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final ctx = _highlightKey.currentContext;
      if (ctx != null) Scrollable.ensureVisible(ctx, duration: const Duration(milliseconds: 300), alignment: 0.5);
    });
    Future.delayed(const Duration(seconds: 3), () {
      if (mounted && _highlight == id) setState(() => _highlight = null);
    });
  }

  Future<void> _menu(String v) async {
    final info = _info;
    if (info == null) return;
    try {
      switch (v) {
        case 'search':
          await _searchInChat();
        case 'pin':
          await _repo.pin(_id, !info.pinned);
        case 'mute':
          await _repo.mute(_id, !info.muted);
        case 'clear':
          if (!await confirmDialog(context, context.tr('clear_chat_confirm'), danger: true)) return;
          await _repo.clear(_id);
          setState(() => _messages = []);
        case 'info':
          if (info.isGroup) {
            await context.push('/chat/$_id/info');
          } else if (info.otherUserId != null) {
            await context.push('/user/${info.otherUserId}');
          }
        case 'leave':
          if (!await confirmDialog(context, context.tr('leave_group_confirm'), danger: true)) return;
          await _repo.leave(_id);
          ref.read(chatTick.notifier).state++;
          if (mounted) context.pop();
          return;
      }
      ref.read(chatTick.notifier).state++;
      final i = await _repo.info(_id);
      if (mounted) setState(() => _info = i ?? _info);
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  void _scrollToBottom() {
    if (_scroll.hasClients) _scroll.animateTo(0, duration: const Duration(milliseconds: 200), curve: Curves.easeOut);
  }

  // ------------------------------------------------------------ build ---
  @override
  Widget build(BuildContext context) {
    final info = _info;
    final subtitle = info == null
        ? ''
        : info.isGroup
            ? context.tr('members_count', {'n': info.memberCount})
            : statusText(context, info.otherStatus ?? 'offline', info.otherLastSeen);

    return Scaffold(
      appBar: AppBar(
        titleSpacing: 0,
        title: InkWell(
          onTap: () => _menu('info'),
          child: Row(children: [
            if (info != null)
              info.isGroup
                  ? const CircleAvatar(radius: 18, backgroundColor: Brand.teal, child: Icon(Icons.groups, color: Colors.white, size: 20))
                  : UserAvatar(name: info.title, url: info.avatar, radius: 18, status: info.otherStatus),
            const SizedBox(width: 10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(info?.title ?? '', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
                if (subtitle.isNotEmpty)
                  Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: Theme.of(context).hintColor)),
              ]),
            ),
          ]),
        ),
        actions: [
          if (info?.canSend ?? false) ...[
            IconButton(tooltip: context.tr('voice_call'), icon: const Icon(Icons.call), onPressed: () => _call(CallType.audio)),
            IconButton(tooltip: context.tr('video_call'), icon: const Icon(Icons.videocam), onPressed: () => _call(CallType.video)),
          ],
          PopupMenuButton<String>(
            onSelected: _menu,
            itemBuilder: (ctx) => [
              PopupMenuItem(value: 'search', child: Text(ctx.tr('search_in_chat'))),
              PopupMenuItem(value: 'info', child: Text(ctx.tr(info?.isGroup ?? false ? 'group_info' : 'view_profile'))),
              PopupMenuItem(value: 'pin', child: Text(ctx.tr(info?.pinned ?? false ? 'unpin_chat' : 'pin_chat'))),
              PopupMenuItem(value: 'mute', child: Text(ctx.tr(info?.muted ?? false ? 'unmute_chat' : 'mute_chat'))),
              PopupMenuItem(value: 'clear', child: Text(ctx.tr('clear_chat'))),
              if (info?.isGroup ?? false) PopupMenuItem(value: 'leave', child: Text(ctx.tr('leave_group'))),
            ],
          ),
        ],
      ),
      body: Column(children: [
        Expanded(child: _buildList()),
        if (info != null && !info.canSend)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(14),
            color: Theme.of(context).colorScheme.surfaceContainerHighest,
            child: Text(context.tr('cannot_message'), textAlign: TextAlign.center),
          )
        else if (info != null)
          _buildComposer(),
      ]),
    );
  }

  Widget _buildList() {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_error != null) {
      return EmptyState(
        icon: Icons.error_outline,
        text: errorText(context, _error!),
        action: TextButton(
          onPressed: () {
            setState(() {
              _loading = true;
              _error = null;
            });
            _load();
          },
          child: Text(context.tr('retry')),
        ),
      );
    }
    final items = [..._pending, ..._messages];
    if (items.isEmpty) return EmptyState(icon: Icons.waving_hand_outlined, text: context.tr('say_hello'));
    final isGroup = _info?.isGroup ?? false;
    final locale = Localizations.localeOf(context).languageCode;
    return ListView.builder(
      controller: _scroll,
      reverse: true,
      padding: const EdgeInsets.symmetric(vertical: 8),
      itemCount: items.length + (_loadingMore ? 1 : 0),
      itemBuilder: (_, i) {
        if (i == items.length) {
          return const Padding(padding: EdgeInsets.all(12), child: Center(child: CircularProgressIndicator(strokeWidth: 2)));
        }
        final m = items[i];
        final older = i + 1 < items.length ? items[i + 1] : null;
        final newDay = older == null || !DateUtils.isSameDay(older.createdAt, m.createdAt);
        final mine = m.senderId == currentUserId;
        final showSender = isGroup && !mine && (older == null || older.senderId != m.senderId || newDay);
        final bubble = MessageBubble(
          key: m.id == _highlight ? _highlightKey : ValueKey(m.id),
          m: m,
          mine: mine,
          status: _statusOf(m),
          showSender: showSender,
          highlighted: m.id == _highlight,
          onLongPress: () => _messageMenu(m),
        );
        if (!newDay) return bubble;
        return Column(children: [
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Chip(
              visualDensity: VisualDensity.compact,
              label: Text(
                DateUtils.isSameDay(m.createdAt, DateTime.now())
                    ? context.tr('today')
                    : DateFormat.yMMMMd(locale).format(m.createdAt),
                style: const TextStyle(fontSize: 12),
              ),
            ),
          ),
          bubble,
        ]);
      },
    );
  }

  Widget _buildComposer() {
    final recording = _recStart != null;
    return SafeArea(
      top: false,
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        if (_replyTo != null)
          Container(
            padding: const EdgeInsetsDirectional.fromSTEB(14, 6, 4, 6),
            color: Theme.of(context).colorScheme.surfaceContainerHighest,
            child: Row(children: [
              const Icon(Icons.reply, color: Brand.teal),
              const SizedBox(width: 8),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(_replyTo!.senderId == currentUserId ? context.tr('you') : (_replyTo!.senderName ?? ''),
                      style: const TextStyle(fontWeight: FontWeight.w700, color: Brand.teal)),
                  Text(messagePreview(context, _replyTo!.kind, _replyTo!.body), maxLines: 1, overflow: TextOverflow.ellipsis),
                ]),
              ),
              IconButton(icon: const Icon(Icons.close), onPressed: () => setState(() => _replyTo = null)),
            ]),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(6, 6, 6, 6),
          child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
            if (recording) ...[
              IconButton(
                tooltip: context.tr('cancel'),
                icon: Icon(Icons.delete_outline, color: Theme.of(context).colorScheme.error),
                onPressed: () => _stopRecording(false),
              ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  child: Row(children: [
                    const Icon(Icons.fiber_manual_record, color: Brand.red, size: 16),
                    const SizedBox(width: 8),
                    Text('${context.tr('recording')}  ${formatDuration(DateTime.now().difference(_recStart!))}'),
                  ]),
                ),
              ),
              IconButton.filled(icon: const Icon(Icons.send), onPressed: () => _stopRecording(true)),
            ] else ...[
              IconButton(tooltip: context.tr('attach'), icon: const Icon(Icons.add_circle_outline), onPressed: _attach),
              Expanded(
                child: TextField(
                  controller: _text,
                  minLines: 1,
                  maxLines: 6,
                  maxLength: 4000,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: InputDecoration(
                    hintText: context.tr('type_message'),
                    counterText: '',
                    isDense: true,
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(24)),
                    contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                  ),
                ),
              ),
              const SizedBox(width: 4),
              _text.text.trim().isEmpty
                  ? IconButton.filled(tooltip: context.tr('voice_message'), icon: const Icon(Icons.mic), onPressed: _startRecording)
                  : IconButton.filled(tooltip: context.tr('send'), icon: const Icon(Icons.send), onPressed: _sendText),
            ],
          ]),
        ),
      ]),
    );
  }
}

class _ForwardSheet extends StatefulWidget {
  const _ForwardSheet({required this.conversations});
  final List<Conversation> conversations;
  @override
  State<_ForwardSheet> createState() => _ForwardSheetState();
}

class _ForwardSheetState extends State<_ForwardSheet> {
  final _sel = <String>{};
  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: MediaQuery.of(context).size.height * 0.7,
      child: Column(children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(children: [
            Expanded(child: Text(context.tr('forward_to'), style: Theme.of(context).textTheme.titleMedium)),
            FilledButton(
              onPressed: _sel.isEmpty ? null : () => Navigator.pop(context, _sel),
              child: Text(context.tr('send')),
            ),
          ]),
        ),
        Expanded(
          child: ListView(children: [
            for (final c in widget.conversations)
              CheckboxListTile(
                value: _sel.contains(c.id),
                onChanged: (v) => setState(() => v == true ? _sel.add(c.id) : _sel.remove(c.id)),
                secondary: c.isGroup
                    ? const CircleAvatar(child: Icon(Icons.groups))
                    : UserAvatar(name: c.title, url: c.avatar),
                title: Text(c.title),
              ),
          ]),
        ),
      ]),
    );
  }
}
