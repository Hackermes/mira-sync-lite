import 'dart:io';
import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:flutter_animate/flutter_animate.dart';
import '../../core/storage/local_storage.dart';
import '../../core/logging/logger.dart';
import '../../core/networking/background_service_manager.dart';
import '../../core/networking/http_server_manager.dart';
import '../../core/websocket/websocket_manager.dart';
import '../../core/clipboard/clipboard_manager.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/glass_components.dart';
import '../../core/updates/update_provider.dart';
import '../../core/updates/update_dialog.dart';
import '../../features/pairing/pairing_provider.dart';
import '../../features/pairing/connection_state_provider.dart';
import '../../features/settings/settings_provider.dart';
import '../../features/files/transfer_queue_provider.dart';
import '../../features/files/file_transfer_manager.dart';
import '../../features/text_share/text_share_screen.dart';
import '../../features/history/history_screen.dart';
import 'package:file_picker/file_picker.dart';
import 'package:desktop_drop/desktop_drop.dart';
import 'package:package_info_plus/package_info_plus.dart';

// ─── Shell ────────────────────────────────────────────────────────────────────
class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});
  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen>
    with WidgetsBindingObserver, TickerProviderStateMixin {
  int _selectedIndex = 0;
  final TextEditingController _deviceNameCtrl = TextEditingController();
  late final AnimationController _bgCtrl;
  late final AnimationController _logoCtrl;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    FileTransferManager.instance.onDownloadDirectoryPrompt = _showDownloadDirectoryPromptDialog;
    _bgCtrl = AnimationController(vsync: this, duration: const Duration(seconds: 12))..repeat(reverse: true);
    _logoCtrl = AnimationController(vsync: this, duration: const Duration(seconds: 3))..repeat(reverse: true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _broadcastState('active');
      _checkUpdatesStartup();
      _checkAndShowPermissionsWizard();
      _checkBatteryOptimizations();
    });
    WebSocketManager.instance.connectionStateStream.listen((_) {
      if (mounted) setState(() {});
    });
  }

  Future<void> _checkAndShowPermissionsWizard() async {
    if (!Platform.isAndroid) return;
    
    // Check statuses
    final cameraGranted = await Permission.camera.isGranted;
    final notificationGranted = await Permission.notification.isGranted;
    final smsGranted = await Permission.sms.isGranted;
    final storageGranted = await Permission.manageExternalStorage.isGranted;

    if (!cameraGranted || !notificationGranted || !smsGranted || !storageGranted) {
      if (!mounted) return;
      _showPermissionsWizardDialog(
        camera: cameraGranted,
        notification: notificationGranted,
        sms: smsGranted,
        storage: storageGranted,
      );
    }
  }

  void _showPermissionsWizardDialog({
    required bool camera,
    required bool notification,
    required bool sms,
    required bool storage,
  }) {
    showDialog(
      context: context,
      barrierDismissible: false,
      barrierColor: Colors.black.withOpacity(0.70),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (context, setState) {
            final isDark = AppTheme.isDark(context);
            final baseColor = isDark
                ? Colors.black.withOpacity(0.80)
                : Colors.white.withOpacity(0.92);
            final borderColor = isDark
                ? Colors.white.withOpacity(0.12)
                : Colors.black.withOpacity(0.08);

            return BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Material(
                    color: Colors.transparent,
                    child: Container(
                      constraints: const BoxConstraints(maxWidth: 440),
                      decoration: BoxDecoration(
                        color: baseColor,
                        borderRadius: BorderRadius.circular(28),
                        border: Border.all(color: borderColor, width: 1.5),
                        boxShadow: isDark
                            ? AppTheme.shadowDark(AppTheme.accent)
                            : AppTheme.shadowLight(AppTheme.accent),
                      ),
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              Container(
                                width: 44,
                                height: 44,
                                decoration: BoxDecoration(
                                  color: AppTheme.accent.withOpacity(0.12),
                                  borderRadius: BorderRadius.circular(14),
                                  border: Border.all(color: AppTheme.accent.withOpacity(0.3), width: 1),
                                  boxShadow: AppTheme.glowShadow(AppTheme.accent.withOpacity(0.15)),
                                ),
                                child: Icon(Icons.gpp_maybe_rounded, color: AppTheme.accent, size: 22),
                              ),
                              const SizedBox(width: 16),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'PERMISSIONS REQUIRED',
                                      style: GoogleFonts.outfit(
                                        fontSize: 10,
                                        fontWeight: FontWeight.w800,
                                        color: AppTheme.accent,
                                        letterSpacing: 2,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      'Welcome to Mira Sync',
                                      style: GoogleFonts.outfit(
                                        fontSize: 18,
                                        fontWeight: FontWeight.w700,
                                        color: isDark ? AppTheme.textDark : AppTheme.textLight,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 18),
                          Text(
                            'To operate without speed restrictions, automatically intercept verification codes, and synchronize your clipboard in the background, please grant these permissions:',
                            style: TextStyle(
                              fontSize: 13,
                              height: 1.5,
                              color: isDark ? AppTheme.textDarkMuted : AppTheme.textLightMuted,
                            ),
                          ),
                          const SizedBox(height: 20),
                          
                          // Permission Item 1: Storage
                          _buildWizardItem(
                            isDark: isDark,
                            title: 'All Files Storage Access',
                            desc: 'Save incoming file transfers directly to your Downloads gallery folder.',
                            icon: Icons.folder_open_rounded,
                            granted: storage,
                            onRequest: () async {
                              final res = await Permission.manageExternalStorage.request();
                              setState(() { storage = res.isGranted; });
                            },
                          ),
                          const SizedBox(height: 12),

                          // Permission Item 2: Camera
                          _buildWizardItem(
                            isDark: isDark,
                            title: 'Camera Permission',
                            desc: 'Quick MacBook pairing scanner using system camera.',
                            icon: Icons.camera_alt_rounded,
                            granted: camera,
                            onRequest: () async {
                              final res = await Permission.camera.request();
                              setState(() { camera = res.isGranted; });
                            },
                          ),
                          const SizedBox(height: 12),

                          // Permission Item 3: SMS Interceptor
                          _buildWizardItem(
                            isDark: isDark,
                            title: 'SMS OTP Interceptor',
                            desc: 'Extract and sync security verification codes to clipboard.',
                            icon: Icons.sms_rounded,
                            granted: sms,
                            onRequest: () async {
                              final res = await Permission.sms.request();
                              setState(() { sms = res.isGranted; });
                            },
                          ),
                          const SizedBox(height: 12),

                          // Permission Item 4: Notifications
                          _buildWizardItem(
                            isDark: isDark,
                            title: 'System Notifications',
                            desc: 'Keeps background TCP synchronization channels active.',
                            icon: Icons.notifications_active_rounded,
                            granted: notification,
                            onRequest: () async {
                              final res = await Permission.notification.request();
                              setState(() { notification = res.isGranted; });
                            },
                          ),
                          const SizedBox(height: 24),

                          Row(
                            mainAxisAlignment: MainAxisAlignment.end,
                            children: [
                              TextButton(
                                onPressed: () => Navigator.of(ctx).pop(),
                                child: Text(
                                  'Skip for Now',
                                  style: TextStyle(
                                    color: isDark ? AppTheme.textDarkMuted : AppTheme.textLightMuted,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 14),
                              GlassButton(
                                label: (storage && camera && sms && notification) ? 'Let\'s Sync!' : 'Grant All Upfront',
                                isPrimary: true,
                                icon: Icons.done_all_rounded,
                                onPressed: () async {
                                  if (storage && camera && sms && notification) {
                                    Navigator.of(ctx).pop();
                                    return;
                                  }
                                  
                                  // Request remaining sequentially
                                  if (!storage) {
                                    final res = await Permission.manageExternalStorage.request();
                                    setState(() { storage = res.isGranted; });
                                  }
                                  if (!camera) {
                                    final res = await Permission.camera.request();
                                    setState(() { camera = res.isGranted; });
                                  }
                                  if (!sms) {
                                    final res = await Permission.sms.request();
                                    setState(() { sms = res.isGranted; });
                                  }
                                  if (!notification) {
                                    final res = await Permission.notification.request();
                                    setState(() { notification = res.isGranted; });
                                  }

                                  if (storage && camera && sms && notification) {
                                    Navigator.of(ctx).pop();
                                  }
                                },
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildWizardItem({
    required bool isDark,
    required String title,
    required String desc,
    required IconData icon,
    required bool granted,
    required VoidCallback onRequest,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: (isDark ? Colors.white : Colors.black).withOpacity(0.03),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: (isDark ? Colors.white : Colors.black).withOpacity(0.05),
        ),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: (granted ? AppTheme.successGreen : AppTheme.accent).withOpacity(0.10),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(
              icon,
              color: granted ? AppTheme.successGreen : AppTheme.accent,
              size: 20,
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: isDark ? AppTheme.textDark : AppTheme.textLight,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  desc,
                  style: TextStyle(
                    fontSize: 11,
                    color: isDark ? AppTheme.textDarkMuted : AppTheme.textLightMuted,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          granted
              ? Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: AppTheme.successGreen.withOpacity(0.12),
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: AppTheme.successGreen.withOpacity(0.2)),
                  ),
                  child: Text(
                    'Granted',
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.bold,
                      color: AppTheme.successGreen,
                    ),
                  ),
                )
              : GlassButton(
                  label: 'Grant',
                  isPrimary: false,
                  onPressed: onRequest,
                ),
        ],
      ),
    );
  }

  Future<void> _checkBatteryOptimizations() async {
    if (!Platform.isAndroid) return;
    
    // Wait for the app to stabilize
    await Future.delayed(const Duration(seconds: 2));
    if (!mounted) return;

    final isIgnoring = await BackgroundServiceManager.instance.isIgnoringBatteryOptimizations();
    if (!isIgnoring && mounted) {
      _showBatteryExemptionDialog();
    }
  }

  void _showBatteryExemptionDialog() {
    showDialog(
      context: context,
      barrierDismissible: false,
      barrierColor: Colors.black.withValues(alpha: 0.65),
      builder: (ctx) {
        final isDark = AppTheme.isDark(ctx);
        final baseColor = isDark
            ? Colors.black.withValues(alpha: 0.75)
            : Colors.white.withValues(alpha: 0.90);
        final borderColor = isDark
            ? Colors.white.withValues(alpha: 0.10)
            : Colors.black.withValues(alpha: 0.08);

        return BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(AppTheme.sp24),
              child: Material(
                color: Colors.transparent,
                child: Container(
                  constraints: const BoxConstraints(maxWidth: 420),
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
                      Row(
                        children: [
                          Container(
                            width: 44,
                            height: 44,
                            decoration: BoxDecoration(
                              color: AppTheme.warningAmber.withValues(alpha: 0.15),
                              borderRadius: BorderRadius.circular(AppTheme.r12),
                              border: Border.all(color: AppTheme.warningAmber.withValues(alpha: 0.3), width: 1),
                              boxShadow: AppTheme.glowShadow(AppTheme.warningAmber.withValues(alpha: 0.2)),
                            ),
                            child: const Icon(Icons.battery_alert_rounded, color: AppTheme.warningAmber, size: 22),
                          ),
                          const SizedBox(width: AppTheme.sp16),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'BACKGROUND SYNC',
                                  style: GoogleFonts.outfit(
                                    fontSize: 10,
                                    fontWeight: FontWeight.w800,
                                    color: AppTheme.warningAmber,
                                    letterSpacing: 2,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  'Enable Battery Exemption',
                                  style: GoogleFonts.outfit(
                                    fontSize: 18,
                                    fontWeight: FontWeight.w700,
                                    color: isDark ? AppTheme.textDark : AppTheme.textLight,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: AppTheme.sp16),
                      Text(
                        'To keep clipboard sharing and P2P connection synchronization running instantly while your phone is locked or screen is off, Android requires Mira Sync to be exempted from battery optimizations.',
                        style: GoogleFonts.outfit(
                          fontSize: 13,
                          height: 1.5,
                          color: isDark ? AppTheme.textDark : AppTheme.textLight,
                        ),
                      ),
                      const SizedBox(height: AppTheme.sp24),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          TextButton(
                            onPressed: () => Navigator.of(ctx).pop(),
                            child: Text(
                              'Ignore',
                              style: GoogleFonts.outfit(
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                                color: isDark ? AppTheme.textDarkMuted : AppTheme.textLightMuted,
                              ),
                            ),
                          ),
                          const SizedBox(width: AppTheme.sp16),
                          GlassButton(
                            label: 'Exempt Now',
                            icon: Icons.bolt_rounded,
                            onPressed: () async {
                              await BackgroundServiceManager.instance.requestIgnoreBatteryOptimizations();
                              if (ctx.mounted) Navigator.of(ctx).pop();
                            },
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Future<void> _checkUpdatesStartup() async {
    await Future.delayed(const Duration(seconds: 4));
    
    if (!mounted) return;
    
    final settings = ref.read(settingsProvider);
    if (settings != null && !settings.isAutoUpdate) return;
    
    // Safety check: Never interrupt active/pending transfers
    final queue = ref.read(transferQueueProvider);
    final hasActive = queue.values.any((t) =>
        t.status == TransferStatus.transferring ||
        t.status == TransferStatus.pending);
    if (hasActive) return;

    final info = await ref.read(updateProvider.notifier).checkForUpdate();
    
    if (!mounted || info == null || !info.isUpdateAvailable) return;

    // Double check: No active transfers started while we were checking GitHub API
    final queueNow = ref.read(transferQueueProvider);
    final hasActiveNow = queueNow.values.any((t) =>
        t.status == TransferStatus.transferring ||
        t.status == TransferStatus.pending);
    if (hasActiveNow) return;

    showDialog(
      context: context,
      barrierDismissible: true,
      barrierColor: Colors.black.withValues(alpha: 0.60),
      builder: (_) => UpdateDialog(info: info),
    );
  }

  @override
  void dispose() {
    FileTransferManager.instance.onDownloadDirectoryPrompt = null;
    WidgetsBinding.instance.removeObserver(this);
    _bgCtrl.dispose();
    _logoCtrl.dispose();
    _deviceNameCtrl.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.resumed) {
      _broadcastState('active');
      // Force clipboard sync check when returning from background
      ClipboardManager.instance.forceCheck();
    } else {
      _broadcastState('background');
    }
  }

  void _broadcastState(String state) {
    WebSocketManager.instance.broadcastPacket({'type': 'peer_state', 'state': state});
  }

  Future<String?> _showDownloadDirectoryPromptDialog(String fileName) async {
    String? resultPath;
    bool rememberChoice = true;

    final defaultDir = await LocalStorage.instance.getDefaultDownloadsDirectory();
    if (!mounted) return null;

    await showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setState) {
          final isDark = AppTheme.isDark(context);
          return Dialog(
            backgroundColor: Colors.transparent,
            child: Container(
              width: 380,
              padding: const EdgeInsets.all(28),
              decoration: BoxDecoration(
                color: isDark ? AppTheme.cardDark : AppTheme.cardLight,
                borderRadius: BorderRadius.circular(AppTheme.r24),
                border: Border.all(color: AppTheme.accent.withValues(alpha: 0.25)),
                boxShadow: AppTheme.glowShadow(AppTheme.accent),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      MiraAvatar(icon: Icons.folder_open_rounded, color: AppTheme.accent, size: 40),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Save Location',
                              style: GoogleFonts.outfit(
                                fontSize: 18,
                                fontWeight: FontWeight.w700,
                                color: isDark ? AppTheme.textDark : AppTheme.textLight,
                              ),
                            ),
                            Text(
                              'Choose where to save received files',
                              style: TextStyle(
                                fontSize: 12,
                                color: isDark ? AppTheme.textDarkMuted : AppTheme.textLightMuted,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 20),
                  Text(
                    'Incoming File: $fileName',
                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'This is the first time you are receiving a file. Please pick a destination folder:',
                    style: TextStyle(
                      fontSize: 13,
                      color: isDark ? AppTheme.textDarkMuted : AppTheme.textLightMuted,
                    ),
                  ),
                  const SizedBox(height: 20),
                  
                  // Use Default Button
                  GlassButton(
                    label: 'Use Default downloads folder',
                    width: double.infinity,
                    isPrimary: true,
                    onPressed: () async {
                      try {
                        final dir = Directory(defaultDir);
                        if (!await dir.exists()) {
                          await dir.create(recursive: true);
                        }
                        final testFile = File('$defaultDir/.write_test');
                        await testFile.writeAsString('test');
                        await testFile.delete();

                        resultPath = defaultDir;
                        if (ctx.mounted) Navigator.pop(ctx);
                      } catch (e) {
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                            content: Text('Default folder is not writable ($e). Please choose a custom folder.'),
                            backgroundColor: AppTheme.errorRed,
                          ));
                        }
                      }
                    },
                  ),
                  const SizedBox(height: 10),
                  
                  // Choose Custom Button
                  GlassButton(
                    label: 'Choose Custom Folder...',
                    width: double.infinity,
                    isPrimary: false,
                    onPressed: () async {
                      try {
                        final path = await FilePicker.platform.getDirectoryPath();
                        if (path != null) {
                          final dir = Directory(path);
                          if (!await dir.exists()) {
                            await dir.create(recursive: true);
                          }
                          final testFile = File('$path/.write_test');
                          await testFile.writeAsString('test');
                          await testFile.delete();

                          resultPath = path;
                          if (ctx.mounted) Navigator.pop(ctx);
                        }
                      } catch (e) {
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                            content: Text('Selected folder is not writable ($e). Please pick another folder.'),
                            backgroundColor: AppTheme.errorRed,
                          ));
                        }
                      }
                    },
                  ),
                  const SizedBox(height: 18),
                  
                  // Remember Choice Checkbox
                  Row(
                    children: [
                      Checkbox(
                        value: rememberChoice,
                        activeColor: AppTheme.accent,
                        onChanged: (val) {
                          if (val != null) {
                            setState(() {
                              rememberChoice = val;
                            });
                          }
                        },
                      ),
                      Expanded(
                        child: Text(
                          'Remember my choice (don\'t ask again)',
                          style: TextStyle(
                            fontSize: 12,
                            color: isDark ? AppTheme.textDarkMuted : AppTheme.textLightMuted,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 20),
                  
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      TextButton(
                        onPressed: () {
                          resultPath = null;
                          Navigator.pop(ctx);
                        },
                        child: Text(
                          'Cancel Transfer',
                          style: TextStyle(color: AppTheme.errorRed, fontWeight: FontWeight.bold),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );

    if (resultPath != null) {
      await ref.read(settingsProvider.notifier).updateDownloadDirectory(
        resultPath!,
        configured: rememberChoice,
      );
    }

    return resultPath;
  }

  void _showApprovalDialog(PendingPairingRequest req) {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => _PairingApprovalDialog(request: req, ref: ref),
    );
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.of(context).size;
    final isDesktop = size.width > 750;

    ref.listen<DesktopPairingState>(desktopPairingProvider, (_, state) {
      if (state.pendingRequest != null) _showApprovalDialog(state.pendingRequest!);
    });

    final pages = [
      _DashboardPage(
        isDesktop: isDesktop,
        onGenerateQr: () => _showQrGeneratorSheet(context),
        onScanQr: () => _showQrScannerSheet(context),
      ),
      const TextShareScreen(),
      const TransferHistoryScreen(),
      _SettingsPage(nameCtrl: _deviceNameCtrl),
    ];

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: AppTheme.isDark(context)
          ? SystemUiOverlayStyle.light
          : SystemUiOverlayStyle.dark,
      child: Scaffold(
        backgroundColor: Theme.of(context).scaffoldBackgroundColor,
        body: isDesktop
            ? Row(children: [
                _GlassSidebar(
                  selected: _selectedIndex,
                  onSelect: (i) => setState(() => _selectedIndex = i),
                ),
                Expanded(child: pages[_selectedIndex]),
              ])
            : Column(children: [
                Expanded(child: pages[_selectedIndex]),
                _MobileNavBar(
                  selected: _selectedIndex,
                  onSelect: (i) => setState(() => _selectedIndex = i),
                ),
              ]),
      ),
    );
  }

  // ── Modals ──────────────────────────────────────────────────────
  void _showQrGeneratorSheet(BuildContext ctx) {
    ref.read(desktopPairingProvider.notifier).startPairingProcess();
    showDialog(
      context: ctx,
      barrierDismissible: false,
      builder: (_) => Consumer(builder: (context, ref, _) {
        final s = ref.watch(desktopPairingProvider);
        return _QrGeneratorDialog(state: s, onClose: () {
          ref.read(desktopPairingProvider.notifier).stopPairing();
          Navigator.pop(context);
        });
      }),
    );
  }

  void _showQrScannerSheet(BuildContext ctx) {
    showModalBottomSheet(
      context: ctx,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => Consumer(builder: (context, ref, _) =>
          _QrScannerSheet(ref: ref, parentCtx: ctx)),
    );
  }
}

// ─── Glass Sidebar (Desktop) ─────────────────────────────────────────────────
class _GlassSidebar extends StatefulWidget {
  final int selected;
  final ValueChanged<int> onSelect;
  const _GlassSidebar({required this.selected, required this.onSelect});
  @override
  State<_GlassSidebar> createState() => _GlassSidebarState();
}

class _GlassSidebarState extends State<_GlassSidebar> {
  static const _items = [
    (Icons.dashboard_outlined, Icons.dashboard_rounded, 'Dashboard'),
    (Icons.text_snippet_outlined, Icons.text_snippet_rounded, 'Text Share'),
    (Icons.history_rounded, Icons.history_rounded, 'History'),
    (Icons.settings_outlined, Icons.settings_rounded, 'Settings'),
  ];

  @override
  Widget build(BuildContext context) {
    final isDark = AppTheme.isDark(context);
    return Container(
      width: 72,
      color: isDark ? AppTheme.bgDark0 : AppTheme.bgLight1,
      child: Column(children: [
        // Top inset + logo
        SizedBox(height: MediaQuery.of(context).padding.top + 20),
        _AnimatedLogo(),
        const SizedBox(height: 32),
        // Nav items
        ..._items.asMap().entries.map((e) {
          final idx = e.key;
          final item = e.value;
          final selected = widget.selected == idx;
          return _SidebarItem(
            icon: item.$1,
            activeIcon: item.$2,
            label: item.$3,
            selected: selected,
            onTap: () => widget.onSelect(idx),
          );
        }),
        const Spacer(),
        // Connection status dot
        _ServerDot(),
        const SizedBox(height: 20),
      ]),
    );
  }
}

class _AnimatedLogo extends StatefulWidget {
  @override
  State<_AnimatedLogo> createState() => _AnimatedLogoState();
}

class _AnimatedLogoState extends State<_AnimatedLogo> with SingleTickerProviderStateMixin {
  late AnimationController _ctrl;
  late Animation<double> _pulse;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(vsync: this, duration: const Duration(seconds: 3))..repeat(reverse: true);
    _pulse = Tween<double>(begin: 1.0, end: 1.08).animate(CurvedAnimation(parent: _ctrl, curve: Curves.easeInOut));
  }
  @override void dispose() { _ctrl.dispose(); super.dispose(); }

  @override
  Widget build(BuildContext context) {
    return ScaleTransition(
      scale: _pulse,
      child: Container(
        width: 44, height: 44,
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: [AppTheme.accentDim, AppTheme.accent, AppTheme.accentGlow],
            begin: Alignment.topLeft, end: Alignment.bottomRight,
          ),
          borderRadius: BorderRadius.circular(14),
          boxShadow: AppTheme.glowShadow(AppTheme.accent),
        ),
        child: const Icon(Icons.sync_rounded, color: Colors.white, size: 24),
      ),
    );
  }
}

class _SidebarItem extends StatefulWidget {
  final IconData icon, activeIcon;
  final String label;
  final bool selected;
  final VoidCallback onTap;
  const _SidebarItem({required this.icon, required this.activeIcon, required this.label, required this.selected, required this.onTap});
  @override State<_SidebarItem> createState() => _SidebarItemState();
}

class _SidebarItemState extends State<_SidebarItem> with SingleTickerProviderStateMixin {
  late AnimationController _ctrl;
  late Animation<double> _scale;
  bool _hovered = false;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(vsync: this, duration: const Duration(milliseconds: 120));
    _scale = Tween<double>(begin: 1.0, end: 0.9).animate(CurvedAnimation(parent: _ctrl, curve: Curves.easeOut));
  }
  @override void dispose() { _ctrl.dispose(); super.dispose(); }

  @override
  Widget build(BuildContext context) {
    final isDark = AppTheme.isDark(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      child: Tooltip(
        message: widget.label,
        preferBelow: false,
        child: MouseRegion(
          onEnter: (_) => setState(() => _hovered = true),
          onExit: (_) => setState(() => _hovered = false),
          child: GestureDetector(
            onTapDown: (_) => _ctrl.forward(),
            onTapUp: (_) { _ctrl.reverse(); widget.onTap(); },
            onTapCancel: () => _ctrl.reverse(),
            child: ScaleTransition(
              scale: _scale,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                width: 52, height: 52,
                decoration: BoxDecoration(
                  color: widget.selected
                      ? AppTheme.accent.withValues(alpha: 0.18)
                      : _hovered
                          ? (isDark ? Colors.white.withValues(alpha: 0.05) : Colors.black.withValues(alpha: 0.04))
                          : Colors.transparent,
                  borderRadius: BorderRadius.circular(14),
                  border: widget.selected
                      ? Border.all(color: AppTheme.accent.withValues(alpha: 0.3), width: 1)
                      : null,
                ),
                child: Icon(
                  widget.selected ? widget.activeIcon : widget.icon,
                  color: widget.selected ? AppTheme.accent : (isDark ? AppTheme.textDarkMuted : AppTheme.textLightMuted),
                  size: 22,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ServerDot extends StatefulWidget {
  @override State<_ServerDot> createState() => _ServerDotState();
}
class _ServerDotState extends State<_ServerDot> with SingleTickerProviderStateMixin {
  late AnimationController _ctrl;
  late Animation<double> _anim;
  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(vsync: this, duration: const Duration(milliseconds: 1200))..repeat(reverse: true);
    _anim = Tween<double>(begin: 0.4, end: 1.0).animate(CurvedAnimation(parent: _ctrl, curve: Curves.easeInOut));
  }
  @override void dispose() { _ctrl.dispose(); super.dispose(); }

  @override
  Widget build(BuildContext context) {
    final running = HttpServerManager.instance.isRunning;
    final color = running ? AppTheme.successGreen : AppTheme.errorRed;
    return Tooltip(
      message: running ? 'Server Online' : 'Server Offline',
      child: FadeTransition(
        opacity: running ? _anim : const AlwaysStoppedAnimation(1.0),
        child: Container(width: 8, height: 8,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle,
                boxShadow: [BoxShadow(color: color.withValues(alpha: 0.5), blurRadius: 6)])),
      ),
    );
  }
}

// ─── Mobile Nav Bar ──────────────────────────────────────────────────────────
class _MobileNavBar extends StatelessWidget {
  final int selected;
  final ValueChanged<int> onSelect;
  const _MobileNavBar({required this.selected, required this.onSelect});

  @override
  Widget build(BuildContext context) {
    final isDark = AppTheme.isDark(context);
    return ClipRect(
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
        child: Container(
          decoration: BoxDecoration(
            color: isDark
                ? AppTheme.bgDark0.withValues(alpha: 0.85)
                : AppTheme.bgLight1.withValues(alpha: 0.88),
            border: Border(top: BorderSide(
              color: isDark ? Colors.white.withValues(alpha: 0.08) : Colors.black.withValues(alpha: 0.06),
              width: 1,
            )),
          ),
          child: SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceAround,
                children: [
                  _NavBarItem(icon: Icons.dashboard_outlined, activeIcon: Icons.dashboard_rounded, label: 'Dashboard', selected: selected == 0, onTap: () => onSelect(0)),
                  _NavBarItem(icon: Icons.text_snippet_outlined, activeIcon: Icons.text_snippet_rounded, label: 'Text', selected: selected == 1, onTap: () => onSelect(1)),
                  _NavBarItem(icon: Icons.history_rounded, activeIcon: Icons.history_rounded, label: 'History', selected: selected == 2, onTap: () => onSelect(2)),
                  _NavBarItem(icon: Icons.settings_outlined, activeIcon: Icons.settings_rounded, label: 'Settings', selected: selected == 3, onTap: () => onSelect(3)),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _NavBarItem extends StatefulWidget {
  final IconData icon, activeIcon;
  final String label;
  final bool selected;
  final VoidCallback onTap;
  const _NavBarItem({required this.icon, required this.activeIcon, required this.label, required this.selected, required this.onTap});
  @override State<_NavBarItem> createState() => _NavBarItemState();
}

class _NavBarItemState extends State<_NavBarItem> with SingleTickerProviderStateMixin {
  late AnimationController _ctrl;
  late Animation<double> _scale;
  @override void initState() {
    super.initState();
    _ctrl = AnimationController(vsync: this, duration: const Duration(milliseconds: 100));
    _scale = Tween<double>(begin: 1.0, end: 0.88).animate(CurvedAnimation(parent: _ctrl, curve: Curves.easeOut));
  }
  @override void dispose() { _ctrl.dispose(); super.dispose(); }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTapDown: (_) => _ctrl.forward(),
      onTapUp: (_) { _ctrl.reverse(); widget.onTap(); },
      onTapCancel: () => _ctrl.reverse(),
      child: ScaleTransition(
        scale: _scale,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          decoration: BoxDecoration(
            color: widget.selected ? AppTheme.accent.withValues(alpha: 0.15) : Colors.transparent,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Icon(widget.selected ? widget.activeIcon : widget.icon,
                color: widget.selected ? AppTheme.accent : AppTheme.textDarkMuted, size: 22),
            const SizedBox(height: 3),
            Text(widget.label,
                style: TextStyle(
                    fontSize: 10, fontWeight: FontWeight.w600,
                    color: widget.selected ? AppTheme.accent : AppTheme.textDarkMuted)),
          ]),
        ),
      ),
    );
  }
}

// ─── Dashboard Page ───────────────────────────────────────────────────────────
// ─── Dashboard Page ───────────────────────────────────────────────────────────
class _DashboardPage extends ConsumerStatefulWidget {
  final bool isDesktop;
  final VoidCallback onGenerateQr;
  final VoidCallback onScanQr;
  const _DashboardPage({required this.isDesktop, required this.onGenerateQr, required this.onScanQr});

  @override
  ConsumerState<_DashboardPage> createState() => _DashboardPageState();
}

class _DashboardPageState extends ConsumerState<_DashboardPage> {
  bool _isDragging = false;

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(settingsProvider);
    final peers = ref.watch(connectionStateProvider);
    final queue = ref.watch(transferQueueProvider);
    final clipEnabled = settings?.isAutoClipboardSync ?? false;
    final isDark = AppTheme.isDark(context);

    // Get first active or background connected peer to target for sending
    String? activePeerId;
    for (final entry in peers.entries) {
      if (entry.value.connectionState == DeviceConnectionState.active ||
          entry.value.connectionState == DeviceConnectionState.background) {
        activePeerId = entry.key;
        break;
      }
    }

    Widget content = CustomScrollView(
      physics: const BouncingScrollPhysics(),
      slivers: [
        // ── App Bar ──────────────────────────────────────────────
        SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsets.only(
              top: widget.isDesktop ? 24 : MediaQuery.of(context).padding.top + 16,
              left: 24, right: 24, bottom: 8,
            ),
            child: Row(children: [
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('MIRA SYNC',
                    style: GoogleFonts.outfit(
                        fontSize: 11, fontWeight: FontWeight.w800,
                        color: AppTheme.accent, letterSpacing: 3)),
                Text('Dashboard',
                    style: GoogleFonts.outfit(
                        fontSize: 26, fontWeight: FontWeight.w700,
                        color: isDark ? AppTheme.textDark : AppTheme.textLight)),
              ]),
              const Spacer(),
              _ServerBadge(),
            ]),
          ).animate().fadeIn(duration: 400.ms).slideY(begin: -0.1, end: 0),
        ),

        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          sliver: SliverList(
            delegate: SliverChildListDelegate([
              // ── Permission Banner ──────────────────────────────
              const _AndroidStoragePermissionBanner(),

              // ── My Device Card ─────────────────────────────────
              _MyDeviceCard(settings: settings, isDesktop: widget.isDesktop),
              const SizedBox(height: 20),

              // ── Quick Actions ──────────────────────────────────
              if (widget.isDesktop)
                Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Expanded(child: _PairingCard(onGenerateQr: widget.onGenerateQr, onScanQr: widget.onScanQr)),
                  const SizedBox(width: 16),
                  Expanded(child: _ClipboardCard(enabled: clipEnabled, ref: ref)),
                ])
              else ...[
                _PairingCard(onGenerateQr: widget.onGenerateQr, onScanQr: widget.onScanQr),
                const SizedBox(height: 16),
                _ClipboardCard(enabled: clipEnabled, ref: ref),
              ],
              const SizedBox(height: 16),

              // ── Send + Receive ──────────────────────────────────
              if (widget.isDesktop)
                Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Expanded(child: _SendCard(activePeerId: activePeerId, peers: peers)),
                  const SizedBox(width: 16),
                  Expanded(child: const _ReceiveCard()),
                ])
              else ...[
                _SendCard(activePeerId: activePeerId, peers: peers),
                const SizedBox(height: 16),
                const _ReceiveCard(),
              ],
              const SizedBox(height: 20),

              // ── Peers + Transfers ──────────────────────────────
              if (widget.isDesktop)
                Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Expanded(child: _PeersCard(peers: peers, ref: ref)),
                  const SizedBox(width: 16),
                  Expanded(child: _TransferQueueCard(queue: queue, ref: ref)),
                ])
              else ...[
                _PeersCard(peers: peers, ref: ref),
                const SizedBox(height: 16),
                _TransferQueueCard(queue: queue, ref: ref),
              ],

              const SizedBox(height: 24),
            ]),
          ),
        ),
      ],
    );

    if (_isDragging) {
      content = Stack(
        children: [
          content,
          Positioned.fill(
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 8, sigmaY: 8),
              child: Container(
                color: AppTheme.accent.withValues(alpha: 0.15),
                child: Center(
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
                    decoration: BoxDecoration(
                      color: isDark ? AppTheme.cardDark : AppTheme.cardLight,
                      borderRadius: BorderRadius.circular(AppTheme.r20),
                      border: Border.all(color: AppTheme.accent, width: 2),
                      boxShadow: AppTheme.glowShadow(AppTheme.accent),
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.drive_folder_upload_rounded, color: AppTheme.accent, size: 48),
                        const SizedBox(height: 12),
                        Text(
                          'Drop Files to Sync Instantly',
                          style: GoogleFonts.outfit(fontSize: 16, fontWeight: FontWeight.bold, color: isDark ? AppTheme.textDark : AppTheme.textLight),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          activePeerId != null
                              ? 'Sending to ${peers[activePeerId]?.device.customName}'
                              : 'Connect a device to sync files',
                          style: TextStyle(fontSize: 12, color: isDark ? AppTheme.textDarkMuted : AppTheme.textLightMuted),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      );
    }

    return DropTarget(
      onDragEntered: (detail) {
        setState(() => _isDragging = true);
      },
      onDragExited: (detail) {
        setState(() => _isDragging = false);
      },
      onDragDone: (detail) async {
        setState(() => _isDragging = false);
        if (activePeerId == null) {
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: const Text('No active paired device connected to receive files.'),
            backgroundColor: AppTheme.errorRed,
            behavior: SnackBarBehavior.floating,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          ));
          return;
        }

        final files = detail.files;
        if (files.isNotEmpty) {
          for (final file in files) {
            await FileTransferManager.instance.startUpload(activePeerId, file.path);
          }
          if (context.mounted) {
            ScaffoldMessenger.of(context).showSnackBar(SnackBar(
              content: Text('Starting synchronization of ${files.length} file${files.length == 1 ? '' : 's'}...'),
              backgroundColor: AppTheme.successGreen,
              behavior: SnackBarBehavior.floating,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ));
          }
        }
      },
      child: content,
    );
  }
}

// ── Send Card ───────────────────────────────────────────────────────────────
class _SendCard extends StatelessWidget {
  final String? activePeerId;
  final Map<String, DeviceStateInfo> peers;
  const _SendCard({required this.activePeerId, required this.peers});

  @override
  Widget build(BuildContext context) {
    final isDark = AppTheme.isDark(context);
    final hasTarget = activePeerId != null;
    final targetName = hasTarget ? peers[activePeerId]?.device.customName ?? 'Device' : null;

    return PressableCard(
      padding: const EdgeInsets.all(22),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          MiraAvatar(icon: Icons.upload_file_rounded, color: AppTheme.accent, size: 40),
          const SizedBox(width: 14),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Send Files',
                style: GoogleFonts.outfit(fontSize: 16, fontWeight: FontWeight.w700,
                    color: isDark ? AppTheme.textDark : AppTheme.textLight)),
            Text(hasTarget ? 'Sending to $targetName' : 'No device connected',
                style: TextStyle(fontSize: 12,
                    color: hasTarget
                        ? AppTheme.successGreen
                        : (isDark ? AppTheme.textDarkMuted : AppTheme.textLightMuted))),
          ])),
        ]),
        const SizedBox(height: 20),
        GlassButton(
          label: hasTarget ? 'Pick Files to Send' : 'Connect a Device First',
          icon: hasTarget ? Icons.folder_open_rounded : Icons.link_off_rounded,
          width: double.infinity,
          onPressed: hasTarget ? () => _pickAndSend(context) : null,
        ),
        if (Platform.isMacOS || Platform.isWindows) ...[
          const SizedBox(height: 10),
          Center(
            child: Text(
              hasTarget ? 'or drag & drop files anywhere on this window' : '',
              style: GoogleFonts.outfit(
                fontSize: 11,
                color: isDark ? AppTheme.textDarkMuted : AppTheme.textLightMuted,
              ),
            ),
          ),
        ],
      ]),
    ).animate().fadeIn(duration: 550.ms).slideY(begin: 0.06, end: 0);
  }

  Future<void> _pickAndSend(BuildContext context) async {
    if (activePeerId == null) return;
    try {
      final result = await FilePicker.platform.pickFiles(
        allowMultiple: true,
        allowCompression: false,
      );
      if (result != null && result.files.isNotEmpty) {
        for (final file in result.files) {
          if (file.path != null) {
            await FileTransferManager.instance.startUpload(activePeerId!, file.path!);
          }
        }
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text('Queued ${result.files.length} file${result.files.length == 1 ? '' : 's'} for transfer.'),
            backgroundColor: AppTheme.successGreen,
            behavior: SnackBarBehavior.floating,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          ));
        }
      }
    } catch (e) {
      AppLogger.instance.error('SendCard', 'File picking cancelled or failed: $e');
    }
  }
}

// ── Receive Card ─────────────────────────────────────────────────────────────
class _ReceiveCard extends StatelessWidget {
  const _ReceiveCard();

  @override
  Widget build(BuildContext context) {
    final isDark = AppTheme.isDark(context);
    return PressableCard(
      padding: const EdgeInsets.all(22),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          MiraAvatar(icon: Icons.download_for_offline_rounded, color: AppTheme.successGreen, size: 40),
          const SizedBox(width: 14),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Receive Files',
                style: GoogleFonts.outfit(fontSize: 16, fontWeight: FontWeight.w700,
                    color: isDark ? AppTheme.textDark : AppTheme.textLight)),
            Text('Local synchronization active',
                style: TextStyle(fontSize: 12, color: isDark ? AppTheme.textDarkMuted : AppTheme.textLightMuted)),
          ])),
        ]),
        const SizedBox(height: 20),
        GlassButton(
          label: 'Show Connection Info',
          icon: Icons.info_outline_rounded,
          width: double.infinity,
          onPressed: () {
            _showReceiveDialog(context);
          },
        ),
      ]),
    ).animate().fadeIn(duration: 550.ms).slideY(begin: 0.06, end: 0);
  }

  void _showReceiveDialog(BuildContext context) {
    showDialog(
      context: context,
      barrierDismissible: true,
      barrierColor: Colors.black.withValues(alpha: 0.65),
      builder: (ctx) {
        final isDark = AppTheme.isDark(ctx);
        final baseColor = isDark
            ? Colors.black.withValues(alpha: 0.75)
            : Colors.white.withValues(alpha: 0.90);
        final borderColor = isDark
            ? Colors.white.withValues(alpha: 0.10)
            : Colors.black.withValues(alpha: 0.08);

        final ip = HttpServerManager.instance.ipAddress;
        final port = HttpServerManager.instance.port;

        return BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(AppTheme.sp24),
              child: Material(
                color: Colors.transparent,
                child: Container(
                  constraints: const BoxConstraints(maxWidth: 420),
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
                      Row(
                        children: [
                          Container(
                            width: 44,
                            height: 44,
                            decoration: BoxDecoration(
                              color: AppTheme.successGreen.withValues(alpha: 0.15),
                              borderRadius: BorderRadius.circular(AppTheme.r12),
                              border: Border.all(color: AppTheme.successGreen.withValues(alpha: 0.3), width: 1),
                              boxShadow: AppTheme.glowShadow(AppTheme.successGreen.withValues(alpha: 0.2)),
                            ),
                            child: const Icon(Icons.download_for_offline_rounded, color: AppTheme.successGreen, size: 22),
                          ),
                          const SizedBox(width: AppTheme.sp16),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'RECEIVE MODE',
                                  style: GoogleFonts.outfit(
                                    fontSize: 10,
                                    fontWeight: FontWeight.w800,
                                    color: AppTheme.successGreen,
                                    letterSpacing: 2,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  'Ready to Receive Files',
                                  style: GoogleFonts.outfit(
                                    fontSize: 18,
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
                      Text(
                        'Your device is actively listening for incoming file transfers on your local Wi-Fi subnet.',
                        style: GoogleFonts.outfit(
                          fontSize: 13,
                          height: 1.4,
                          color: isDark ? AppTheme.textDark : AppTheme.textLight,
                        ),
                      ),
                      const SizedBox(height: AppTheme.sp16),
                      Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: isDark ? Colors.white.withValues(alpha: 0.04) : Colors.black.withValues(alpha: 0.03),
                          borderRadius: BorderRadius.circular(AppTheme.r12),
                        ),
                        child: Column(
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text('Local Address:', style: TextStyle(fontSize: 12, color: isDark ? AppTheme.textDarkMuted : AppTheme.textLightMuted)),
                                Text('$ip:$port', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: AppTheme.connectingBlue)),
                              ],
                            ),
                            const SizedBox(height: 8),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text('Receiver Status:', style: TextStyle(fontSize: 12, color: isDark ? AppTheme.textDarkMuted : AppTheme.textLightMuted)),
                                StatusPill(label: 'LISTENING', color: AppTheme.successGreen, pulsing: true),
                              ],
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: AppTheme.sp16),
                      Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: isDark ? AppTheme.accent.withValues(alpha: 0.06) : AppTheme.accent.withValues(alpha: 0.04),
                          borderRadius: BorderRadius.circular(AppTheme.r12),
                          border: Border.all(color: AppTheme.accent.withValues(alpha: 0.15)),
                        ),
                        child: Row(
                          children: [
                            Icon(Icons.info_outline_rounded, color: AppTheme.accent, size: 18),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                'Paired devices can send files using the "Send File" button in Paired Devices. To pair a new device, use "Device Pairing" → "Generate QR".',
                                style: GoogleFonts.outfit(
                                  fontSize: 12,
                                  height: 1.4,
                                  color: isDark ? AppTheme.textDark : AppTheme.textLight,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: AppTheme.sp20),
                      GlassButton(
                        label: 'Dismiss',
                        width: double.infinity,
                        onPressed: () => Navigator.of(ctx).pop(),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

// ── Server Badge ────────────────────────────────────────────────────────────
class _ServerBadge extends StatefulWidget {
  @override State<_ServerBadge> createState() => _ServerBadgeState();
}
class _ServerBadgeState extends State<_ServerBadge> with SingleTickerProviderStateMixin {
  late AnimationController _ctrl;
  late Animation<double> _anim;
  @override void initState() {
    super.initState();
    _ctrl = AnimationController(vsync: this, duration: const Duration(milliseconds: 1100))..repeat(reverse: true);
    _anim = Tween<double>(begin: 0.3, end: 1.0).animate(CurvedAnimation(parent: _ctrl, curve: Curves.easeInOut));
  }
  @override void dispose() { _ctrl.dispose(); super.dispose(); }
  @override
  Widget build(BuildContext context) {
    final running = HttpServerManager.instance.isRunning;
    final color = running ? AppTheme.successGreen : AppTheme.errorRed;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color.withValues(alpha: 0.25)),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        FadeTransition(
          opacity: running ? _anim : const AlwaysStoppedAnimation(1.0),
          child: Container(width: 7, height: 7, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
        ),
        const SizedBox(width: 7),
        Text(running ? 'ONLINE' : 'OFFLINE',
            style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: color, letterSpacing: 1.0)),
      ]),
    );
  }
}

// ── My Device Card ───────────────────────────────────────────────────────────
class _MyDeviceCard extends StatelessWidget {
  final AppSettings? settings;
  final bool isDesktop;
  const _MyDeviceCard({required this.settings, required this.isDesktop});

  @override
  Widget build(BuildContext context) {
    final isDark = AppTheme.isDark(context);
    final isDesktopPlatform = Platform.isMacOS || Platform.isWindows;
    return Container(
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            AppTheme.accent.withValues(alpha: isDark ? 0.22 : 0.12),
            AppTheme.accentGlow.withValues(alpha: isDark ? 0.08 : 0.05),
          ],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(AppTheme.r20),
        border: Border.all(color: AppTheme.accent.withValues(alpha: 0.25), width: 1),
        boxShadow: AppTheme.glowShadow(AppTheme.accent),
      ),
      child: Row(children: [
        // Icon
        Container(
          width: 56, height: 56,
          decoration: BoxDecoration(
            color: AppTheme.accent.withValues(alpha: 0.18),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: AppTheme.accent.withValues(alpha: 0.3)),
          ),
          child: Icon(
            isDesktopPlatform ? Icons.desktop_mac_rounded : Icons.phone_android_rounded,
            color: AppTheme.accentGlow, size: 28,
          ),
        ).animate().scale(duration: 600.ms, curve: Curves.elasticOut),
        const SizedBox(width: 18),
        // Info
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(settings?.deviceName ?? 'My Device',
              style: GoogleFonts.outfit(fontSize: 18, fontWeight: FontWeight.w700,
                  color: isDark ? AppTheme.textDark : AppTheme.textLight)),
          const SizedBox(height: 4),
          Text(
            '${HttpServerManager.instance.ipAddress}  ·  :${HttpServerManager.instance.port}',
            style: TextStyle(fontSize: 12, color: AppTheme.accentGlow.withValues(alpha: 0.8), fontWeight: FontWeight.w500),
          ),
        ])),
        StatusPill(label: 'ACTIVE', color: AppTheme.successGreen, pulsing: true),
      ]),
    ).animate().fadeIn(duration: 400.ms).slideY(begin: 0.06, end: 0);
  }
}

// ── Pairing Card ─────────────────────────────────────────────────────────────
class _PairingCard extends StatelessWidget {
  final VoidCallback onGenerateQr;
  final VoidCallback onScanQr;
  const _PairingCard({required this.onGenerateQr, required this.onScanQr});

  @override
  Widget build(BuildContext context) {
    final isDark = AppTheme.isDark(context);
    return PressableCard(
      padding: const EdgeInsets.all(22),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          MiraAvatar(icon: Icons.link_rounded, color: AppTheme.accent, size: 40),
          const SizedBox(width: 14),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Device Pairing',
                style: GoogleFonts.outfit(fontSize: 16, fontWeight: FontWeight.w700,
                    color: isDark ? AppTheme.textDark : AppTheme.textLight)),
            Text('Secure Wi-Fi handshake',
                style: TextStyle(fontSize: 12, color: isDark ? AppTheme.textDarkMuted : AppTheme.textLightMuted)),
          ])),
        ]),
        const SizedBox(height: 20),
        Row(children: [
          Expanded(child: GlassButton(label: 'Generate QR', icon: Icons.qr_code_2_rounded, onPressed: onGenerateQr)),
          const SizedBox(width: 12),
          Expanded(child: GlassButton(label: 'Scan QR', icon: Icons.camera_alt_rounded, onPressed: onScanQr, isPrimary: false)),
        ]),
      ]),
    ).animate().fadeIn(duration: 450.ms).slideY(begin: 0.06, end: 0);
  }
}

// ── Clipboard Card ────────────────────────────────────────────────────────────
class _ClipboardCard extends StatelessWidget {
  final bool enabled;
  final WidgetRef ref;
  const _ClipboardCard({required this.enabled, required this.ref});

  @override
  Widget build(BuildContext context) {
    final isDark = AppTheme.isDark(context);
    return PressableCard(
      padding: const EdgeInsets.all(22),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          MiraAvatar(icon: Icons.content_paste_rounded, color: AppTheme.pairingPurple, size: 40),
          const SizedBox(width: 14),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Clipboard Sync',
                style: GoogleFonts.outfit(fontSize: 16, fontWeight: FontWeight.w700,
                    color: isDark ? AppTheme.textDark : AppTheme.textLight)),
            Text('Encrypted, real-time',
                style: TextStyle(fontSize: 12, color: isDark ? AppTheme.textDarkMuted : AppTheme.textLightMuted)),
          ])),
          Switch.adaptive(
            value: enabled,
            activeTrackColor: AppTheme.accent,
            onChanged: (v) => ref.read(settingsProvider.notifier).toggleClipboardSync(v),
          ),
        ]),
        const SizedBox(height: 16),
        AnimatedContainer(
          duration: const Duration(milliseconds: 300),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color: enabled
                ? AppTheme.pairingPurple.withValues(alpha: 0.10)
                : (isDark ? AppTheme.cardDark2 : AppTheme.cardLight2),
            borderRadius: BorderRadius.circular(AppTheme.r12),
            border: Border.all(
                color: enabled ? AppTheme.pairingPurple.withValues(alpha: 0.25) : Colors.transparent),
          ),
          child: Row(children: [
            Icon(enabled ? Icons.cloud_sync_rounded : Icons.cloud_off_rounded,
                color: enabled ? AppTheme.pairingPurple : (isDark ? AppTheme.textDarkMuted : AppTheme.textLightMuted),
                size: 18),
            const SizedBox(width: 10),
            Expanded(child: Text(
                enabled ? 'Monitoring clipboard changes' : 'Clipboard sync is paused',
                style: TextStyle(
                    fontSize: 12, fontWeight: FontWeight.w500,
                    color: enabled ? AppTheme.pairingPurple : (isDark ? AppTheme.textDarkMuted : AppTheme.textLightMuted)))),
          ]),
        ),
      ]),
    ).animate().fadeIn(duration: 500.ms).slideY(begin: 0.06, end: 0);
  }
}

// ── Peers Card ────────────────────────────────────────────────────────────────
class _PeersCard extends StatelessWidget {
  final Map<String, DeviceStateInfo> peers;
  final WidgetRef ref;
  const _PeersCard({required this.peers, required this.ref});

  @override
  Widget build(BuildContext context) {
    final isDark = AppTheme.isDark(context);
    return PressableCard(
      padding: const EdgeInsets.all(22),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          MiraAvatar(icon: Icons.devices_rounded, color: AppTheme.connectingBlue, size: 40),
          const SizedBox(width: 14),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Paired Devices',
                style: GoogleFonts.outfit(fontSize: 16, fontWeight: FontWeight.w700,
                    color: isDark ? AppTheme.textDark : AppTheme.textLight)),
            Text('${peers.length} system${peers.length == 1 ? '' : 's'}',
                style: TextStyle(fontSize: 12, color: isDark ? AppTheme.textDarkMuted : AppTheme.textLightMuted)),
          ])),
          _RefreshButton(onTap: () => ref.invalidate(connectionStateProvider)),
        ]),
        const SizedBox(height: 16),
        if (peers.isEmpty)
          _EmptyState(icon: Icons.wifi_off_rounded, message: 'No paired devices found')
        else
          Column(children: peers.entries.map<Widget>((e) =>
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: _PeerTile(deviceId: e.key, info: e.value, ref: ref),
            )).toList()),
      ]),
    ).animate().fadeIn(duration: 550.ms).slideY(begin: 0.06, end: 0);
  }
}

class _RefreshButton extends StatefulWidget {
  final VoidCallback onTap;
  const _RefreshButton({required this.onTap});
  @override State<_RefreshButton> createState() => _RefreshButtonState();
}

class _RefreshButtonState extends State<_RefreshButton> with SingleTickerProviderStateMixin {
  late AnimationController _ctrl;
  @override void initState() {
    super.initState();
    _ctrl = AnimationController(vsync: this, duration: const Duration(milliseconds: 600));
  }
  @override void dispose() { _ctrl.dispose(); super.dispose(); }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: () { _ctrl.forward(from: 0); widget.onTap(); },
      child: RotationTransition(
        turns: _ctrl,
        child: Container(
          width: 36, height: 36,
          decoration: BoxDecoration(
            color: AppTheme.connectingBlue.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Icon(Icons.refresh_rounded, color: AppTheme.connectingBlue, size: 18),
        ),
      ),
    );
  }
}

class _PeerTile extends StatelessWidget {
  final String deviceId;
  final DeviceStateInfo info;
  final WidgetRef ref;
  const _PeerTile({required this.deviceId, required this.info, required this.ref});

  @override
  Widget build(BuildContext context) {
    final isDark = AppTheme.isDark(context);
    final isDesktop = info.device.deviceType == DeviceType.macos || info.device.deviceType == DeviceType.windows;
    final stateColor = info.connectionState == DeviceConnectionState.active
        ? AppTheme.successGreen
        : info.connectionState == DeviceConnectionState.background
            ? AppTheme.warningAmber
            : AppTheme.textDarkMuted;
    final stateLabel = info.connectionState.name.toUpperCase();

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: isDark ? AppTheme.cardDark2.withValues(alpha: 0.5) : AppTheme.cardLight2,
        borderRadius: BorderRadius.circular(AppTheme.r12),
        border: Border.all(
          color: isDark ? Colors.white.withValues(alpha: 0.05) : Colors.black.withValues(alpha: 0.04)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Device info row
          Row(children: [
            MiraAvatar(icon: isDesktop ? Icons.desktop_mac_rounded : Icons.phone_android_rounded,
                color: AppTheme.connectingBlue, size: 36),
            const SizedBox(width: 12),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(info.device.customName,
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600,
                      color: isDark ? AppTheme.textDark : AppTheme.textLight),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis),
              Text(info.device.lastKnownIp,
                  style: TextStyle(fontSize: 11, color: isDark ? AppTheme.textDarkMuted : AppTheme.textLightMuted)),
            ])),
            StatusPill(label: stateLabel, color: stateColor,
                pulsing: info.connectionState == DeviceConnectionState.active),
          ]),
          // Action buttons row
          const SizedBox(height: 10),
          Row(
            children: [
              if (info.connectionState == DeviceConnectionState.active ||
                  info.connectionState == DeviceConnectionState.background)
                Expanded(
                  child: GestureDetector(
                    onTap: () async {
                      try {
                        final result = await FilePicker.platform.pickFiles(
                          allowMultiple: true,
                          allowCompression: false,
                        );
                        if (result != null && result.files.isNotEmpty) {
                          for (final file in result.files) {
                            if (file.path != null) {
                              await FileTransferManager.instance.startUpload(deviceId, file.path!);
                            }
                          }
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                              content: Text('Queued ${result.files.length} file${result.files.length == 1 ? '' : 's'} for transfer.'),
                              backgroundColor: AppTheme.successGreen,
                              behavior: SnackBarBehavior.floating,
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                            ));
                          }
                        }
                      } catch (e) {
                        AppLogger.instance.error('FilePicker', 'File picking cancelled or failed: $e');
                      }
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      decoration: BoxDecoration(
                        color: AppTheme.accent.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: AppTheme.accent.withValues(alpha: 0.25)),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                           Icon(Icons.send_rounded, color: AppTheme.accent, size: 14),
                          const SizedBox(width: 6),
                          Text('Send File', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppTheme.accent)),
                        ],
                      ),
                    ),
                  ),
                ),
              if (info.connectionState != DeviceConnectionState.offline) ...[
                const SizedBox(width: 8),
                GestureDetector(
                  onTap: () async {
                    await WebSocketManager.instance.activeConnections[deviceId]?.close();
                    ref.invalidate(connectionStateProvider);
                  },
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    decoration: BoxDecoration(
                      color: AppTheme.errorRed.withValues(alpha: 0.10),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text('Disconnect', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppTheme.errorRed)),
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}

// ── Transfer Queue Card ───────────────────────────────────────────────────────
class _TransferQueueCard extends StatelessWidget {
  final Map<String, TransferProgress> queue;
  final WidgetRef ref;
  const _TransferQueueCard({required this.queue, required this.ref});

  @override
  Widget build(BuildContext context) {
    final isDark = AppTheme.isDark(context);
    final active = queue.values.where((t) => t.status == TransferStatus.transferring).length;
    return PressableCard(
      padding: const EdgeInsets.all(22),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          MiraAvatar(icon: Icons.swap_vert_rounded, color: AppTheme.accent, size: 40),
          const SizedBox(width: 14),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Transfer Queue',
                style: GoogleFonts.outfit(fontSize: 16, fontWeight: FontWeight.w700,
                    color: isDark ? AppTheme.textDark : AppTheme.textLight)),
            Text(active > 0 ? '$active active transfer${active == 1 ? '' : 's'}' : 'No active transfers',
                style: TextStyle(fontSize: 12, color: isDark ? AppTheme.textDarkMuted : AppTheme.textLightMuted)),
          ])),
          if (queue.isNotEmpty)
            GestureDetector(
              onTap: () => ref.read(transferQueueProvider.notifier).clearCompleted(),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  color: isDark ? AppTheme.cardDark2 : AppTheme.cardLight2,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text('Clear', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600,
                    color: isDark ? AppTheme.textDarkMuted : AppTheme.textLightMuted)),
              ),
            ),
        ]),
        const SizedBox(height: 16),
        if (queue.isEmpty)
          _EmptyState(icon: Icons.drive_folder_upload_outlined, message: 'No transfers in queue')
        else
          Column(children: queue.values.map<Widget>((t) =>
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: _TransferTile(item: t, ref: ref),
            )).toList()),
      ]),
    ).animate().fadeIn(duration: 600.ms).slideY(begin: 0.06, end: 0);
  }
}

class _TransferTile extends StatelessWidget {
  final TransferProgress item;
  final WidgetRef ref;
  const _TransferTile({required this.item, required this.ref});

  Future<void> _showFileOptionsSheet(BuildContext context, String fileName) async {
    final settings = await LocalStorage.instance.getSettings();
    final filePath = '${settings.downloadDirectory}/$fileName';
    final file = File(filePath);

    if (!await file.exists()) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text('File "$fileName" does not exist on disk.'),
          backgroundColor: AppTheme.errorRed,
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        ));
      }
      return;
    }

    final isVideo = fileName.toLowerCase().endsWith('.mp4') ||
        fileName.toLowerCase().endsWith('.mov') ||
        fileName.toLowerCase().endsWith('.mkv') ||
        fileName.toLowerCase().endsWith('.avi') ||
        fileName.toLowerCase().endsWith('.3gp') ||
        fileName.toLowerCase().endsWith('.webm');

    final isImage = fileName.toLowerCase().endsWith('.jpg') ||
        fileName.toLowerCase().endsWith('.jpeg') ||
        fileName.toLowerCase().endsWith('.png') ||
        fileName.toLowerCase().endsWith('.webp') ||
        fileName.toLowerCase().endsWith('.gif') ||
        fileName.toLowerCase().endsWith('.heic');

    if (!context.mounted) return;

    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Container(
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.surface,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
        ),
        padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 16),
        child: SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 40,
                height: 4,
                margin: const EdgeInsets.only(bottom: 20),
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.onSurfaceVariant.withValues(alpha: 0.2),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              Text(
                fileName,
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              const SizedBox(height: 20),
              ListTile(
                leading: Icon(
                  isVideo
                      ? Icons.play_circle_outline_rounded
                      : (isImage ? Icons.image_outlined : Icons.insert_drive_file_outlined),
                  color: Theme.of(context).colorScheme.primary,
                ),
                title: Text(
                  isVideo ? 'Play Video' : (isImage ? 'View Photo' : 'Open File'),
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                subtitle: const Text('Open with default system player/viewer'),
                onTap: () async {
                  Navigator.pop(ctx);
                  await _openFileDirectly(context, filePath);
                },
              ),
              const Divider(),
              ListTile(
                leading: Icon(
                  Icons.folder_open_rounded,
                  color: Theme.of(context).colorScheme.primary,
                ),
                title: const Text(
                  'Show in Folder',
                  style: TextStyle(fontWeight: FontWeight.w600),
                ),
                subtitle: const Text('Open containing directory'),
                onTap: () async {
                  Navigator.pop(ctx);
                  await _openFileFolder(context, filePath);
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _openFileDirectly(BuildContext context, String filePath) async {
    try {
      if (Platform.isMacOS) {
        await Process.run('open', [filePath]);
      } else if (Platform.isAndroid) {
        const channel = MethodChannel('com.mira.sync.mira_sync_lite/background');
        await channel.invokeMethod('openFileLocation', {'filePath': filePath, 'isDirectory': false});
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text('Could not play/open file: $e'),
          backgroundColor: AppTheme.errorRed,
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        ));
      }
    }
  }

  Future<void> _openFileFolder(BuildContext context, String filePath) async {
    try {
      if (Platform.isMacOS) {
        await Process.run('open', ['-R', filePath]);
      } else if (Platform.isAndroid) {
        const channel = MethodChannel('com.mira.sync.mira_sync_lite/background');
        final file = File(filePath);
        final parentPath = file.parent.path;
        await channel.invokeMethod('openFileLocation', {'filePath': parentPath, 'isDirectory': true});
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text('Could not open folder: $e'),
          backgroundColor: AppTheme.errorRed,
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        ));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = AppTheme.isDark(context);
    final sending = item.direction == TransferDirection.send;
    final transferring = item.status == TransferStatus.transferring;
    final done = item.status == TransferStatus.completed;
    final failed = item.status == TransferStatus.failed;

    final statusColor = done ? AppTheme.successGreen : failed ? AppTheme.errorRed : AppTheme.accent;

    final card = Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: isDark ? AppTheme.cardDark2.withValues(alpha: 0.5) : AppTheme.cardLight2,
        borderRadius: BorderRadius.circular(AppTheme.r12),
        border: Border.all(color: transferring
            ? AppTheme.accent.withValues(alpha: 0.20)
            : (isDark ? Colors.white.withValues(alpha: 0.04) : Colors.black.withValues(alpha: 0.04))),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Container(
            width: 32, height: 32,
            decoration: BoxDecoration(
              color: (sending ? AppTheme.accent : AppTheme.successGreen).withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Icon(
              sending ? Icons.arrow_upward_rounded : Icons.arrow_downward_rounded,
              color: sending ? AppTheme.accent : AppTheme.successGreen, size: 16),
          ),
          const SizedBox(width: 10),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(item.fileName,
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600,
                    color: isDark ? AppTheme.textDark : AppTheme.textLight),
                maxLines: 1, overflow: TextOverflow.ellipsis),
            Text(
              transferring
                  ? '${item.speedMBs.toStringAsFixed(1)} MB/s · ${item.remainingSeconds}s left'
                  : item.status.name.toUpperCase(),
              style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: statusColor),
            ),
          ])),
          if (transferring)
            GestureDetector(
              onTap: () => ref.read(transferQueueProvider.notifier).cancelTransfer(item.fileId),
              child: Container(
                width: 28, height: 28,
                decoration: BoxDecoration(
                  color: AppTheme.errorRed.withValues(alpha: 0.10),
                  borderRadius: BorderRadius.circular(7),
                ),
                child: Icon(Icons.close_rounded, color: AppTheme.errorRed, size: 14)),
            ),
        ]),
        if (transferring) ...[
          const SizedBox(height: 10),
          Stack(children: [
            Container(height: 4, decoration: BoxDecoration(
                color: AppTheme.accent.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(2))),
            FractionallySizedBox(
              widthFactor: item.progress.clamp(0.0, 1.0),
              child: Container(height: 4, decoration: BoxDecoration(
                gradient: LinearGradient(colors: [AppTheme.accentDim, AppTheme.accentGlow]),
                borderRadius: BorderRadius.circular(2),
                boxShadow: [BoxShadow(color: AppTheme.accent.withValues(alpha: 0.5), blurRadius: 4)],
              )),
            ),
          ]),
        ],
      ]),
    );

    if (done) {
      return GestureDetector(
        onTap: () => _showFileOptionsSheet(context, item.fileName),
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          child: card,
        ),
      );
    }
    return card;
  }
}

// ── Empty State ───────────────────────────────────────────────────────────────
class _EmptyState extends StatelessWidget {
  final IconData icon;
  final String message;
  const _EmptyState({required this.icon, required this.message});

  @override
  Widget build(BuildContext context) {
    final isDark = AppTheme.isDark(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 28),
      child: Column(children: [
        Icon(icon, size: 40, color: (isDark ? AppTheme.textDarkMuted : AppTheme.textLightMuted).withValues(alpha: 0.4)),
        const SizedBox(height: 10),
        Text(message,
            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500,
                color: (isDark ? AppTheme.textDarkMuted : AppTheme.textLightMuted).withValues(alpha: 0.7))),
      ]),
    );
  }
}

// ─── Settings Page ────────────────────────────────────────────────────────────
class _SettingsPage extends ConsumerStatefulWidget {
  final TextEditingController nameCtrl;
  const _SettingsPage({required this.nameCtrl});

  @override
  ConsumerState<_SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends ConsumerState<_SettingsPage> with WidgetsBindingObserver {
  String _currentVersion = '1.0.0';
  int _selectedGuideTab = 0;
  bool _isAccessibilityEnabled = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _loadCurrentVersion();
    _checkAccessibility();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _checkAccessibility();
    }
  }

  Future<void> _checkAccessibility() async {
    if (!Platform.isAndroid) return;
    final enabled = await BackgroundServiceManager.instance.isAccessibilityServiceEnabled();
    if (mounted) {
      setState(() {
        _isAccessibilityEnabled = enabled;
      });
    }
  }

  Future<void> _loadCurrentVersion() async {
    try {
      final info = await PackageInfo.fromPlatform();
      if (mounted) {
        setState(() {
          final versionStr = info.version;
          final buildStr = info.buildNumber;
          if (buildStr.isNotEmpty) {
            _currentVersion = '$versionStr+$buildStr';
          } else {
            _currentVersion = versionStr;
          }
        });
      }
    } catch (_) {}
  }

  void _showAccessibilityPromptDialog() {
    showDialog(
      context: context,
      barrierColor: Colors.black.withOpacity(0.65),
      builder: (ctx) {
        final isDark = AppTheme.isDark(ctx);
        final baseColor = isDark
            ? Colors.black.withOpacity(0.75)
            : Colors.white.withOpacity(0.90);
        final borderColor = isDark
            ? Colors.white.withOpacity(0.10)
            : Colors.black.withOpacity(0.08);

        return BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(AppTheme.sp24),
              child: Material(
                color: Colors.transparent,
                child: Container(
                  constraints: const BoxConstraints(maxWidth: 420),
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
                      Row(
                        children: [
                          Icon(Icons.settings_accessibility_rounded, color: AppTheme.accent, size: 28),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              'Background Sync',
                              style: GoogleFonts.outfit(
                                fontSize: 18,
                                fontWeight: FontWeight.bold,
                                color: isDark ? AppTheme.textDark : AppTheme.textLight,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      Text(
                        'To automatically synchronize your clipboard when Mira Sync is minimized or running in the background, Android requires one-time permission. This service is highly secure and does not read any of your screen contents, passwords, or personal files.',
                        style: TextStyle(
                          fontSize: 13,
                          color: isDark ? AppTheme.textDarkMuted : AppTheme.textLightMuted,
                          height: 1.4,
                        ),
                      ),
                      const SizedBox(height: 16),
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: AppTheme.accent.withOpacity(0.06),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: AppTheme.accent.withOpacity(0.15), width: 1),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'How to Enable:',
                              style: GoogleFonts.outfit(
                                fontWeight: FontWeight.bold,
                                fontSize: 13,
                                color: AppTheme.accent,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              '1. Tap "Open Settings" below.\n2. Scroll to "Installed Services" or "Accessibility".\n3. Tap "Mira Sync Background Sync Service" and turn it ON.',
                              style: TextStyle(
                                fontSize: 12,
                                color: isDark ? AppTheme.textDarkMuted : AppTheme.textLightMuted,
                                height: 1.5,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 24),
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton(
                              onPressed: () => Navigator.pop(ctx),
                              child: const Text('Cancel'),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: ElevatedButton(
                              onPressed: () {
                                Navigator.pop(ctx);
                                BackgroundServiceManager.instance.openAccessibilitySettings();
                              },
                              child: const Text('Open Settings'),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildStoreBadge(bool isDark, IconData icon, String storeName) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: (isDark ? Colors.white : Colors.black).withOpacity(0.05),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 14, color: isDark ? Colors.white70 : Colors.black.withOpacity(0.6)),
              const SizedBox(width: 6),
              Text(
                storeName,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: isDark ? Colors.white70 : Colors.black.withOpacity(0.8),
                ),
              ),
            ],
          ),
          const SizedBox(height: 2),
          Text(
            'Upcoming Release',
            style: TextStyle(
              fontSize: 8,
              fontWeight: FontWeight.w700,
              color: AppTheme.accent.withOpacity(0.7),
              letterSpacing: 0.5,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildColorOption(
    BuildContext context,
    WidgetRef ref,
    String name,
    Color color,
    String label,
    String selectedName,
  ) {
    final isSelected = selectedName == name;
    final isDark = AppTheme.isDark(context);

    return Expanded(
      child: GestureDetector(
        onTap: () {
          ref.read(settingsProvider.notifier).updateThemeColor(name);
        },
        child: Container(
          margin: const EdgeInsets.symmetric(horizontal: 4),
          padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
          decoration: BoxDecoration(
            color: isSelected
                ? color.withValues(alpha: 0.12)
                : (isDark ? Colors.white.withValues(alpha: 0.02) : Colors.black.withValues(alpha: 0.02)),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: isSelected
                  ? color
                  : (isDark ? Colors.white.withValues(alpha: 0.05) : Colors.black.withValues(alpha: 0.05)),
              width: 1.5,
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 20,
                height: 20,
                decoration: BoxDecoration(
                  color: color,
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: Colors.white,
                    width: 1.5,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: color.withValues(alpha: 0.4),
                      blurRadius: 6,
                    ),
                  ],
                ),
                child: isSelected
                    ? const Icon(
                        Icons.check_rounded,
                        size: 12,
                        color: Colors.black,
                      )
                    : null,
              ),
              const SizedBox(height: 6),
              Text(
                label,
                style: TextStyle(
                  fontSize: 9,
                  fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                  color: isSelected
                      ? color
                      : (isDark ? AppTheme.textDarkMuted : AppTheme.textLightMuted),
                ),
                textAlign: TextAlign.center,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildBeginnersGuide(bool isDark) {
    return PressableCard(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              MiraAvatar(
                icon: Icons.auto_stories_rounded,
                color: AppTheme.accent,
                size: 38,
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Mira Sync User Guide',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: isDark ? AppTheme.textDark : AppTheme.textLight,
                      ),
                    ),
                    Text(
                      'Step-by-step guidance for beginners',
                      style: TextStyle(
                        fontSize: 12,
                        color: isDark ? AppTheme.textDarkMuted : AppTheme.textLightMuted,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),
          
          // Tab selection buttons
          Container(
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(
              color: (isDark ? Colors.white : Colors.black).withOpacity(0.04),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: (isDark ? Colors.white : Colors.black).withOpacity(0.08),
              ),
            ),
            child: Row(
              children: [
                _buildGuideTabButton(0, 'Features', isDark),
                _buildGuideTabButton(1, 'Connection', isDark),
                _buildGuideTabButton(2, 'Transfers', isDark),
                _buildGuideTabButton(3, 'Security', isDark),
              ],
            ),
          ),
          const SizedBox(height: 20),

          // Tab content area
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 250),
            transitionBuilder: (child, animation) => FadeTransition(
              opacity: animation,
              child: SlideTransition(
                position: Tween<Offset>(
                  begin: const Offset(0.0, 0.05),
                  end: Offset.zero,
                ).animate(animation),
                child: child,
              ),
            ),
            child: _buildActiveGuideContent(isDark),
          ),
        ],
      ),
    );
  }

  Widget _buildGuideTabButton(int index, String title, bool isDark) {
    final isSelected = _selectedGuideTab == index;
    return Expanded(
      child: GestureDetector(
        onTap: () {
          setState(() {
            _selectedGuideTab = index;
          });
        },
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 8),
          decoration: BoxDecoration(
            color: isSelected
                ? (isDark ? Colors.white.withOpacity(0.12) : Colors.black.withOpacity(0.08))
                : Colors.transparent,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: isSelected
                  ? AppTheme.accent.withOpacity(0.2)
                  : Colors.transparent,
            ),
          ),
          child: Center(
            child: Text(
              title,
              style: TextStyle(
                fontSize: 12,
                fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                color: isSelected
                    ? AppTheme.accent
                    : (isDark ? AppTheme.textDarkMuted : AppTheme.textLightMuted),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildActiveGuideContent(bool isDark) {
    switch (_selectedGuideTab) {
      case 0:
        return _buildFeaturesGuideContent(isDark);
      case 1:
        return _buildConnectionGuideContent(isDark);
      case 2:
        return _buildTransfersGuideContent(isDark);
      case 3:
      default:
        return _buildSecurityGuideContent(isDark);
    }
  }

  Widget _buildFeaturesGuideContent(bool isDark) {
    return Column(
      key: const ValueKey<int>(0),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildGuideStepRow(
          isDark,
          '1',
          'Cross-Platform Synchronization',
          'Mira Sync is a fully multi-platform network ecosystem. Seamlessly bridge files and clipboard sync across Android, Apple MacBooks, iOS devices (iPhone/iPad), and Microsoft Windows devices.',
          Icons.devices_rounded,
        ),
        const SizedBox(height: 14),
        _buildGuideStepRow(
          isDark,
          '2',
          'Ultra-Fast Local Transfers',
          'Share files, folders, videos, and full-resolution photos at high local speeds using Wi-Fi or Hotspots. No cloud intervention, no data limits, and zero internet required.',
          Icons.bolt_rounded,
        ),
        const SizedBox(height: 14),
        _buildGuideStepRow(
          isDark,
          '3',
          'Encrypted Clipboard Sharing',
          'Synchronize copy-pastes instantly. Copy a phone verification code, an image, or notes, and see it instantly ready on your MacBook, Windows device, or connected phone.',
          Icons.assignment_turned_in_rounded,
        ),
        const SizedBox(height: 14),
        _buildGuideStepRow(
          isDark,
          '4',
          'Native OTP Interceptor',
          'Automatically extract and securely sync incoming mobile verification codes (SMS OTPs) directly to your active laptop clipboard for instantaneous logins.',
          Icons.sms_rounded,
        ),
      ],
    );
  }

  Widget _buildConnectionGuideContent(bool isDark) {
    return Column(
      key: const ValueKey<int>(1),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'How is it connected?',
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w700,
            color: isDark ? AppTheme.textDark : AppTheme.textLight,
          ),
        ),
        const SizedBox(height: 12),
        _buildGuideStepRow(
          isDark,
          'Step 1',
          'Join the Same Local Network',
          'Connect all your devices (Mac, Windows, iOS, or Android) to the same Local Wi-Fi router or direct mobile Hotspot. This forms the secure wireless local bridge.',
          Icons.wifi_rounded,
        ),
        const SizedBox(height: 14),
        _buildGuideStepRow(
          isDark,
          'Step 2',
          'Generate the Pairing Token',
          'On your host machine (e.g. your MacBook or Windows laptop), open Mira Sync and click "Pair Device" to generate a secure pairing QR code and unique PIN.',
          Icons.qr_code_2_rounded,
        ),
        const SizedBox(height: 14),
        _buildGuideStepRow(
          isDark,
          'Step 3',
          'Scan QR code to Authorize',
          'On your phone, tap "Scan QR Code" on the home dashboard, and point your camera at the QR code shown on the laptop screen.',
          Icons.qr_code_scanner_rounded,
        ),
        const SizedBox(height: 14),
        _buildGuideStepRow(
          isDark,
          'Step 4',
          'Approve Connection',
          'Click "Approve" on the laptop pop-up dialog. The devices establish secure Curve25519 session keys and are permanently paired and linked!',
          Icons.verified_user_rounded,
        ),
      ],
    );
  }

  Widget _buildTransfersGuideContent(bool isDark) {
    return Column(
      key: const ValueKey<int>(2),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'How does the file transfer work?',
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w700,
            color: isDark ? AppTheme.textDark : AppTheme.textLight,
          ),
        ),
        const SizedBox(height: 12),
        _buildGuideStepRow(
          isDark,
          '1',
          'Optimized Local HTTP Server',
          'When paired, Mira Sync hosts an ephemeral, highly optimized local server directly on your device. File transmissions run securely over high-speed TCP connections.',
          Icons.dns_rounded,
        ),
        const SizedBox(height: 14),
        _buildGuideStepRow(
          isDark,
          '2',
          'Segmented Packet Transfers',
          'Large files are chunked into high-performance segments. This guarantees transmission stability and allows automatic resume capabilities if Wi-Fi fades.',
          Icons.grid_view_rounded,
        ),
        const SizedBox(height: 14),
        _buildGuideStepRow(
          isDark,
          '3',
          'Completed Folder Redirects',
          'Tapping completed file cards in the history list natively launches Finder (macOS), Windows Explorer (Windows), or system Files / Gallery (Android) with the file highlighted.',
          Icons.folder_zip_rounded,
        ),
      ],
    );
  }

  Widget _buildSecurityGuideContent(bool isDark) {
    return Column(
      key: const ValueKey<int>(3),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'How secure is our pairing and transfers?',
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w700,
            color: isDark ? AppTheme.textDark : AppTheme.textLight,
          ),
        ),
        const SizedBox(height: 12),
        _buildGuideStepRow(
          isDark,
          '1',
          'End-to-End Cryptography (E2EE)',
          'All shared clipboards and file transmission session handshakes are secured using Elliptic Curve Diffie-Hellman (ECDH) P-256 key agreement and derived symmetric AES-256-GCM block ciphers.',
          Icons.vpn_key_rounded,
        ),
        const SizedBox(height: 14),
        _buildGuideStepRow(
          isDark,
          '2',
          'Replay & Tamper Protection',
          'Payloads enforce strict sequence numbers and a sub-second timestamp check. If a packet is intercepted or re-sent by an eavesdropper, it is instantly discarded as invalid.',
          Icons.security_rounded,
        ),
        const SizedBox(height: 14),
        _buildGuideStepRow(
          isDark,
          '3',
          '100% Local Peer-to-Peer Routing',
          'No data ever touches the cloud, external database, or third-party servers. All pairing discovery and transmissions remain entirely restricted to your local private Wi-Fi network.',
          Icons.lan_rounded,
        ),
        const SizedBox(height: 14),
        _buildGuideStepRow(
          isDark,
          '4',
          'Sandboxed Clipboard Isolation',
          'System clipboard monitoring operates in a secure background loop within a strictly sandboxed Dart isolate on Android, preventing permission abuse or cross-application leaks.',
          Icons.gpp_good_rounded,
        ),
      ],
    );
  }

  Widget _buildGuideStepRow(
    bool isDark,
    String badgeText,
    String title,
    String body,
    IconData icon,
  ) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: AppTheme.accent.withOpacity(0.08),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Icon(icon, color: AppTheme.accent, size: 20),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(
                      color: (isDark ? Colors.white : Colors.black).withOpacity(0.06),
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Text(
                      badgeText,
                      style: TextStyle(
                        fontSize: 9,
                        fontWeight: FontWeight.w800,
                        color: isDark ? AppTheme.textDarkMuted : AppTheme.textLightMuted,
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      title,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: isDark ? AppTheme.textDark : AppTheme.textLight,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                body,
                style: TextStyle(
                  fontSize: 11.5,
                  color: isDark ? AppTheme.textDarkMuted : AppTheme.textLightMuted,
                  height: 1.4,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildDevDetailRow(
    BuildContext context,
    bool isDark,
    IconData icon,
    String label,
    String value, {
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 8),
        child: Row(
          children: [
            Icon(
              icon,
              size: 18,
              color: isDark ? AppTheme.textDarkMuted : AppTheme.textLightMuted,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w600,
                      color: isDark ? AppTheme.textDarkMuted : AppTheme.textLightMuted,
                    ),
                  ),
                  Text(
                    value,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: isDark ? AppTheme.textDark : AppTheme.textLight,
                    ),
                  ),
                ],
              ),
            ),
            Icon(
              Icons.copy_rounded,
              size: 14,
              color: isDark ? AppTheme.textDarkMuted.withOpacity(0.5) : AppTheme.textLightMuted.withOpacity(0.5),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildUpdateStatusWidget(bool isDark, AppSettings settings) {
    final updateState = ref.watch(updateProvider);
    
    String statusText = 'Up to Date';
    Color statusColor = AppTheme.successGreen;
    IconData statusIcon = Icons.check_circle_outline_rounded;
    
    if (updateState.isChecking) {
      statusText = 'Checking for updates...';
      statusColor = AppTheme.connectingBlue;
      statusIcon = Icons.search_rounded;
    } else if (updateState.isDownloading) {
      statusText = 'Downloading update...';
      statusColor = AppTheme.accent;
      statusIcon = Icons.downloading_rounded;
    } else if (updateState.error != null) {
      statusText = 'Error: ${updateState.error}';
      statusColor = AppTheme.errorRed;
      statusIcon = Icons.error_outline_rounded;
    } else if (updateState.updateInfo != null) {
      if (updateState.updateInfo!.isUpdateAvailable) {
        statusText = 'Update Available: v${updateState.updateInfo!.latestVersion}';
        statusColor = AppTheme.warningAmber;
        statusIcon = Icons.info_outline_rounded;
      } else {
        statusText = 'Mira Sync is up to date!';
        statusColor = AppTheme.successGreen;
        statusIcon = Icons.check_circle_outline_rounded;
      }
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(statusIcon, color: statusColor, size: 20),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                statusText,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: statusColor,
                ),
              ),
            ),
            if (!updateState.isChecking && !updateState.isDownloading)
              GlassButton(
                label: 'Check Now',
                isPrimary: false,
                onPressed: () async {
                  final queue = ref.read(transferQueueProvider);
                  final hasActive = queue.values.any((t) =>
                      t.status == TransferStatus.transferring ||
                      t.status == TransferStatus.pending);
                  if (hasActive) {
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                        content: const Text('Cannot check for updates during active file transfers.'),
                        backgroundColor: AppTheme.errorRed,
                        behavior: SnackBarBehavior.floating,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ));
                    }
                    return;
                  }
                  await ref.read(updateProvider.notifier).checkForUpdate();
                },
              ),
          ],
        ),
        if (updateState.updateInfo != null && 
            updateState.updateInfo!.changelog.isNotEmpty && 
            (updateState.updateInfo!.isUpdateAvailable || updateState.error != null)) ...[
          const SizedBox(height: 16),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: isDark ? Colors.white.withValues(alpha: 0.03) : Colors.black.withValues(alpha: 0.02),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: isDark ? Colors.white.withValues(alpha: 0.05) : Colors.black.withValues(alpha: 0.04)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'RELEASE NOTES (v${updateState.updateInfo!.latestVersion}):',
                  style: GoogleFonts.outfit(
                    fontSize: 10,
                    fontWeight: FontWeight.w800,
                    color: isDark ? AppTheme.textDarkMuted : AppTheme.textLightMuted,
                    letterSpacing: 1.0,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  updateState.updateInfo!.changelog,
                  style: TextStyle(
                    fontSize: 12,
                    height: 1.4,
                    color: isDark ? AppTheme.textDark : AppTheme.textLight,
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(settingsProvider);
    final themeMode = ref.watch(themeModeProvider);
    final isDark = AppTheme.isDark(context);

    if (settings == null) return const Center(child: CircularProgressIndicator());
    widget.nameCtrl.text = settings.deviceName;

    return CustomScrollView(
      physics: const BouncingScrollPhysics(),
      slivers: [
        SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsets.only(
              top: MediaQuery.of(context).padding.top + 16,
              left: 24, right: 24, bottom: 8,
            ),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('MIRA SYNC',
                  style: GoogleFonts.outfit(fontSize: 11, fontWeight: FontWeight.w800,
                      color: AppTheme.accent, letterSpacing: 3)),
              Text('Settings', style: GoogleFonts.outfit(fontSize: 26, fontWeight: FontWeight.w700,
                  color: isDark ? AppTheme.textDark : AppTheme.textLight)),
            ]),
          ).animate().fadeIn(duration: 300.ms),
        ),
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          sliver: SliverList(
            delegate: SliverChildListDelegate([
              const SizedBox(height: 8),

              // ── Device Name ─────────────────────────────────────
              SectionLabel(text: 'Identity'),
              PressableCard(
                padding: const EdgeInsets.all(20),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    MiraAvatar(icon: Icons.badge_outlined, color: AppTheme.accent, size: 38),
                    const SizedBox(width: 14),
                    Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('Device Name', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600,
                          color: isDark ? AppTheme.textDark : AppTheme.textLight)),
                      Text('How your device appears to peers', style: TextStyle(fontSize: 12,
                          color: isDark ? AppTheme.textDarkMuted : AppTheme.textLightMuted)),
                    ])),
                  ]),
                  const SizedBox(height: 16),
                  Row(children: [
                    Expanded(child: TextField(controller: widget.nameCtrl)),
                    const SizedBox(width: 12),
                    GlassButton(
                      label: 'Save',
                      onPressed: () {
                        final n = widget.nameCtrl.text.trim();
                        if (n.isNotEmpty) {
                          ref.read(settingsProvider.notifier).updateDeviceName(n);
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                              content: const Text('Device name updated'),
                              backgroundColor: AppTheme.successGreen,
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                              behavior: SnackBarBehavior.floating,
                            ));
                          }
                        }
                      },
                    ),
                  ]),
                ]),
              ),

              const SizedBox(height: 20),

              // ── Appearance ──────────────────────────────────────
              SectionLabel(text: 'Appearance'),
              PressableCard(
                padding: const EdgeInsets.all(20),
                child: Column(
                  children: [
                    _SettingsTile(
                      icon: themeMode == ThemeMode.dark ? Icons.dark_mode_rounded : Icons.light_mode_rounded,
                      iconColor: AppTheme.pairingPurple,
                      title: 'Dark Mode',
                      subtitle: themeMode == ThemeMode.dark ? 'Enabled' : 'Disabled',
                      trailing: _ThemeToggle(isDark: themeMode == ThemeMode.dark, onTap: () {
                        ref.read(themeModeProvider.notifier).toggleTheme();
                      }),
                    ),
                    const Divider(height: 24),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(Icons.palette_outlined, size: 20, color: AppTheme.accent),
                            const SizedBox(width: 10),
                            Text(
                              'Futuristic Accent Theme',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: isDark ? AppTheme.textDark : AppTheme.textLight,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            _buildColorOption(context, ref, 'purple', const Color(0xFF7C6BFF), 'Cyberpunk', settings.themeColor),
                            _buildColorOption(context, ref, 'cyan', const Color(0xFF00E5FF), 'Holo Laser', settings.themeColor),
                            _buildColorOption(context, ref, 'green', const Color(0xFF39FF14), 'Matrix', settings.themeColor),
                            _buildColorOption(context, ref, 'pink', const Color(0xFFFF007F), 'Synthwave', settings.themeColor),
                            _buildColorOption(context, ref, 'orange', const Color(0xFFFF9F00), 'Solar Flare', settings.themeColor),
                          ],
                        ),
                      ],
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 20),

              // ── Storage ──────────────────────────────────────────
              SectionLabel(text: 'Storage'),
              PressableCard(
                padding: const EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        MiraAvatar(icon: Icons.folder_open_rounded, color: AppTheme.successGreen, size: 38),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('Downloads Directory', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600,
                                  color: isDark ? AppTheme.textDark : AppTheme.textLight)),
                              const SizedBox(height: 4),
                              Text(settings.downloadDirectory, style: TextStyle(fontSize: 12,
                                  color: isDark ? AppTheme.textDarkMuted : AppTheme.textLightMuted)),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        GlassButton(
                          label: 'Change',
                          onPressed: () async {
                            try {
                              final String? selectedPath = await FilePicker.platform.getDirectoryPath();
                              if (selectedPath != null) {
                                final dir = Directory(selectedPath);
                                if (!await dir.exists()) {
                                  await dir.create(recursive: true);
                                }

                                bool writeSuccessful = false;
                                try {
                                  final testFile = File('$selectedPath/.write_test');
                                  await testFile.writeAsString('test');
                                  await testFile.delete();
                                  writeSuccessful = true;
                                } catch (_) {
                                  if (Platform.isAndroid) {
                                    final status = await Permission.manageExternalStorage.status;
                                    if (!status.isGranted) {
                                      final bool? shouldGrant = await showDialog<bool>(
                                        context: context,
                                        builder: (ctx) => AlertDialog(
                                          title: const Text('Storage Access Required'),
                                          content: const Text(
                                            'Android Scoped Storage restricts access to this directory.\n\n'
                                            'To save files directly to this custom folder, Mira Sync requires the "All Files Access" permission.\n\n'
                                            'Would you like to grant it now?',
                                          ),
                                          actions: [
                                            TextButton(
                                              onPressed: () => Navigator.pop(ctx, false),
                                              child: const Text('Cancel'),
                                            ),
                                            TextButton(
                                              onPressed: () => Navigator.pop(ctx, true),
                                              style: TextButton.styleFrom(foregroundColor: AppTheme.accent),
                                              child: const Text('Grant Permission'),
                                            ),
                                          ],
                                        ),
                                      );

                                      if (shouldGrant == true) {
                                        final result = await Permission.manageExternalStorage.request();
                                        if (result.isGranted) {
                                          try {
                                            if (!await dir.exists()) {
                                              await dir.create(recursive: true);
                                            }
                                            final testFile = File('$selectedPath/.write_test');
                                            await testFile.writeAsString('test');
                                            await testFile.delete();
                                            writeSuccessful = true;
                                          } catch (retryErr) {
                                            AppLogger.instance.error('Settings', 'Retry write failed: $retryErr');
                                          }
                                        }
                                      }
                                    }
                                  }
                                }

                                if (writeSuccessful) {
                                  await ref.read(settingsProvider.notifier).updateDownloadDirectory(
                                    selectedPath,
                                    configured: true,
                                  );

                                  if (context.mounted) {
                                    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                                      content: const Text('Downloads directory updated!'),
                                      backgroundColor: AppTheme.successGreen,
                                      behavior: SnackBarBehavior.floating,
                                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                                    ));
                                  }
                                } else {
                                  throw Exception('Directory is not writable. Please grant storage permission or pick another folder.');
                                }
                              }
                            } catch (e) {
                              AppLogger.instance.error('Settings', 'Selected directory is not writable: $e');
                              if (context.mounted) {
                                showDialog(
                                  context: context,
                                  builder: (ctx) => AlertDialog(
                                    title: const Text('Invalid Directory'),
                                    content: Text('The selected folder is not writable due to system permissions or Scoped Storage restrictions.\n\nError: $e\n\nPlease select another folder.'),
                                    actions: [
                                      TextButton(
                                        onPressed: () => Navigator.pop(ctx),
                                        child: const Text('OK'),
                                      )
                                    ],
                                  ),
                                );
                              }
                            }
                          },
                        ),
                      ],
                    ),
                  ],
                ),
              ),

              if (Platform.isAndroid) ...[
                const SizedBox(height: 12),
                FutureBuilder<bool>(
                  future: Permission.manageExternalStorage.isGranted,
                  builder: (context, snapshot) {
                    final isGranted = snapshot.data ?? false;
                    return PressableCard(
                      padding: const EdgeInsets.all(20),
                      onTap: () async {
                        if (!isGranted) {
                          final status = await Permission.manageExternalStorage.request();
                          setState(() {}); // Refresh UI
                          if (status.isGranted) {
                            final downloadsPath = '/storage/emulated/0/Download/MiraSyncLite';
                            final dir = Directory(downloadsPath);
                            if (!await dir.exists()) {
                              await dir.create(recursive: true);
                            }
                            await ref.read(settingsProvider.notifier).updateDownloadDirectory(
                              downloadsPath,
                              configured: true,
                            );
                            if (context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                                content: const Text('All Files Access granted! Directory set to public Download folder.'),
                                backgroundColor: AppTheme.successGreen,
                                behavior: SnackBarBehavior.floating,
                              ));
                            }
                          }
                        } else {
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                              content: Text('All Files Access permission is already granted!'),
                              backgroundColor: AppTheme.successGreen,
                              behavior: SnackBarBehavior.floating,
                            ));
                          }
                        }
                      },
                      child: Row(
                        children: [
                          MiraAvatar(
                            icon: isGranted ? Icons.gpp_good_rounded : Icons.gpp_maybe_rounded,
                            color: isGranted ? AppTheme.successGreen : AppTheme.accent,
                            size: 38,
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'All Files Access Permission',
                                  style: TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w600,
                                    color: isDark ? AppTheme.textDark : AppTheme.textLight,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  isGranted
                                      ? 'Granted — Full storage access active'
                                      : 'Tap to grant — Required to save directly to public folders or standard storage paths',
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: isDark ? AppTheme.textDarkMuted : AppTheme.textLightMuted,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          Icon(
                            isGranted ? Icons.check_circle_rounded : Icons.arrow_forward_ios_rounded,
                            color: isGranted ? AppTheme.successGreen : (isDark ? AppTheme.textDarkMuted : AppTheme.textLightMuted),
                            size: 18,
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ],

              const SizedBox(height: 20),

              // ── Sync ────────────────────────────────────────────
              SectionLabel(text: 'Sync & Network'),
              PressableCard(
                padding: const EdgeInsets.all(4),
                child: Column(children: [
                  _SettingsTile(
                    icon: Icons.sync_rounded,
                    iconColor: AppTheme.connectingBlue,
                    title: 'Auto-Reconnect',
                    subtitle: 'Automatically restore dropped connections',
                    trailing: Switch.adaptive(
                      value: settings.isAutoReconnect,
                      activeTrackColor: AppTheme.accent,
                      onChanged: (v) => ref.read(settingsProvider.notifier).toggleAutoReconnect(v),
                    ),
                  ),
                  GradientDivider(color: isDark ? Colors.white : Colors.black),
                  _SettingsTile(
                    icon: Icons.download_rounded,
                    iconColor: AppTheme.successGreen,
                    title: 'Auto-Download',
                    subtitle: 'Save files automatically from trusted devices',
                    trailing: Switch.adaptive(
                      value: settings.isAutoDownload,
                      activeTrackColor: AppTheme.accent,
                      onChanged: (v) => ref.read(settingsProvider.notifier).toggleAutoDownload(v),
                    ),
                  ),
                  GradientDivider(color: isDark ? Colors.white : Colors.black),
                  _SettingsTile(
                    icon: Icons.content_paste_rounded,
                    iconColor: AppTheme.pairingPurple,
                    title: 'Clipboard Sync',
                    subtitle: 'Real-time encrypted clipboard sharing',
                    trailing: Switch.adaptive(
                      value: settings.isAutoClipboardSync,
                      activeTrackColor: AppTheme.accent,
                      onChanged: (v) => ref.read(settingsProvider.notifier).toggleClipboardSync(v),
                    ),
                  ),
                  if (Platform.isAndroid) ...[
                    GradientDivider(color: isDark ? Colors.white : Colors.black),
                    GestureDetector(
                      onTap: () {
                        if (!_isAccessibilityEnabled) {
                          _showAccessibilityPromptDialog();
                        } else {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              backgroundColor: AppTheme.accent,
                              content: const Text(
                                'Background Clipboard Sync is fully active! Copy anything on your phone to instantly sync.',
                                style: TextStyle(color: Colors.white, fontWeight: FontWeight.w600),
                              ),
                            ),
                          );
                        }
                      },
                      child: _SettingsTile(
                        icon: Icons.settings_accessibility_rounded,
                        iconColor: AppTheme.accent,
                        title: 'Background Auto-Sync',
                        subtitle: 'Sync clipboard when minimized (Accessibility required)',
                        trailing: _isAccessibilityEnabled
                            ? const StatusPill(label: 'ACTIVE', color: AppTheme.successGreen)
                            : const StatusPill(label: 'CONFIGURE', color: AppTheme.warningAmber),
                      ),
                    ),
                  ],
                ]),
              ),

              const SizedBox(height: 20),

              // ── Updates ──────────────────────────────────────────
              SectionLabel(text: 'Updates & Version'),
              PressableCard(
                padding: const EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _SettingsTile(
                      icon: Icons.system_update_rounded,
                      iconColor: AppTheme.successGreen,
                      title: 'Auto background check',
                      subtitle: 'Check for updates automatically on startup',
                      trailing: Switch.adaptive(
                        value: settings.isAutoUpdate,
                        activeTrackColor: AppTheme.accent,
                        onChanged: (v) => ref.read(settingsProvider.notifier).toggleAutoUpdate(v),
                      ),
                    ),
                    
                    GradientDivider(color: isDark ? Colors.white : Colors.black),
                    const SizedBox(height: 12),

                    _buildUpdateStatusWidget(isDark, settings),
                  ],
                ),
              ),

              const SizedBox(height: 20),

              // ── Beginners Guide ──────────────────────────────────
              SectionLabel(text: 'Help & Guide'),
              _buildBeginnersGuide(isDark),

              const SizedBox(height: 20),

              // ── Licensing ────────────────────────────────────────
              SectionLabel(text: 'Licensing & Account'),
              PressableCard(
                padding: const EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            gradient: const LinearGradient(
                              colors: [Colors.amber, Colors.orangeAccent],
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                            ),
                            borderRadius: BorderRadius.circular(12),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.amber.withOpacity(0.3),
                                blurRadius: 8,
                                offset: const Offset(0, 4),
                              ),
                            ],
                          ),
                          child: const Icon(
                            Icons.workspace_premium_rounded,
                            color: Colors.white,
                            size: 24,
                          ),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Mira Sync Premium',
                                style: TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w700,
                                  color: isDark ? AppTheme.textDark : AppTheme.textLight,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                decoration: BoxDecoration(
                                  color: AppTheme.successGreen.withOpacity(0.15),
                                  borderRadius: BorderRadius.circular(6),
                                  border: Border.all(
                                    color: AppTheme.successGreen.withOpacity(0.3),
                                    width: 1,
                                  ),
                                ),
                                child: const Text(
                                  'Active (Lifetime Free)',
                                  style: TextStyle(
                                    fontSize: 10,
                                    fontWeight: FontWeight.w800,
                                    color: AppTheme.successGreen,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: (isDark ? Colors.white : Colors.black).withOpacity(0.04),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: (isDark ? Colors.white : Colors.black).withOpacity(0.08),
                        ),
                      ),
                      child: Text(
                        'Your account has been grandfathered into the Lifetime Purchase tier. All premium file-sharing, network-bridging, and real-time synchronization features are unlocked forever at zero cost.',
                        style: TextStyle(
                          fontSize: 12,
                          color: isDark ? AppTheme.textDarkMuted : AppTheme.textLightMuted,
                          height: 1.4,
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceAround,
                      children: [
                        _buildStoreBadge(isDark, Icons.apple_rounded, 'App Store'),
                        _buildStoreBadge(isDark, Icons.android_rounded, 'Play Store'),
                        _buildStoreBadge(isDark, Icons.window_rounded, 'Windows Store'),
                      ],
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 20),

              // ── Developer Details ────────────────────────────────
              SectionLabel(text: 'Developer Details'),
              PressableCard(
                padding: const EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        MiraAvatar(
                          icon: Icons.badge_rounded,
                          color: AppTheme.pairingPurple,
                          size: 38,
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Miraz',
                                style: TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w700,
                                  color: isDark ? AppTheme.textDark : AppTheme.textLight,
                                ),
                              ),
                              Text(
                                'Lead Architect & Publisher',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: isDark ? AppTheme.textDarkMuted : AppTheme.textLightMuted,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: (isDark ? Colors.white : Colors.black).withOpacity(0.04),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: (isDark ? Colors.white : Colors.black).withOpacity(0.08),
                        ),
                      ),
                      child: Column(
                        children: [
                          _buildDevDetailRow(
                            context,
                            isDark,
                            Icons.email_outlined,
                            'Email ID',
                            'mirazh077@gmail.com',
                            onTap: () async {
                              await Clipboard.setData(const ClipboardData(text: 'mirazh077@gmail.com'));
                              if (context.mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                                  content: const Row(
                                    children: [
                                      Icon(Icons.check_circle_outline, color: Colors.white),
                                      SizedBox(width: 8),
                                      Text('Email copied to clipboard!'),
                                    ],
                                  ),
                                  backgroundColor: AppTheme.successGreen,
                                  behavior: SnackBarBehavior.floating,
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                                ));
                              }
                            },
                          ),
                          const SizedBox(height: 8),
                          _buildDevDetailRow(
                            context,
                            isDark,
                            Icons.contact_support_outlined,
                            'Contact Info',
                            'Support & Inquiries',
                            onTap: () async {
                              await Clipboard.setData(const ClipboardData(text: 'mirazh077@gmail.com'));
                              if (context.mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                                  content: const Row(
                                    children: [
                                      Icon(Icons.info_outline, color: Colors.white),
                                      SizedBox(width: 8),
                                      Text('Copied developer support email.'),
                                    ],
                                  ),
                                  backgroundColor: AppTheme.successGreen,
                                  behavior: SnackBarBehavior.floating,
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                                ));
                              }
                            },
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 20),

              // ── Info ────────────────────────────────────────────
              SectionLabel(text: 'About'),
              PressableCard(
                padding: const EdgeInsets.all(20),
                child: Row(children: [
                  MiraAvatar(icon: Icons.info_outline_rounded, color: AppTheme.accent, size: 38),
                  const SizedBox(width: 14),
                  Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('Mira Sync v$_currentVersion', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700,
                        color: isDark ? AppTheme.textDark : AppTheme.textLight)),
                    Text('Phase 3 · End-to-end encrypted file sync',
                        style: TextStyle(fontSize: 12, color: isDark ? AppTheme.textDarkMuted : AppTheme.textLightMuted)),
                  ])),
                ]),
              ),

              const SizedBox(height: 32),
            ]),
          ),
        ),
      ],
    );
  }
}
class _SettingsTile extends StatelessWidget {
  final IconData icon;
  final Color iconColor;
  final String title;
  final String subtitle;
  final Widget? trailing;
  const _SettingsTile({
    required this.icon,
    required this.iconColor,
    required this.title,
    required this.subtitle,
    this.trailing,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = AppTheme.isDark(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      child: Row(children: [
        MiraAvatar(icon: icon, color: iconColor, size: 36),
        const SizedBox(width: 14),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600,
              color: isDark ? AppTheme.textDark : AppTheme.textLight)),
          Text(subtitle, style: TextStyle(fontSize: 12,
              color: isDark ? AppTheme.textDarkMuted : AppTheme.textLightMuted)),
        ])),
        if (trailing != null) trailing!,
      ]),
    );
  }
}

class _ThemeToggle extends StatelessWidget {
  final bool isDark;
  final VoidCallback onTap;
  const _ThemeToggle({required this.isDark, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 300),
        width: 60, height: 32,
        decoration: BoxDecoration(
          color: isDark ? AppTheme.accentSurface : AppTheme.cardLight2,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: isDark ? AppTheme.accent.withValues(alpha: 0.3) : AppTheme.borderLight),
        ),
        child: Padding(
          padding: const EdgeInsets.all(3),
          child: Row(children: [
            AnimatedSlide(
              duration: const Duration(milliseconds: 250),
              offset: isDark ? const Offset(1.75, 0) : Offset.zero,
              curve: Curves.easeInOutCubic,
              child: Container(
                width: 26, height: 26,
                decoration: BoxDecoration(
                  color: isDark ? AppTheme.accent : Colors.white,
                  borderRadius: BorderRadius.circular(13),
                  boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.15), blurRadius: 4)],
                ),
                child: Icon(isDark ? Icons.dark_mode_rounded : Icons.light_mode_rounded,
                    size: 14, color: isDark ? Colors.white : AppTheme.warningAmber),
              ),
            ),
          ]),
        ),
      ),
    );
  }
}

// ─── Pairing Approval Dialog ──────────────────────────────────────────────────
class _PairingApprovalDialog extends StatelessWidget {
  final PendingPairingRequest request;
  final WidgetRef ref;
  const _PairingApprovalDialog({required this.request, required this.ref});

  @override
  Widget build(BuildContext context) {
    final isDark = AppTheme.isDark(context);
    return Dialog(
      backgroundColor: Colors.transparent,
      child: Container(
        width: 360,
        padding: const EdgeInsets.all(28),
        decoration: BoxDecoration(
          color: isDark ? AppTheme.cardDark : AppTheme.cardLight,
          borderRadius: BorderRadius.circular(AppTheme.r24),
          border: Border.all(color: AppTheme.accent.withValues(alpha: 0.25)),
          boxShadow: AppTheme.glowShadow(AppTheme.accent),
        ),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Container(
            width: 56, height: 56,
            decoration: BoxDecoration(
              color: AppTheme.accent.withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: AppTheme.accent.withValues(alpha: 0.3)),
            ),
            child: Icon(Icons.security_rounded, color: AppTheme.accent, size: 28),
          ).animate().scale(duration: 600.ms, curve: Curves.elasticOut),
          const SizedBox(height: 20),
          Text('Pairing Request',
              style: GoogleFonts.outfit(fontSize: 20, fontWeight: FontWeight.w700,
                  color: isDark ? AppTheme.textDark : AppTheme.textLight)),
          const SizedBox(height: 10),
          Text('${request.deviceName} wants to pair with your device.',
              style: TextStyle(fontSize: 14, color: isDark ? AppTheme.textDarkMuted : AppTheme.textLightMuted),
              textAlign: TextAlign.center),
          const SizedBox(height: 28),
          Row(children: [
            Expanded(child: GlassButton(label: 'Deny', isDestructive: true, isPrimary: false,
                onPressed: () {
                  ref.read(desktopPairingProvider.notifier).denyPairing();
                  Navigator.pop(context);
                })),
            const SizedBox(width: 12),
            Expanded(child: GlassButton(label: 'Allow',
                onPressed: () {
                  ref.read(desktopPairingProvider.notifier).approvePairing();
                  Navigator.pop(context);
                  ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                    content: Text('Paired with ${request.deviceName}!'),
                    backgroundColor: AppTheme.successGreen,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    behavior: SnackBarBehavior.floating,
                  ));
                })),
          ]),
        ]),
      ),
    );
  }
}

// ─── QR Generator Dialog ──────────────────────────────────────────────────────
class _QrGeneratorDialog extends StatelessWidget {
  final DesktopPairingState state;
  final VoidCallback onClose;
  const _QrGeneratorDialog({required this.state, required this.onClose});

  @override
  Widget build(BuildContext context) {
    final isDark = AppTheme.isDark(context);
    return Dialog(
      backgroundColor: Colors.transparent,
      child: Container(
        width: 340,
        padding: const EdgeInsets.all(28),
        decoration: BoxDecoration(
          color: isDark ? AppTheme.cardDark : AppTheme.cardLight,
          borderRadius: BorderRadius.circular(AppTheme.r24),
          border: Border.all(color: AppTheme.accent.withValues(alpha: 0.20)),
          boxShadow: AppTheme.glowShadow(AppTheme.accent),
        ),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Row(children: [
            MiraAvatar(icon: Icons.qr_code_2_rounded, color: AppTheme.accent, size: 40),
            const SizedBox(width: 14),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Pairing QR', style: GoogleFonts.outfit(fontSize: 16, fontWeight: FontWeight.w700,
                  color: isDark ? AppTheme.textDark : AppTheme.textLight)),
              Text('Scan from Mira Sync on mobile',
                  style: TextStyle(fontSize: 12, color: isDark ? AppTheme.textDarkMuted : AppTheme.textLightMuted)),
            ])),
          ]),
          const SizedBox(height: 24),
          if (state.qrPayload != null)
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(AppTheme.r16),
                boxShadow: AppTheme.shadowDark(Colors.black),
              ),
              child: QrImageView(
                data: state.qrPayload!,
                version: QrVersions.auto,
                size: 200,
                gapless: false,
              ),
            ).animate().scale(duration: 500.ms, curve: Curves.elasticOut)
          else
            const SizedBox(height: 200, child: Center(child: CircularProgressIndicator())),
          const SizedBox(height: 20),
          Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            Icon(Icons.timer_outlined, size: 16, color: AppTheme.accent),
            const SizedBox(width: 8),
            Text('Refreshes in ${state.countdown}s',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600,
                    color: isDark ? AppTheme.textDarkMuted : AppTheme.textLightMuted)),
          ]),
          const SizedBox(height: 24),
          GlassButton(label: 'Cancel', isPrimary: false, width: double.infinity, onPressed: onClose),
        ]),
      ),
    );
  }
}

// ─── QR Scanner Sheet ─────────────────────────────────────────────────────────
class _QrScannerSheet extends StatefulWidget {
  final WidgetRef ref;
  final BuildContext parentCtx;
  const _QrScannerSheet({required this.ref, required this.parentCtx});
  @override State<_QrScannerSheet> createState() => _QrScannerSheetState();
}

class _QrScannerSheetState extends State<_QrScannerSheet> {
  late final MobileScannerController _scanner;
  bool _hasPermission = false;
  bool _isChecking = true;

  @override
  void initState() {
    super.initState();
    _scanner = MobileScannerController(detectionSpeed: DetectionSpeed.normal, facing: CameraFacing.back);
    _checkPermission();
  }

  Future<void> _checkPermission() async {
    final status = await Permission.camera.status;
    final granted = status.isGranted ? true : (await Permission.camera.request()).isGranted;
    if (mounted) setState(() { _hasPermission = granted; _isChecking = false; });
  }

  @override
  void dispose() { _scanner.dispose(); super.dispose(); }

  @override
  Widget build(BuildContext context) {
    return Container(
      height: MediaQuery.of(context).size.height * 0.85,
      decoration: const BoxDecoration(
        color: Colors.black,
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      child: Column(children: [
        // Handle
        Container(width: 40, height: 4,
            margin: const EdgeInsets.only(top: 12, bottom: 16),
            decoration: BoxDecoration(color: Colors.white24, borderRadius: BorderRadius.circular(2))),
        // Header
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Row(children: [
            MiraAvatar(icon: Icons.camera_alt_rounded, color: AppTheme.accent, size: 40),
            const SizedBox(width: 14),
            Expanded(child: Text('Scan Pairing QR',
                style: GoogleFonts.outfit(fontSize: 18, fontWeight: FontWeight.w700, color: Colors.white))),
            IconButton(
              onPressed: () => Navigator.pop(context),
              icon: const Icon(Icons.close_rounded, color: Colors.white),
            ),
          ]),
        ),
        const SizedBox(height: 16),
        Expanded(child: _buildBody()),
      ]),
    );
  }

  Widget _buildBody() {
    if (_isChecking) return const Center(child: CircularProgressIndicator(color: Colors.white));

    if (!_hasPermission) {
      return Center(child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          const Icon(Icons.camera_alt_outlined, color: Colors.grey, size: 64),
          const SizedBox(height: 16),
          Text('Camera permission required', textAlign: TextAlign.center,
              style: GoogleFonts.outfit(color: Colors.white, fontSize: 16)),
          const SizedBox(height: 24),
          GlassButton(label: 'Grant Permission', onPressed: _checkPermission),
        ]),
      ));
    }

    final pairingState = widget.ref.watch(mobilePairingProvider);
    widget.ref.listen<MobilePairingState>(mobilePairingProvider, (_, state) {
      if (state.success) {
        Navigator.pop(context);
        ScaffoldMessenger.of(widget.parentCtx).showSnackBar(SnackBar(
          content: const Text('🔗 Device connected!'),
          backgroundColor: AppTheme.successGreen,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          behavior: SnackBarBehavior.floating,
        ));
        widget.ref.read(mobilePairingProvider.notifier).reset();
      } else if (state.error != null) {
        ScaffoldMessenger.of(widget.parentCtx).showSnackBar(SnackBar(
          content: Text(state.error!),
          backgroundColor: AppTheme.errorRed,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          behavior: SnackBarBehavior.floating,
        ));
        widget.ref.read(mobilePairingProvider.notifier).reset();
      }
    });

    if (pairingState.isConnecting) {
      return Center(child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
        CircularProgressIndicator(color: AppTheme.accent),
        const SizedBox(height: 16),
        Text('Establishing Secure Session…',
            style: GoogleFonts.outfit(color: Colors.white, fontWeight: FontWeight.w600)),
      ]));
    }

    return Stack(children: [
      MobileScanner(
        controller: _scanner,
        onDetect: (capture) {
          for (final b in capture.barcodes) {
            final v = b.rawValue;
            if (v != null && v.trim().isNotEmpty) {
              widget.ref.read(mobilePairingProvider.notifier).processScannedQR(v.trim());
              break;
            }
          }
        },
      ),
      // Scan overlay
      Center(child: Container(
        width: 220, height: 220,
        decoration: BoxDecoration(
          border: Border.all(color: AppTheme.accent, width: 2),
          borderRadius: BorderRadius.circular(20),
        ),
      ).animate(onPlay: (c) => c.repeat(reverse: true))
          .custom(duration: 1500.ms, builder: (_, v, child) =>
              Opacity(opacity: 0.5 + 0.5 * v, child: child))),
    ]);
  }
}

class _AndroidStoragePermissionBanner extends StatefulWidget {
  const _AndroidStoragePermissionBanner();

  @override
  State<_AndroidStoragePermissionBanner> createState() => _AndroidStoragePermissionBannerState();
}

class _AndroidStoragePermissionBannerState extends State<_AndroidStoragePermissionBanner> {
  bool _isGranted = true;

  @override
  void initState() {
    super.initState();
    _checkPermission();
  }

  Future<void> _checkPermission() async {
    if (!Platform.isAndroid) return;
    final granted = await Permission.manageExternalStorage.isGranted;
    if (mounted) {
      setState(() {
        _isGranted = granted;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!Platform.isAndroid || _isGranted) return const SizedBox.shrink();

    final isDark = AppTheme.isDark(context);

    return Padding(
      padding: const EdgeInsets.only(bottom: 20),
      child: PressableCard(
        padding: const EdgeInsets.all(16),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            MiraAvatar(
              icon: Icons.gpp_maybe_rounded,
              color: AppTheme.accent,
              size: 40,
            ).animate(onPlay: (controller) => controller.repeat(reverse: true))
             .shimmer(delay: 1500.ms, duration: 1500.ms),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Storage Access Limited',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: isDark ? AppTheme.textDark : AppTheme.textLight,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'To save incoming files to your phone\'s public Downloads gallery, Mira Sync requires the All Files Access permission.',
                    style: TextStyle(
                      fontSize: 12,
                      color: isDark ? AppTheme.textDarkMuted : AppTheme.textLightMuted,
                      height: 1.4,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      GlassButton(
                        label: 'Grant Permission',
                        onPressed: () async {
                          final status = await Permission.manageExternalStorage.request();
                          _checkPermission();
                          if (status.isGranted) {
                            final downloadsPath = '/storage/emulated/0/Download/MiraSyncLite';
                            final dir = Directory(downloadsPath);
                            if (!await dir.exists()) {
                              await dir.create(recursive: true);
                            }
                          }
                        },
                      ),
                      const SizedBox(width: 8),
                      TextButton(
                        onPressed: () {
                          setState(() {
                            _isGranted = true;
                          });
                        },
                        child: Text(
                          'Dismiss',
                          style: TextStyle(
                            fontSize: 12,
                            color: isDark ? AppTheme.textDarkMuted : AppTheme.textLightMuted,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    ).animate().fadeIn(duration: 400.ms).slideY(begin: 0.1, end: 0);
  }
}

