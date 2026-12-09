import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:livekit_client/livekit_client.dart';

import '../../core/l10n.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../services/group_call_manager.dart';

/// Group VIDEO call: adaptive grid for up to 10 participants.
class GroupVideoCallScreen extends StatelessWidget {
  const GroupVideoCallScreen({super.key, required this.tiles});
  final List<GroupTile> tiles;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, c) {
      final n = tiles.length;
      final landscape = c.maxWidth > c.maxHeight;
      final cols = n <= 1 ? 1 : (n <= 4 ? 2 : (landscape ? 4 : (n <= 6 ? 2 : 3)));
      final rows = (n / cols).ceil();
      const gap = 6.0;
      final w = (c.maxWidth - gap * (cols + 1)) / cols;
      final h = math.max(120.0, (c.maxHeight - gap * (rows + 1)) / rows);
      return GridView.builder(
        padding: const EdgeInsets.all(gap),
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: cols,
          mainAxisSpacing: gap,
          crossAxisSpacing: gap,
          childAspectRatio: w / h,
        ),
        itemCount: n,
        itemBuilder: (_, i) => _VideoTile(tile: tiles[i]),
      );
    });
  }
}

class _VideoTile extends StatelessWidget {
  const _VideoTile({required this.tile});
  final GroupTile tile;
  @override
  Widget build(BuildContext context) {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 150),
      decoration: BoxDecoration(
        color: const Color(0xFF141A2E),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: tile.speaking ? Brand.green : Colors.transparent, width: 2.5),
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(fit: StackFit.expand, children: [
        if (tile.video != null)
          VideoTrackRenderer(
            tile.video!,
            fit: VideoViewFit.cover,
            mirrorMode: tile.isLocal ? VideoViewMirrorMode.mirror : VideoViewMirrorMode.off,
          )
        else
          Center(child: UserAvatar(name: tile.name, url: tile.avatar, radius: 32)),
        PositionedDirectional(
          start: 6,
          end: 6,
          bottom: 6,
          child: Row(children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(8)),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(tile.micOn ? Icons.mic : Icons.mic_off, size: 14, color: tile.micOn ? Colors.white : Brand.red),
                if (!tile.cameraOn) ...[
                  const SizedBox(width: 3),
                  const Icon(Icons.videocam_off, size: 14, color: Colors.white70),
                ],
                const SizedBox(width: 4),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 110),
                  child: Text(
                    tile.isLocal ? context.tr('you') : tile.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Colors.white, fontSize: 12),
                  ),
                ),
                if (tile.isAdmin) ...[
                  const SizedBox(width: 3),
                  const Icon(Icons.star, size: 13, color: Colors.amber),
                ],
              ]),
            ),
          ]),
        ),
      ]),
    );
  }
}
