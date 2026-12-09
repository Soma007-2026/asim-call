import 'package:flutter/material.dart';

import '../../core/l10n.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../services/group_call_manager.dart';

/// Group VOICE call: avatar grid with speaking ring, mic and admin badges.
class GroupCallScreen extends StatelessWidget {
  const GroupCallScreen({super.key, required this.tiles});
  final List<GroupTile> tiles;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, c) {
      final cols = c.maxWidth > 600 ? 4 : 3;
      return GridView.builder(
        padding: const EdgeInsets.all(16),
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: cols,
          mainAxisSpacing: 18,
          crossAxisSpacing: 12,
          childAspectRatio: 0.78,
        ),
        itemCount: tiles.length,
        itemBuilder: (_, i) => _AvatarTile(tile: tiles[i]),
      );
    });
  }
}

class _AvatarTile extends StatelessWidget {
  const _AvatarTile({required this.tile});
  final GroupTile tile;
  @override
  Widget build(BuildContext context) {
    return Column(children: [
      Stack(clipBehavior: Clip.none, children: [
        AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          padding: const EdgeInsets.all(3),
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(color: tile.speaking ? Brand.green : Colors.transparent, width: 3),
          ),
          child: UserAvatar(name: tile.name, url: tile.avatar, radius: 36),
        ),
        PositionedDirectional(
          end: 0,
          bottom: 0,
          child: CircleAvatar(
            radius: 13,
            backgroundColor: tile.micOn ? Brand.green : Brand.red,
            child: Icon(tile.micOn ? Icons.mic : Icons.mic_off, size: 15, color: Colors.white),
          ),
        ),
        if (tile.isAdmin)
          const PositionedDirectional(
            start: 0,
            top: 0,
            child: CircleAvatar(radius: 12, backgroundColor: Colors.amber, child: Icon(Icons.star, size: 14, color: Colors.black)),
          ),
      ]),
      const SizedBox(height: 8),
      Text(
        tile.isLocal ? '${tile.name} (${context.tr('you')})' : tile.name,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        textAlign: TextAlign.center,
        style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600),
      ),
      if (tile.isAdmin) Text(context.tr('admin'), style: const TextStyle(color: Colors.amber, fontSize: 11)),
    ]);
  }
}
