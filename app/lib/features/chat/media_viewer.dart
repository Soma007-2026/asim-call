import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

import '../../core/l10n.dart';
import '../../data/chat_repository.dart';

void openImage(BuildContext context, String url, String cacheKey) {
  Navigator.of(context).push(MaterialPageRoute<void>(
    builder: (_) => Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(backgroundColor: Colors.black, foregroundColor: Colors.white),
      body: Center(
        child: InteractiveViewer(
          maxScale: 5,
          child: CachedNetworkImage(imageUrl: url, cacheKey: cacheKey, fit: BoxFit.contain),
        ),
      ),
    ),
  ));
}

void openVideo(BuildContext context, String mediaPath) {
  Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => _VideoScreen(mediaPath: mediaPath)));
}

class _VideoScreen extends StatefulWidget {
  const _VideoScreen({required this.mediaPath});
  final String mediaPath;
  @override
  State<_VideoScreen> createState() => _VideoScreenState();
}

class _VideoScreenState extends State<_VideoScreen> {
  VideoPlayerController? _c;
  Object? _error;

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    try {
      final url = await ChatRepository.instance.mediaUrl(widget.mediaPath);
      final c = VideoPlayerController.networkUrl(Uri.parse(url));
      await c.initialize();
      c.addListener(() {
        if (mounted) setState(() {});
      });
      await c.play();
      if (mounted) setState(() => _c = c);
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  @override
  void dispose() {
    _c?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = _c;
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(backgroundColor: Colors.black, foregroundColor: Colors.white),
      body: Center(
        child: _error != null
            ? Text(context.tr('err_generic'), style: const TextStyle(color: Colors.white))
            : c == null
                ? const CircularProgressIndicator(color: Colors.white)
                : GestureDetector(
                    onTap: () => c.value.isPlaying ? c.pause() : c.play(),
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      AspectRatio(aspectRatio: c.value.aspectRatio, child: VideoPlayer(c)),
                      VideoProgressIndicator(c, allowScrubbing: true, padding: const EdgeInsets.all(12)),
                      Icon(c.value.isPlaying ? Icons.pause : Icons.play_arrow, color: Colors.white, size: 40),
                    ]),
                  ),
      ),
    );
  }
}
