import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

import 'env.dart';
import 'theme.dart';

/// "Developed by Asim Yahya" — attached under EVERY screen by
/// MaterialApp.builder (see app.dart), so it can't scroll away or be
/// forgotten on a new screen.
class DeveloperCredit extends StatelessWidget {
  const DeveloperCredit({super.key});

  static const height = 30.0;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Material(
      color: dark ? const Color(0xFF070B17) : const Color(0xFFEEF2FA),
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: height,
          child: Center(
            child: Directionality(
              textDirection: TextDirection.ltr,
              child: Text(
                AppInfo.credit,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 0.3,
                  color: dark ? const Color(0xFF9FB0D9) : const Color(0xFF475569),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class AppLogo extends StatelessWidget {
  const AppLogo({super.key, this.size = 96, this.showName = false});
  final double size;
  final bool showName;

  @override
  Widget build(BuildContext context) {
    final logo = SvgPicture.asset('assets/logo/logo.svg', width: size, height: size);
    if (!showName) return logo;
    return Column(mainAxisSize: MainAxisSize.min, children: [
      logo,
      const SizedBox(height: 14),
      Text(AppInfo.name,
          style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800, letterSpacing: 0.5)),
      Text(AppInfo.nameAr,
          style: Theme.of(context).textTheme.titleMedium?.copyWith(color: Theme.of(context).hintColor)),
    ]);
  }
}

class UserAvatar extends StatelessWidget {
  const UserAvatar({super.key, required this.name, this.url, this.radius = 24, this.online, this.status});
  final String name;
  final String? url;
  final double radius;
  final bool? online;

  /// online / busy / in_call / offline — takes precedence over [online].
  final String? status;

  @override
  Widget build(BuildContext context) {
    final initials = name.trim().isEmpty
        ? '?'
        : name.trim().split(RegExp(r'\s+')).take(2).map((p) => p.characters.first).join().toUpperCase();
    final hasImage = url != null && url!.isNotEmpty;
    final avatar = CircleAvatar(
      radius: radius,
      backgroundColor: Brand.blue.withValues(alpha: 0.15),
      backgroundImage: hasImage ? CachedNetworkImageProvider(url!) : null,
      child: hasImage
          ? null
          : Text(initials,
              style: TextStyle(fontSize: radius * 0.7, fontWeight: FontWeight.w700, color: Brand.blue)),
    );
    if (online == null && status == null) return avatar;
    if (status == 'offline' || (status == null && online == false)) {
      return Stack(clipBehavior: Clip.none, children: [
        avatar,
        PositionedDirectional(end: 0, bottom: 0, child: OnlineDot(online: false, size: radius * 0.5)),
      ]);
    }
    return Stack(clipBehavior: Clip.none, children: [
      avatar,
      PositionedDirectional(
        end: 0,
        bottom: 0,
        child: status == null ? OnlineDot(online: online!, size: radius * 0.5) : StatusDot(status: status!, size: radius * 0.5),
      ),
    ]);
  }
}

class OnlineDot extends StatelessWidget {
  const OnlineDot({super.key, required this.online, this.size = 12});
  final bool online;
  final double size;
  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: online ? Brand.green : Colors.grey,
          shape: BoxShape.circle,
          border: Border.all(color: Theme.of(context).scaffoldBackgroundColor, width: 2),
        ),
      );
}

class EmptyState extends StatelessWidget {
  const EmptyState({super.key, required this.icon, required this.text, this.action});
  final IconData icon;
  final String text;
  final Widget? action;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.all(32),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, size: 56, color: Theme.of(context).hintColor),
          const SizedBox(height: 12),
          Text(text, textAlign: TextAlign.center, style: TextStyle(color: Theme.of(context).hintColor)),
          if (action != null) ...[const SizedBox(height: 16), action!],
        ]),
      );
}

class SectionHeader extends StatelessWidget {
  const SectionHeader(this.title, {super.key, this.trailing});
  final String title;
  final Widget? trailing;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(20, 20, 12, 8),
        child: Row(children: [
          Expanded(
            child: Text(title,
                style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
          ),
          if (trailing != null) trailing!,
        ]),
      );
}

/// Round call control (mute, speaker, end…)
class CallControl extends StatelessWidget {
  const CallControl({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.active = false,
    this.color,
    this.size = 62,
  });
  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final bool active;
  final Color? color;
  final double size;

  @override
  Widget build(BuildContext context) {
    final bg = color ?? (active ? Colors.white : Colors.white.withValues(alpha: 0.16));
    final fg = color != null ? Colors.white : (active ? Colors.black87 : Colors.white);
    return Column(mainAxisSize: MainAxisSize.min, children: [
      Semantics(
        button: true,
        label: label,
        child: Material(
          color: bg,
          shape: const CircleBorder(),
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: onTap,
            child: SizedBox(width: size, height: size, child: Icon(icon, color: fg, size: size * 0.42)),
          ),
        ),
      ),
      const SizedBox(height: 6),
      Text(label, style: const TextStyle(color: Colors.white, fontSize: 12)),
    ]);
  }
}

String formatDuration(Duration d) {
  final h = d.inHours, m = d.inMinutes % 60, s = d.inSeconds % 60;
  String two(int n) => n.toString().padLeft(2, '0');
  return h > 0 ? '$h:${two(m)}:${two(s)}' : '${two(m)}:${two(s)}';
}

Color statusColor(String status) => switch (status) {
      'online' => Brand.green,
      'busy' => const Color(0xFFF59E0B),
      'in_call' => Brand.red,
      _ => Colors.grey,
    };

class StatusDot extends StatelessWidget {
  const StatusDot({super.key, required this.status, this.size = 12});
  final String status;
  final double size;
  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: statusColor(status),
          shape: BoxShape.circle,
          border: Border.all(color: Theme.of(context).scaffoldBackgroundColor, width: 2),
        ),
        child: status == 'in_call' ? Icon(Icons.call, size: size * 0.55, color: Colors.white) : null,
      );
}
