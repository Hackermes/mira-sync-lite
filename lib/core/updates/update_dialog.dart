import 'dart:io';
import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import '../theme/app_theme.dart';
import '../theme/glass_components.dart';
import 'update_provider.dart';
import 'version_manager.dart';

class UpdateDialog extends ConsumerWidget {
  final UpdateInfo info;

  const UpdateDialog({super.key, required this.info});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final updateState = ref.watch(updateProvider);
    final isDark = AppTheme.isDark(context);

    final baseColor = isDark
        ? Colors.black.withValues(alpha: 0.75)
        : Colors.white.withValues(alpha: 0.90);
    final borderColor = isDark
        ? Colors.white.withValues(alpha: 0.10)
        : Colors.black.withValues(alpha: 0.08);

    return BackdropFilter(
      filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(AppTheme.sp24),
          child: Hero(
            tag: 'update_dialog',
            child: Material(
              color: Colors.transparent,
              child: Container(
                constraints: const BoxConstraints(maxWidth: 480),
                decoration: BoxDecoration(
                  color: baseColor,
                  borderRadius: BorderRadius.circular(AppTheme.r24),
                  border: Border.all(color: borderColor, width: 1.5),
                  boxShadow: isDark
                      ? AppTheme.shadowDark(AppTheme.accent)
                      : AppTheme.shadowLight(AppTheme.accent),
                ),
                padding: const EdgeInsets.all(AppTheme.sp24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Header Logo & Glow
                    Row(
                      children: [
                        Container(
                          width: 44,
                          height: 44,
                          decoration: BoxDecoration(
                            color: AppTheme.accent.withValues(alpha: 0.15),
                            borderRadius: BorderRadius.circular(AppTheme.r12),
                            border: Border.all(color: AppTheme.accent.withValues(alpha: 0.3), width: 1),
                            boxShadow: AppTheme.glowShadow(AppTheme.accent.withValues(alpha: 0.2)),
                          ),
                          child: Icon(Icons.system_update_rounded, color: AppTheme.accent, size: 22),
                        ),
                        const SizedBox(width: AppTheme.sp16),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'UPDATE AVAILABLE',
                                style: GoogleFonts.outfit(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w800,
                                  color: AppTheme.accent,
                                  letterSpacing: 2,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                'New Version Ready',
                                style: GoogleFonts.outfit(
                                  fontSize: 20,
                                  fontWeight: FontWeight.w700,
                                  color: isDark ? AppTheme.textDark : AppTheme.textLight,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: AppTheme.sp20),

                    // Version Compare Badges
                    Row(
                      children: [
                        _VersionBadge(version: info.currentVersion, label: 'Installed', isCurrent: false),
                        const SizedBox(width: 8),
                        Icon(
                          Icons.arrow_forward_rounded,
                          color: isDark ? AppTheme.textDarkMuted : AppTheme.textLightMuted,
                          size: 16,
                        ),
                        const SizedBox(width: 8),
                        _VersionBadge(version: info.latestVersion, label: 'Latest', isCurrent: true),
                      ],
                    ),
                    const SizedBox(height: AppTheme.sp20),

                    // Changelog Section
                    Text(
                      'RELEASE NOTES',
                      style: GoogleFonts.outfit(
                        fontSize: 10,
                        fontWeight: FontWeight.w800,
                        color: isDark ? AppTheme.textDarkMuted : AppTheme.textLightMuted,
                        letterSpacing: 1.5,
                      ),
                    ),
                    const SizedBox(height: AppTheme.sp8),
                    Container(
                      height: 160,
                      decoration: BoxDecoration(
                        color: isDark ? Colors.white.withValues(alpha: 0.03) : Colors.black.withValues(alpha: 0.02),
                        borderRadius: BorderRadius.circular(AppTheme.r16),
                        border: Border.all(
                          color: isDark ? Colors.white.withValues(alpha: 0.05) : Colors.black.withValues(alpha: 0.04),
                          width: 1,
                        ),
                      ),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(AppTheme.r16),
                        child: SingleChildScrollView(
                          physics: const BouncingScrollPhysics(),
                          padding: const EdgeInsets.all(AppTheme.sp16),
                          child: Text(
                            info.changelog,
                            style: GoogleFonts.outfit(
                              fontSize: 13,
                              height: 1.5,
                              color: isDark ? AppTheme.textDark : AppTheme.textLight,
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: AppTheme.sp20),

                    // Download progress and action buttons
                    if (updateState.isDownloading) ...[
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                'Downloading update package...',
                                style: GoogleFonts.outfit(
                                  fontSize: 12,
                                  color: isDark ? AppTheme.textDarkMuted : AppTheme.textLightMuted,
                                ),
                              ),
                              Text(
                                '${(updateState.downloadProgress * 100).toInt()}%',
                                style: GoogleFonts.outfit(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                  color: AppTheme.connectingBlue,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: AppTheme.sp8),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(100),
                            child: SizedBox(
                              height: 8,
                              child: LinearProgressIndicator(
                                value: updateState.downloadProgress,
                                backgroundColor: isDark ? Colors.white.withValues(alpha: 0.06) : Colors.black.withValues(alpha: 0.05),
                                valueColor: const AlwaysStoppedAnimation<Color>(AppTheme.connectingBlue),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ] else ...[
                      if (updateState.error != null) ...[
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                          decoration: BoxDecoration(
                            color: AppTheme.errorRed.withValues(alpha: 0.08),
                            borderRadius: BorderRadius.circular(AppTheme.r12),
                            border: Border.all(color: AppTheme.errorRed.withValues(alpha: 0.15), width: 1),
                          ),
                          child: Row(
                            children: [
                              const Icon(Icons.error_outline_rounded, color: AppTheme.errorRed, size: 18),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  updateState.error!,
                                  style: GoogleFonts.outfit(fontSize: 12, color: AppTheme.errorRed, fontWeight: FontWeight.w500),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: AppTheme.sp16),
                      ],
                      Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          TextButton(
                            onPressed: () => Navigator.of(context).pop(),
                            child: Text(
                              'Later',
                              style: GoogleFonts.outfit(
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                                color: isDark ? AppTheme.textDarkMuted : AppTheme.textLightMuted,
                              ),
                            ),
                          ),
                          const SizedBox(width: AppTheme.sp16),
                          GlassButton(
                            label: Platform.isAndroid ? 'Update Now' : 'Download Now',
                            icon: Icons.rocket_launch_rounded,
                            onPressed: () async {
                              final success = await ref.read(updateProvider.notifier).downloadAndInstall();
                              if (success && context.mounted) {
                                Navigator.of(context).pop();
                                if (Platform.isMacOS) {
                                  ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                                    content: const Text('Update downloaded! Finder window opened.'),
                                    backgroundColor: AppTheme.successGreen,
                                    behavior: SnackBarBehavior.floating,
                                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                                  ));
                                }
                              }
                            },
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    ).animate().fadeIn(duration: 400.ms).scale(begin: const Offset(0.95, 0.95), curve: Curves.easeOutBack);
  }
}

class _VersionBadge extends StatelessWidget {
  final String version;
  final String label;
  final bool isCurrent;

  const _VersionBadge({
    required this.version,
    required this.label,
    required this.isCurrent,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = AppTheme.isDark(context);
    final themeColor = isCurrent ? AppTheme.accent : (isDark ? AppTheme.textDarkMuted : AppTheme.textLightMuted);
    
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 12),
        decoration: BoxDecoration(
          color: themeColor.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(AppTheme.r12),
          border: Border.all(
            color: themeColor.withValues(alpha: 0.15),
            width: 1,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label.toUpperCase(),
              style: GoogleFonts.outfit(
                fontSize: 9,
                fontWeight: FontWeight.w800,
                color: themeColor,
                letterSpacing: 1,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              version,
              style: GoogleFonts.outfit(
                fontSize: 14,
                fontWeight: FontWeight.w700,
                color: isDark ? AppTheme.textDark : AppTheme.textLight,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
