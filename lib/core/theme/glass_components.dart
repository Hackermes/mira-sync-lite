import 'dart:ui';
import 'package:flutter/material.dart';
import '../theme/app_theme.dart';

/// ─────────────────────────────────────────────────────────────────
/// Glass Components Library — Mira Sync Lite Phase 3
/// ─────────────────────────────────────────────────────────────────

// ─── GlassCard ────────────────────────────────────────────────────
class GlassCard extends StatelessWidget {
  final Widget child;
  final double? width;
  final double? height;
  final EdgeInsetsGeometry padding;
  final BorderRadius? borderRadius;
  final Color? glowColor;
  final bool showBorder;
  final double blurSigma;
  final VoidCallback? onTap;
  final double opacity;

  const GlassCard({
    super.key,
    required this.child,
    this.width,
    this.height,
    this.padding = const EdgeInsets.all(AppTheme.sp20),
    this.borderRadius,
    this.glowColor,
    this.showBorder = true,
    this.blurSigma = 16,
    this.onTap,
    this.opacity = 1.0,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = AppTheme.isDark(context);
    final br = borderRadius ?? BorderRadius.circular(AppTheme.r20);
    final baseColor = isDark
        ? Colors.white.withValues(alpha: 0.04)
        : Colors.white.withValues(alpha: 0.70);
    final borderColor = isDark
        ? Colors.white.withValues(alpha: 0.08)
        : Colors.black.withValues(alpha: 0.06);

    final shadows = glowColor != null
        ? AppTheme.glowShadow(glowColor!)
        : (isDark ? AppTheme.shadowDark(Colors.black) : AppTheme.shadowLight(Colors.black));

    Widget card = ClipRRect(
      borderRadius: br,
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: blurSigma, sigmaY: blurSigma),
        child: Container(
          width: width,
          height: height,
          decoration: BoxDecoration(
            color: baseColor,
            borderRadius: br,
            border: showBorder
                ? Border.all(color: borderColor, width: 1)
                : null,
            boxShadow: shadows,
          ),
          padding: padding,
          child: child,
        ),
      ),
    );

    if (onTap != null) {
      card = GestureDetector(onTap: onTap, child: card);
    }

    return Opacity(opacity: opacity, child: card);
  }
}

// ─── GlassButton ──────────────────────────────────────────────────
class GlassButton extends StatefulWidget {
  final String label;
  final IconData? icon;
  final VoidCallback? onPressed;
  final bool isPrimary;
  final bool isDestructive;
  final bool isLoading;
  final double? width;

  const GlassButton({
    super.key,
    required this.label,
    this.icon,
    this.onPressed,
    this.isPrimary = true,
    this.isDestructive = false,
    this.isLoading = false,
    this.width,
  });

  @override
  State<GlassButton> createState() => _GlassButtonState();
}

class _GlassButtonState extends State<GlassButton> with SingleTickerProviderStateMixin {
  late AnimationController _ctrl;
  late Animation<double> _scale;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(vsync: this, duration: const Duration(milliseconds: 100));
    _scale = Tween<double>(begin: 1.0, end: 0.95).animate(
      CurvedAnimation(parent: _ctrl, curve: Curves.easeOut),
    );
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  Color get _fg {
    if (widget.isDestructive) return AppTheme.errorRed;
    if (!widget.isPrimary) return AppTheme.accent;
    return Colors.white;
  }

  Color get _bg {
    if (widget.isDestructive) return AppTheme.errorRed.withValues(alpha: 0.12);
    if (!widget.isPrimary) return AppTheme.accent.withValues(alpha: 0.10);
    return AppTheme.accent;
  }

  @override
  Widget build(BuildContext context) {
    final bool enabled = widget.onPressed != null;
    return Opacity(
      opacity: enabled ? 1.0 : 0.45,
      child: GestureDetector(
        onTapDown: enabled ? (_) => _ctrl.forward() : null,
        onTapUp: enabled ? (_) { _ctrl.reverse(); widget.onPressed?.call(); } : null,
        onTapCancel: enabled ? () => _ctrl.reverse() : null,
      child: ScaleTransition(
        scale: _scale,
        child: Container(
          width: widget.width,
          height: 48,
          decoration: BoxDecoration(
            color: _bg,
            borderRadius: BorderRadius.circular(AppTheme.r12),
            border: Border.all(
              color: widget.isPrimary && !widget.isDestructive
                  ? Colors.white.withValues(alpha: 0.15)
                  : _fg.withValues(alpha: 0.20),
              width: 1,
            ),
            boxShadow: widget.isPrimary && !widget.isDestructive
                ? AppTheme.glowShadow(AppTheme.accent)
                : null,
          ),
          child: widget.isLoading
              ? Center(child: SizedBox(width: 18, height: 18,
                  child: CircularProgressIndicator(color: _fg, strokeWidth: 2)))
              : Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  mainAxisSize: widget.width == null ? MainAxisSize.min : MainAxisSize.max,
                  children: [
                    if (widget.icon != null) ...[
                      const SizedBox(width: AppTheme.sp16),
                      Icon(widget.icon, color: _fg, size: 18),
                      const SizedBox(width: AppTheme.sp8),
                    ] else
                      const SizedBox(width: AppTheme.sp20),
                    Text(widget.label,
                        style: TextStyle(
                            color: _fg,
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            letterSpacing: 0.2)),
                    const SizedBox(width: AppTheme.sp20),
                  ],
                ),
        ),
      ),
      ),
    );
  }
}

// ─── StatusPill ───────────────────────────────────────────────────
class StatusPill extends StatelessWidget {
  final String label;
  final Color color;
  final bool pulsing;

  const StatusPill({
    super.key,
    required this.label,
    required this.color,
    this.pulsing = false,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(100),
        border: Border.all(color: color.withValues(alpha: 0.25), width: 1),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          pulsing
              ? _PulsingDot(color: color)
              : Container(
                  width: 6, height: 6,
                  decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
          const SizedBox(width: 6),
          Text(label,
              style: TextStyle(
                  color: color,
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.5)),
        ],
      ),
    );
  }
}

class _PulsingDot extends StatefulWidget {
  final Color color;
  const _PulsingDot({required this.color});
  @override
  State<_PulsingDot> createState() => _PulsingDotState();
}

class _PulsingDotState extends State<_PulsingDot> with SingleTickerProviderStateMixin {
  late AnimationController _ctrl;
  late Animation<double> _anim;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(vsync: this, duration: const Duration(milliseconds: 1200))..repeat(reverse: true);
    _anim = Tween<double>(begin: 0.3, end: 1.0).animate(CurvedAnimation(parent: _ctrl, curve: Curves.easeInOut));
  }

  @override
  void dispose() { _ctrl.dispose(); super.dispose(); }

  @override
  Widget build(BuildContext context) {
    return FadeTransition(
      opacity: _anim,
      child: Container(
          width: 6, height: 6,
          decoration: BoxDecoration(color: widget.color, shape: BoxShape.circle)),
    );
  }
}

// ─── PressableCard ────────────────────────────────────────────────
class PressableCard extends StatefulWidget {
  final Widget child;
  final VoidCallback? onTap;
  final EdgeInsetsGeometry? padding;
  final BorderRadius? borderRadius;

  const PressableCard({
    super.key,
    required this.child,
    this.onTap,
    this.padding,
    this.borderRadius,
  });

  @override
  State<PressableCard> createState() => _PressableCardState();
}

class _PressableCardState extends State<PressableCard> with SingleTickerProviderStateMixin {
  late AnimationController _ctrl;
  late Animation<double> _scale;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(vsync: this, duration: const Duration(milliseconds: 120));
    _scale = Tween<double>(begin: 1.0, end: 0.97).animate(
      CurvedAnimation(parent: _ctrl, curve: Curves.easeOut),
    );
  }

  @override
  void dispose() { _ctrl.dispose(); super.dispose(); }

  @override
  Widget build(BuildContext context) {
    final isDark = AppTheme.isDark(context);
    final br = widget.borderRadius ?? BorderRadius.circular(AppTheme.r20);

    return GestureDetector(
      onTapDown: (_) => _ctrl.forward(),
      onTapUp: (_) { _ctrl.reverse(); widget.onTap?.call(); },
      onTapCancel: () => _ctrl.reverse(),
      child: ScaleTransition(
        scale: _scale,
        child: Container(
          padding: widget.padding ?? const EdgeInsets.all(AppTheme.sp20),
          decoration: BoxDecoration(
            color: isDark ? AppTheme.cardDark : AppTheme.cardLight,
            borderRadius: br,
            border: Border.all(
              color: isDark
                  ? Colors.white.withValues(alpha: 0.06)
                  : Colors.black.withValues(alpha: 0.05),
              width: 1,
            ),
            boxShadow: isDark
                ? AppTheme.shadowDark(Colors.black)
                : AppTheme.shadowLight(Colors.black),
          ),
          child: widget.child,
        ),
      ),
    );
  }
}

// ─── MiraAvatar (device icon) ─────────────────────────────────────
class MiraAvatar extends StatelessWidget {
  final IconData icon;
  final Color color;
  final double size;

  const MiraAvatar({
    super.key,
    required this.icon,
    required this.color,
    this.size = 48,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(size * 0.35),
        border: Border.all(color: color.withValues(alpha: 0.22), width: 1),
      ),
      child: Icon(icon, color: color, size: size * 0.48),
    );
  }
}

// ─── GradientDivider ─────────────────────────────────────────────
class GradientDivider extends StatelessWidget {
  final Color color;
  const GradientDivider({super.key, required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 1,
      decoration: BoxDecoration(
        gradient: LinearGradient(colors: [
          Colors.transparent,
          color.withValues(alpha: 0.3),
          color.withValues(alpha: 0.3),
          Colors.transparent,
        ]),
      ),
    );
  }
}

// ─── SectionLabel ────────────────────────────────────────────────
class SectionLabel extends StatelessWidget {
  final String text;
  final Widget? trailing;
  const SectionLabel({super.key, required this.text, this.trailing});

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.onSurfaceVariant;
    return Padding(
      padding: const EdgeInsets.only(bottom: AppTheme.sp8),
      child: Row(children: [
        Text(text.toUpperCase(),
            style: TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w700,
                letterSpacing: 1.2,
                color: color)),
        const Spacer(),
        ?trailing,
      ]),
    );
  }
}
