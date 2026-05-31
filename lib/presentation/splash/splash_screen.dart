import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../core/storage/local_storage.dart';
import '../../core/networking/background_service_manager.dart';
import '../../core/networking/http_server_manager.dart';
import '../../core/networking/relay_engine.dart';
import '../../core/websocket/websocket_manager.dart';
import '../../core/clipboard/clipboard_manager.dart';
import '../../core/logging/logger.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/glass_components.dart';
import '../../features/files/file_transfer_manager.dart';
import '../home/home_screen.dart';

class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen> {
  String _statusMessage = 'Starting Mira Sync...';
  bool _hasError = false;
  String _errorMessage = '';

  // Interactive 3D Parallax Offsets
  double _parallaxX = 0.0;
  double _parallaxY = 0.0;

  // Logo Kinetic Feedback State
  bool _isLogoHovered = false;
  double _logoRotationMultiplier = 1.0;

  @override
  void initState() {
    super.initState();
    _bootApp();
  }

  Future<void> _bootApp() async {
    try {
      setState(() => _statusMessage = 'Configuring logger...');
      await AppLogger.instance.initialize();

      setState(() => _statusMessage = 'Reading local databases...');
      await LocalStorage.instance.initialize();

      setState(() => _statusMessage = 'Binding network channels...');
      WebSocketManager.instance.initialize();

      setState(() => _statusMessage = 'Starting local server...');
      await HttpServerManager.instance.startServer();

      setState(() => _statusMessage = 'Initializing file transfer engine...');
      FileTransferManager.instance.initialize();

      setState(() => _statusMessage = 'Activating clipboard sync...');
      ClipboardManager.instance.initialize();

      // Start background foreground service (Android)
      unawaited(BackgroundServiceManager.instance.startService());

      // Silent background auto-reconnect trigger
      unawaited(RelayEngine.instance.autoReconnectAll());

      if (mounted) {
        // Soft navigation delay to let user appreciate the starting animation
        await Future.delayed(const Duration(milliseconds: 1600));
        if (mounted) {
          Navigator.of(context).pushReplacement(
            PageRouteBuilder(
              pageBuilder: (context, animation, secondaryAnimation) => const HomeScreen(),
              transitionDuration: const Duration(milliseconds: 800),
              transitionsBuilder: (context, animation, secondaryAnimation, child) {
                return FadeTransition(opacity: animation, child: child);
              },
            ),
          );
        }
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _hasError = true;
          _errorMessage = e.toString();
        });
      }
    }
  }

  void _onPointerMove(Offset position, Size size) {
    final centerX = size.width / 2;
    final centerY = size.height / 2;
    setState(() {
      _parallaxX = ((position.dx - centerX) / centerX).clamp(-1.0, 1.0);
      _parallaxY = ((position.dy - centerY) / centerY).clamp(-1.0, 1.0);
    });
  }

  void _resetParallax() {
    setState(() {
      _parallaxX = 0.0;
      _parallaxY = 0.0;
    });
  }

  double _getProgressFraction() {
    if (_statusMessage.contains('logger')) return 0.15;
    if (_statusMessage.contains('databases')) return 0.35;
    if (_statusMessage.contains('channels')) return 0.55;
    if (_statusMessage.contains('server')) return 0.70;
    if (_statusMessage.contains('transfer')) return 0.85;
    if (_statusMessage.contains('clipboard')) return 1.0;
    return 0.05;
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.of(context).size;
    final accentColor = AppTheme.accent;

    return Scaffold(
      backgroundColor: AppTheme.bgDark1,
      body: MouseRegion(
        onHover: (event) => _onPointerMove(event.position, size),
        onExit: (_) => _resetParallax(),
        child: GestureDetector(
          onPanUpdate: (details) => _onPointerMove(details.localPosition, size),
          onPanEnd: (_) => _resetParallax(),
          child: Stack(
            children: [
              // ─── Glowing Liquid Background Blobs with Parallax ───────────────────
              AnimatedPositioned(
                duration: const Duration(milliseconds: 300),
                curve: Curves.easeOutCubic,
                left: -60 + (_parallaxX * 30),
                top: -60 + (_parallaxY * 30),
                child: Container(
                  width: 320,
                  height: 320,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: RadialGradient(
                      colors: [
                        accentColor.withValues(alpha: 0.28),
                        accentColor.withValues(alpha: 0.06),
                        Colors.transparent,
                      ],
                    ),
                  ),
                ),
              ).animate(onPlay: (c) => c.repeat(reverse: true))
               .custom(
                 duration: 8.seconds,
                 builder: (context, val, child) => Transform.translate(
                   offset: Offset(val * 40 - 20, val * 20 - 10),
                   child: child,
                 ),
               ),

              AnimatedPositioned(
                duration: const Duration(milliseconds: 300),
                curve: Curves.easeOutCubic,
                right: -70 - (_parallaxX * 40),
                bottom: -70 - (_parallaxY * 40),
                child: Container(
                  width: 350,
                  height: 350,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: RadialGradient(
                      colors: [
                        AppTheme.pairingPurple.withValues(alpha: 0.20),
                        AppTheme.pairingPurple.withValues(alpha: 0.04),
                        Colors.transparent,
                      ],
                    ),
                  ),
                ),
              ).animate(onPlay: (c) => c.repeat(reverse: true))
               .custom(
                 duration: 10.seconds,
                 builder: (context, val, child) => Transform.translate(
                   offset: Offset(val * -30 + 15, val * -45 + 22),
                   child: child,
                 ),
               ),

              AnimatedPositioned(
                duration: const Duration(milliseconds: 300),
                curve: Curves.easeOutCubic,
                left: size.width * 0.15 + (_parallaxX * 20),
                top: size.height * 0.45 + (_parallaxY * 20),
                child: Container(
                  width: 200,
                  height: 200,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: RadialGradient(
                      colors: [
                        AppTheme.connectingBlue.withValues(alpha: 0.16),
                        AppTheme.connectingBlue.withValues(alpha: 0.02),
                        Colors.transparent,
                      ],
                    ),
                  ),
                ),
              ).animate(onPlay: (c) => c.repeat(reverse: true))
               .custom(
                 duration: 7.seconds,
                 builder: (context, val, child) => Transform.translate(
                   offset: Offset(val * 25 - 12, val * -30 + 15),
                   child: child,
                 ),
               ),

              // ─── Central Frosted Glass Card with Parallax Depth ─────────────────────
              Center(
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 300),
                  curve: Curves.easeOutCubic,
                  transform: Matrix4.translationValues(
                    -_parallaxX * 14,
                    -_parallaxY * 14,
                    0,
                  ),
                  child: GlassCard(
                    blurSigma: 28,
                    width: 320,
                    borderRadius: BorderRadius.circular(32),
                    padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 36),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        // ─── Interactive Logo ───────────────────
                        GestureDetector(
                          onTap: () {
                            setState(() {
                              _logoRotationMultiplier = 4.0;
                            });
                            Future.delayed(const Duration(milliseconds: 1200), () {
                              if (mounted) {
                                setState(() {
                                  _logoRotationMultiplier = 1.0;
                                });
                              }
                            });
                          },
                          child: MouseRegion(
                            onEnter: (_) => setState(() => _isLogoHovered = true),
                            onExit: (_) => setState(() => _isLogoHovered = false),
                            child: AnimatedScale(
                              scale: _isLogoHovered ? 1.15 : 1.0,
                              duration: const Duration(milliseconds: 250),
                              curve: Curves.easeOutBack,
                              child: Container(
                                width: 90,
                                height: 90,
                                decoration: BoxDecoration(
                                  color: accentColor.withValues(alpha: 0.08),
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                    color: accentColor.withValues(alpha: 0.25),
                                    width: 1.5,
                                  ),
                                  boxShadow: AppTheme.glowShadow(
                                    accentColor.withValues(alpha: _isLogoHovered ? 0.35 : 0.20),
                                  ),
                                ),
                                child: Icon(
                                  Icons.sync_rounded,
                                  size: 44,
                                  color: accentColor,
                                ),
                              ),
                            ),
                          ),
                        )
                        .animate(onPlay: (c) => c.repeat())
                        .rotate(duration: Duration(milliseconds: (3600 / _logoRotationMultiplier).round())),

                        const SizedBox(height: 32),

                        // ─── Premium Text Logo ───────────────────
                        Text(
                          'MIRA SYNC',
                          style: GoogleFonts.outfit(
                            fontSize: 22,
                            letterSpacing: 6,
                            fontWeight: FontWeight.w900,
                            color: AppTheme.textDark,
                            shadows: [
                              Shadow(
                                color: accentColor.withValues(alpha: 0.60),
                                blurRadius: 16,
                              ),
                            ],
                          ),
                        ).animate().fadeIn(duration: 600.ms).slideY(begin: 0.2, end: 0),

                        const SizedBox(height: 48),

                        // ─── State Loading Indicator / Error States ───
                        if (!_hasError) ...[
                          // Neon glow progress bar
                          Container(
                            height: 4,
                            width: 220,
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.08),
                              borderRadius: BorderRadius.circular(100),
                            ),
                            child: Stack(
                              children: [
                                AnimatedFractionallySizedBox(
                                  duration: const Duration(milliseconds: 400),
                                  curve: Curves.easeOutCubic,
                                  widthFactor: _getProgressFraction(),
                                  child: Container(
                                    decoration: BoxDecoration(
                                      borderRadius: BorderRadius.circular(100),
                                      gradient: LinearGradient(
                                        colors: [
                                          accentColor,
                                          AppTheme.connectingBlue,
                                        ],
                                      ),
                                      boxShadow: AppTheme.glowShadow(accentColor.withValues(alpha: 0.4)),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 20),
                          // Custom animated text switcher
                          SizedBox(
                            height: 20,
                            child: AnimatedSwitcher(
                              duration: const Duration(milliseconds: 300),
                              transitionBuilder: (child, anim) => FadeTransition(
                                opacity: anim,
                                child: SlideTransition(
                                  position: anim.drive(
                                    Tween<Offset>(
                                      begin: const Offset(0, 0.2),
                                      end: Offset.zero,
                                    ),
                                  ),
                                  child: child,
                                ),
                              ),
                              child: Text(
                                _statusMessage,
                                key: ValueKey(_statusMessage),
                                style: GoogleFonts.outfit(
                                  fontSize: 12,
                                  color: AppTheme.textDarkMuted,
                                  fontWeight: FontWeight.w500,
                                ),
                                textAlign: TextAlign.center,
                              ),
                            ),
                          ),
                        ] else ...[
                          // Error Display with futuristic glowing red theme
                          Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: AppTheme.errorRed.withValues(alpha: 0.08),
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(
                                color: AppTheme.errorRed.withValues(alpha: 0.25),
                                width: 1,
                              ),
                            ),
                            child: Row(
                              children: [
                                const Icon(Icons.error_outline_rounded, color: AppTheme.errorRed, size: 20),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    'Initialization Failed',
                                    style: GoogleFonts.outfit(
                                      color: AppTheme.errorRed,
                                      fontSize: 12,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 12),
                          Text(
                            _errorMessage,
                            style: GoogleFonts.outfit(
                              color: AppTheme.textDarkMuted,
                              fontSize: 11,
                            ),
                            textAlign: TextAlign.center,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                          const SizedBox(height: 24),
                          GlassButton(
                            label: 'Retry',
                            icon: Icons.refresh_rounded,
                            isDestructive: true,
                            isPrimary: false,
                            onPressed: () {
                              setState(() {
                                _hasError = false;
                              });
                              _bootApp();
                            },
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
