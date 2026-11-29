import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../models/models.dart';
import '../theme/app_theme.dart';

final money0 = NumberFormat.currency(locale: 'en_IN', symbol: '₹', decimalDigits: 0);
final money2 = NumberFormat.currency(locale: 'en_IN', symbol: '₹', decimalDigits: 2);

/// The Paytm wordmark, drawn in text so no asset is needed.
class PaytmLogo extends StatelessWidget {
  final double size;
  final bool onDark;
  const PaytmLogo({super.key, this.size = 22, this.onDark = false});

  @override
  Widget build(BuildContext context) {
    return RichText(
      text: TextSpan(
        style: TextStyle(
          fontSize: size,
          fontWeight: FontWeight.w800,
          letterSpacing: -.8,
          height: 1,
        ),
        children: [
          TextSpan(
            text: 'pay',
            style: TextStyle(color: onDark ? Colors.white : AppColors.navy),
          ),
          const TextSpan(text: 'tm', style: TextStyle(color: AppColors.cyan)),
        ],
      ),
    );
  }
}

/// Munim's face — an animated agent avatar. No image assets required.
class MunimAvatar extends StatefulWidget {
  final double size;
  final bool active;
  final bool speaking;
  const MunimAvatar({super.key, this.size = 40, this.active = true, this.speaking = false});

  @override
  State<MunimAvatar> createState() => _MunimAvatarState();
}

class _MunimAvatarState extends State<MunimAvatar> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1800),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.size;
    return AnimatedBuilder(
      animation: _c,
      builder: (context, _) {
        final t = _c.value;
        return Container(
          width: s,
          height: s,
          decoration: BoxDecoration(
            gradient: AppColors.munimGradient,
            borderRadius: BorderRadius.circular(s * .32),
            boxShadow: widget.active
                ? [
                    BoxShadow(
                      color: AppColors.munim.withValues(alpha: .28 + t * .18),
                      blurRadius: 14 + t * 10,
                      spreadRadius: t * 2,
                    ),
                  ]
                : null,
          ),
          child: Stack(
            alignment: Alignment.center,
            children: [
              // Antenna
              Positioned(
                top: s * .06,
                child: Container(
                  width: s * .07,
                  height: s * .14,
                  decoration: BoxDecoration(
                    color: AppColors.gold,
                    borderRadius: BorderRadius.circular(s),
                  ),
                ),
              ),
              // Visor
              Container(
                width: s * .62,
                height: s * .40,
                margin: EdgeInsets.only(top: s * .12),
                decoration: BoxDecoration(
                  color: const Color(0xFF071233),
                  borderRadius: BorderRadius.circular(s * .14),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    _eye(s, t),
                    _eye(s, t),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _eye(double s, double t) {
    final h = widget.speaking ? s * (.10 + t * .06) : s * .13;
    return Container(
      width: s * .11,
      height: h,
      decoration: BoxDecoration(
        color: const Color(0xFF5FE8FF),
        borderRadius: BorderRadius.circular(s),
        boxShadow: [
          BoxShadow(color: const Color(0xFF5FE8FF).withValues(alpha: .8), blurRadius: 6),
        ],
      ),
    );
  }
}

/// Section header with an optional trailing action.
class SectionHeader extends StatelessWidget {
  final String title;
  final String? action;
  final VoidCallback? onAction;
  final IconData? icon;
  const SectionHeader(this.title, {super.key, this.action, this.onAction, this.icon});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 18, 4, 10),
      child: Row(
        children: [
          if (icon != null) ...[
            Icon(icon, size: 18, color: AppColors.navy),
            const SizedBox(width: 7),
          ],
          Expanded(
            child: Text(
              title,
              style: const TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w800,
                color: AppColors.ink,
                letterSpacing: -.2,
              ),
            ),
          ),
          if (action != null)
            TextButton(
              onPressed: onAction,
              style: TextButton.styleFrom(
                foregroundColor: AppColors.cyanDark,
                padding: const EdgeInsets.symmetric(horizontal: 8),
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              child: Text(action!,
                  style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
            ),
        ],
      ),
    );
  }
}

/// A rounded white card with consistent padding.
class PCard extends StatelessWidget {
  final Widget child;
  final EdgeInsets padding;
  final VoidCallback? onTap;
  final Color? color;
  final Border? border;
  const PCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.onTap,
    this.color,
    this.border,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: color ?? AppColors.surface,
      borderRadius: BorderRadius.circular(Tok.radius),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(Tok.radius),
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(Tok.radius),
            border: border ?? Border.all(color: AppColors.line),
          ),
          padding: padding,
          child: child,
        ),
      ),
    );
  }
}

/// Small coloured status pill.
class Pill extends StatelessWidget {
  final String text;
  final Color color;
  final Color? bg;
  final IconData? icon;
  final double fontSize;
  const Pill(this.text, {super.key, required this.color, this.bg, this.icon, this.fontSize = 11});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: icon != null ? 8 : 9, vertical: 4),
      decoration: BoxDecoration(
        color: bg ?? color.withValues(alpha: .11),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: fontSize + 2, color: color),
            const SizedBox(width: 4),
          ],
          Text(
            text,
            style: TextStyle(
              color: color,
              fontSize: fontSize,
              fontWeight: FontWeight.w700,
              letterSpacing: .1,
            ),
          ),
        ],
      ),
    );
  }
}

Color statusColor(ActionStatus s) => switch (s) {
      ActionStatus.done => AppColors.success,
      ActionStatus.running => AppColors.cyanDark,
      ActionStatus.scheduled => AppColors.munim,
      ActionStatus.queued => AppColors.inkSoft,
      ActionStatus.blocked => AppColors.warn,
      ActionStatus.escalated => AppColors.danger,
      ActionStatus.failed => AppColors.danger,
    };

Color udhaarColor(Customer c) {
  if (c.outstanding <= 0) return AppColors.success;
  if (c.isOverdue) return AppColors.danger;
  if (c.state == UdhaarState.promised) return AppColors.munim;
  return AppColors.warn;
}

/// Circular initials avatar with a deterministic colour.
class Initials extends StatelessWidget {
  final String name;
  final double size;
  const Initials(this.name, {super.key, this.size = 44});

  static const _palette = [
    Color(0xFF2B4EE6),
    Color(0xFF0E9F6E),
    Color(0xFFD97706),
    Color(0xFF9333EA),
    Color(0xFF0891B2),
    Color(0xFFDC2626),
  ];

  @override
  Widget build(BuildContext context) {
    final parts = name.trim().split(RegExp(r'\s+'));
    final ini = parts.length > 1
        ? '${parts[0][0]}${parts[1][0]}'
        : name.substring(0, math.min(2, name.length));
    final c = _palette[name.hashCode.abs() % _palette.length];
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: c.withValues(alpha: .13),
        shape: BoxShape.circle,
      ),
      child: Text(
        ini.toUpperCase(),
        style: TextStyle(
          color: c,
          fontWeight: FontWeight.w800,
          fontSize: size * .36,
        ),
      ),
    );
  }
}

/// Big number + caption, used across dashboards.
class StatTile extends StatelessWidget {
  final String label;
  final String value;
  final String? sub;
  final IconData icon;
  final Color color;
  final VoidCallback? onTap;
  const StatTile({
    super.key,
    required this.label,
    required this.value,
    required this.icon,
    required this.color,
    this.sub,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return PCard(
      onTap: onTap,
      padding: const EdgeInsets.all(14),
      // Icon sits on its own line so the label always gets the tile's full
      // width — three of these fit across a phone without breaking words.
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            padding: const EdgeInsets.all(7),
            decoration: BoxDecoration(
              color: color.withValues(alpha: .12),
              borderRadius: BorderRadius.circular(9),
            ),
            child: Icon(icon, size: 15, color: color),
          ),
          const SizedBox(height: 11),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              value,
              style: const TextStyle(
                fontSize: 21,
                fontWeight: FontWeight.w800,
                color: AppColors.ink,
                letterSpacing: -.6,
              ),
            ),
          ),
          const SizedBox(height: 3),
          Text(
            label,
            style: const TextStyle(
              fontSize: 11.5,
              color: AppColors.inkSoft,
              fontWeight: FontWeight.w600,
              height: 1.3,
            ),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          if (sub != null) ...[
            const SizedBox(height: 2),
            Text(
              sub!,
              style: TextStyle(fontSize: 11, color: color, fontWeight: FontWeight.w700),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ],
      ),
    );
  }
}

/// Empty-state placeholder.
class EmptyState extends StatelessWidget {
  final IconData icon;
  final String title;
  final String body;
  const EmptyState({super.key, required this.icon, required this.title, required this.body});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(36),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(icon, size: 48, color: AppColors.inkFaint),
          const SizedBox(height: 14),
          Text(title,
              style: const TextStyle(
                  fontSize: 16, fontWeight: FontWeight.w800, color: AppColors.ink)),
          const SizedBox(height: 6),
          Text(
            body,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 13, color: AppColors.inkSoft, height: 1.45),
          ),
        ],
      ),
    );
  }
}

String relTime(DateTime t) {
  final diff = DateTime.now().difference(t);
  if (diff.inSeconds < 60) return 'just now';
  if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
  if (diff.inHours < 24) return '${diff.inHours}h ago';
  if (diff.inDays == 1) return 'yesterday';
  if (diff.inDays < 7) return '${diff.inDays}d ago';
  return DateFormat('d MMM').format(t);
}

String whenLabel(DateTime t) {
  final now = DateTime.now();
  final d = DateTime(t.year, t.month, t.day)
      .difference(DateTime(now.year, now.month, now.day))
      .inDays;
  final time = DateFormat('h:mm a').format(t);
  if (d == 0) return 'Today, $time';
  if (d == 1) return 'Tomorrow, $time';
  if (d == -1) return 'Yesterday, $time';
  return '${DateFormat('d MMM').format(t)}, $time';
}
