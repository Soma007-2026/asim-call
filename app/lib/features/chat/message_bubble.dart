import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:url_launcher/url_launcher.dart';

import '../../core/l10n.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/chat_models.dart';
import '../../data/chat_repository.dart';
import 'chat_actions.dart';
import 'media_viewer.dart';

class MessageBubble extends StatelessWidget {
  const MessageBubble({
    super.key,
    required this.m,
    required this.mine,
    required this.status,
    required this.showSender,
    required this.onLongPress,
    this.highlighted = false,
  });
  final ChatMessage m;
  final bool mine;
  final MessageStatus status;
  final bool showSender;
  final VoidCallback onLongPress;
  final bool highlighted;

  @override
  Widget build(BuildContext context) {
    if (m.kind == 'system') {
      return Center(
        child: Container(
          margin: const EdgeInsets.symmetric(vertical: 6),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Text(
            context.tr('sys_${m.body}', {'name': m.senderName ?? ''}),
            style: TextStyle(fontSize: 12, color: Theme.of(context).hintColor),
          ),
        ),
      );
    }
    final dark = Theme.of(context).brightness == Brightness.dark;
    final bg = mine
        ? (dark ? const Color(0xFF1E3A8A) : const Color(0xFFD9E6FF))
        : (dark ? const Color(0xFF1B2238) : Colors.white);
    final fg = dark ? Colors.white : const Color(0xFF0F172A);
    final time = DateFormat.Hm(Localizations.localeOf(context).languageCode).format(m.createdAt);

    final content = <Widget>[
      if (showSender && !mine && m.senderName != null)
        Padding(
          padding: const EdgeInsets.only(bottom: 2),
          child: Text(m.senderName!, style: const TextStyle(fontWeight: FontWeight.w700, color: Brand.teal, fontSize: 13)),
        ),
      if (m.forwarded && !m.deleted)
        Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(Icons.shortcut, size: 14, color: Theme.of(context).hintColor),
          const SizedBox(width: 3),
          Text(context.tr('forwarded'),
              style: TextStyle(fontSize: 12, fontStyle: FontStyle.italic, color: Theme.of(context).hintColor)),
        ]),
      if (m.replyTo != null && !m.deleted) _ReplyQuote(m: m),
      if (m.deleted)
        Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(Icons.block, size: 15, color: Theme.of(context).hintColor),
          const SizedBox(width: 5),
          Text(context.tr('msg_deleted'), style: TextStyle(fontStyle: FontStyle.italic, color: Theme.of(context).hintColor)),
        ])
      else
        _Body(m: m, fg: fg),
    ];

    return Align(
      alignment: mine ? AlignmentDirectional.centerEnd : AlignmentDirectional.centerStart,
      child: GestureDetector(
        onLongPress: onLongPress,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 300),
          constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * 0.78),
          margin: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
          padding: const EdgeInsets.fromLTRB(10, 7, 10, 5),
          decoration: BoxDecoration(
            color: highlighted ? Colors.amber.withValues(alpha: 0.35) : bg,
            borderRadius: BorderRadiusDirectional.only(
              topStart: const Radius.circular(14),
              topEnd: const Radius.circular(14),
              bottomStart: Radius.circular(mine ? 14 : 4),
              bottomEnd: Radius.circular(mine ? 4 : 14),
            ),
            boxShadow: const [BoxShadow(color: Color(0x14000000), blurRadius: 2, offset: Offset(0, 1))],
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            ...content,
            const SizedBox(height: 2),
            Row(mainAxisSize: MainAxisSize.min, children: [
              Text(time, style: TextStyle(fontSize: 11, color: Theme.of(context).hintColor)),
              if (mine && !m.deleted) ...[const SizedBox(width: 4), StatusTicks(status: status)],
            ]),
          ]),
        ),
      ),
    );
  }
}

/// ✓ sent · ✓✓ delivered · blue ✓✓ read · clock while sending.
class StatusTicks extends StatelessWidget {
  const StatusTicks({super.key, required this.status});
  final MessageStatus status;
  @override
  Widget build(BuildContext context) {
    final hint = Theme.of(context).hintColor;
    return switch (status) {
      MessageStatus.sending => Icon(Icons.schedule, size: 14, color: hint),
      MessageStatus.failed => const Icon(Icons.error_outline, size: 14, color: Brand.red),
      MessageStatus.sent => Icon(Icons.done, size: 15, color: hint),
      MessageStatus.delivered => Icon(Icons.done_all, size: 15, color: hint),
      MessageStatus.read => const Icon(Icons.done_all, size: 15, color: Color(0xFF38BDF8)),
    };
  }
}

class _ReplyQuote extends StatelessWidget {
  const _ReplyQuote({required this.m});
  final ChatMessage m;
  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.only(bottom: 4),
        padding: const EdgeInsets.fromLTRB(8, 4, 8, 4),
        decoration: BoxDecoration(
          color: Colors.black.withValues(alpha: 0.06),
          borderRadius: BorderRadius.circular(8),
          border: const BorderDirectional(start: BorderSide(color: Brand.teal, width: 3)),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(m.replySenderName ?? '', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12, color: Brand.teal)),
          Text(
            messagePreview(context, m.replyKind, m.replyBody, deleted: m.replyKind != null && m.replyBody == null && m.replyKind == 'text'),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 13),
          ),
        ]),
      );
}

class _Body extends StatelessWidget {
  const _Body({required this.m, required this.fg});
  final ChatMessage m;
  final Color fg;

  @override
  Widget build(BuildContext context) {
    final caption = (m.body ?? '').isEmpty
        ? null
        : Padding(padding: const EdgeInsets.only(top: 4), child: SelectableText(m.body!, style: TextStyle(color: fg)));
    switch (m.kind) {
      case 'image':
        return Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
          _MediaImage(m: m),
          if (caption != null) caption,
        ]);
      case 'video':
        return Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
          InkWell(
            onTap: m.mediaPath == null ? null : () => openVideo(context, m.mediaPath!),
            child: Container(
              width: 220,
              height: 140,
              decoration: BoxDecoration(color: Colors.black87, borderRadius: BorderRadius.circular(10)),
              child: const Center(child: Icon(Icons.play_circle_fill, size: 54, color: Colors.white)),
            ),
          ),
          if (caption != null) caption,
        ]);
      case 'audio':
        return VoicePlayer(path: m.mediaPath, durationMs: m.durationMs, localFile: m.localFilePath);
      case 'file':
        return InkWell(
          onTap: m.mediaPath == null ? null : () => _openFile(m.mediaPath!),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            const Icon(Icons.insert_drive_file, size: 36, color: Brand.blue),
            const SizedBox(width: 8),
            Flexible(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(m.mediaName ?? 'file', maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(color: fg, fontWeight: FontWeight.w600)),
                Text(formatBytes(m.mediaSize), style: TextStyle(fontSize: 12, color: Theme.of(context).hintColor)),
              ]),
            ),
            const SizedBox(width: 6),
            const Icon(Icons.download, size: 20),
          ]),
        );
      case 'location':
        final lat = m.latitude, lng = m.longitude;
        return InkWell(
          onTap: lat == null || lng == null
              ? null
              : () => launchUrl(Uri.parse('https://www.google.com/maps/search/?api=1&query=$lat,$lng'),
                  mode: LaunchMode.externalApplication),
          child: Container(
            width: 220,
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: Brand.teal.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Row(children: [
              const Icon(Icons.location_on, color: Brand.red, size: 34),
              const SizedBox(width: 8),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(context.tr('msg_location'), style: TextStyle(color: fg, fontWeight: FontWeight.w700)),
                  Text(context.tr('open_in_maps'), style: const TextStyle(fontSize: 12, color: Brand.blue)),
                  if (lat != null && lng != null)
                    Directionality(
                      textDirection: TextDirection.ltr,
                      child: Text('${lat.toStringAsFixed(5)}, ${lng.toStringAsFixed(5)}',
                          style: TextStyle(fontSize: 11, color: Theme.of(context).hintColor)),
                    ),
                ]),
              ),
            ]),
          ),
        );
      default:
        return SelectableText(m.body ?? '', style: TextStyle(color: fg, fontSize: 15.5, height: 1.3));
    }
  }

  Future<void> _openFile(String path) async {
    final url = await ChatRepository.instance.mediaUrl(path);
    await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
  }
}

class _MediaImage extends StatelessWidget {
  const _MediaImage({required this.m});
  final ChatMessage m;
  @override
  Widget build(BuildContext context) {
    if (m.mediaPath == null) return const SizedBox(width: 200, height: 150);
    return FutureBuilder<String>(
      future: ChatRepository.instance.mediaUrl(m.mediaPath!),
      builder: (context, snap) {
        final url = snap.data;
        return GestureDetector(
          onTap: url == null ? null : () => openImage(context, url, m.mediaPath!),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: SizedBox(
              width: 230,
              height: 230,
              child: url == null
                  ? const ColoredBox(color: Color(0x22000000), child: Center(child: CircularProgressIndicator(strokeWidth: 2)))
                  : CachedNetworkImage(
                      imageUrl: url,
                      cacheKey: m.mediaPath, // signed URLs change; the file does not
                      fit: BoxFit.cover,
                      errorWidget: (_, __, ___) => const Icon(Icons.broken_image),
                    ),
            ),
          ),
        );
      },
    );
  }
}

/// Voice message player (also plays a local file while uploading).
class VoicePlayer extends StatefulWidget {
  const VoicePlayer({super.key, this.path, this.durationMs, this.localFile});
  final String? path;
  final int? durationMs;
  final String? localFile;
  @override
  State<VoicePlayer> createState() => _VoicePlayerState();
}

class _VoicePlayerState extends State<VoicePlayer> {
  AudioPlayer? _player;
  final _subs = <StreamSubscription<dynamic>>[];
  Duration _pos = Duration.zero;
  Duration? _dur;
  bool _playing = false;
  bool _loading = false;

  Future<void> _toggle() async {
    if (_playing) {
      await _player?.pause();
      return;
    }
    if (_player == null) {
      setState(() => _loading = true);
      try {
        final p = AudioPlayer();
        _player = p;
        _subs
          ..add(p.onPositionChanged.listen((d) {
            if (mounted) setState(() => _pos = d);
          }))
          ..add(p.onDurationChanged.listen((d) {
            if (mounted) setState(() => _dur = d);
          }))
          ..add(p.onPlayerStateChanged.listen((s) {
            if (mounted) setState(() => _playing = s == PlayerState.playing);
          }))
          ..add(p.onPlayerComplete.listen((_) {
            if (mounted) setState(() => _pos = Duration.zero);
          }));
        if (widget.localFile != null) {
          await p.play(DeviceFileSource(widget.localFile!));
        } else if (widget.path != null) {
          await p.play(UrlSource(await ChatRepository.instance.mediaUrl(widget.path!)));
        }
      } finally {
        if (mounted) setState(() => _loading = false);
      }
    } else {
      await _player!.resume();
    }
  }

  @override
  void dispose() {
    for (final s in _subs) {
      s.cancel();
    }
    _player?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final total = _dur ?? Duration(milliseconds: widget.durationMs ?? 0);
    final progress = total.inMilliseconds == 0 ? 0.0 : (_pos.inMilliseconds / total.inMilliseconds).clamp(0.0, 1.0);
    return SizedBox(
      width: 220,
      child: Row(children: [
        IconButton(
          onPressed: _loading ? null : _toggle,
          icon: _loading
              ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2))
              : Icon(_playing ? Icons.pause_circle : Icons.play_circle, size: 36, color: Brand.blue),
        ),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            LinearProgressIndicator(value: progress, minHeight: 3),
            const SizedBox(height: 4),
            Text(formatDuration(_playing || _pos > Duration.zero ? _pos : total),
                style: TextStyle(fontSize: 12, color: Theme.of(context).hintColor)),
          ]),
        ),
      ]),
    );
  }
}
