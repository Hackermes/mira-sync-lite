import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:uuid/uuid.dart';
import '../storage/local_storage.dart';
import '../websocket/websocket_manager.dart';
import '../logging/logger.dart';

/// Clipboard sync engine using standard Flutter clipboard (works cross-platform).
class ClipboardManager {
  ClipboardManager._internal();
  static final ClipboardManager instance = ClipboardManager._internal();

  static const _backgroundChannel = MethodChannel('com.mira.sync.mira_sync_lite/background');

  Timer? _clipboardPollTimer;
  String _lastProcessedContent = '';
  final Set<String> _processedMessageIds = {};
  bool _isSyncEnabled = true;
  bool _isInitialized = false;
  String? _pendingIncomingClipboard;

  ServerSocket? _tcpServer;

  void initialize() {
    if (_isInitialized) return;
    _backgroundChannel.setMethodCallHandler(_handleBackgroundCall);
    WebSocketManager.instance.addMessageListener(_handleIncomingMessage);
    _loadSyncPreference();
    if (!Platform.isAndroid) {
      _startTcpListener();
    }
    _isInitialized = true;
  }

  Future<void> _handleBackgroundCall(MethodCall call) async {
    if (!_isSyncEnabled) return;
    try {
      if (call.method == 'otpReceived') {
        final otp = (call.arguments as Map)['otp'] as String?;
        if (otp != null && otp.isNotEmpty) {
          AppLogger.instance.info('ClipboardManager', 'Received background SMS OTP: $otp');
          _lastProcessedContent = otp;
          await _broadcastClipboardContent(otp);
        }
      } else if (call.method == 'clipboardSynced') {
        final text = (call.arguments as Map)['text'] as String?;
        if (text != null && text.isNotEmpty && text != _lastProcessedContent) {
          AppLogger.instance.info('ClipboardManager', 'Received foreground action clipboard sync: $text');
          _lastProcessedContent = text;
          await _broadcastClipboardContent(text);
        }
      }
    } catch (e) {
      AppLogger.instance.error('ClipboardManager', 'Error handling background method call: $e');
    }
  }

  Future<void> _loadSyncPreference() async {
    final settings = await LocalStorage.instance.getSettings();
    _isSyncEnabled = settings.isAutoClipboardSync;
    if (_isSyncEnabled) startClipboardMonitoring();
  }

  void setSyncEnabled(bool enabled) {
    _isSyncEnabled = enabled;
    if (enabled) {
      startClipboardMonitoring();
    } else {
      stopClipboardMonitoring();
    }
  }

  void startClipboardMonitoring() {
    _clipboardPollTimer?.cancel();
    _clipboardPollTimer = Timer.periodic(const Duration(milliseconds: 500), (_) {
      _checkLocalClipboard();
    });
  }

  void stopClipboardMonitoring() {
    _clipboardPollTimer?.cancel();
    _clipboardPollTimer = null;
  }

  /// Call this when app resumes from background to immediately pick up
  /// any clipboard changes that occurred while the app was suspended.
  Future<void> forceCheck() async {
    if (!_isSyncEnabled) return;

    // Restart the polling timer in case it was throttled while in background
    startClipboardMonitoring();

    // Apply any pending incoming clipboard from when we were in the background
    if (_pendingIncomingClipboard != null) {
      final textToWrite = _pendingIncomingClipboard!;
      _pendingIncomingClipboard = null;
      _lastProcessedContent = textToWrite;
      try {
        await Clipboard.setData(ClipboardData(text: textToWrite));
        AppLogger.instance.info('ClipboardManager', 'Applied pending background clipboard text on resume');
      } catch (e) {
        AppLogger.instance.error('ClipboardManager', 'Failed to apply pending clipboard text on resume: $e');
      }
    }

    // Small delay to let the system clipboard settle after app comes to foreground
    await Future.delayed(const Duration(milliseconds: 100));
    await _checkLocalClipboard();
  }

  Future<void> _checkLocalClipboard() async {
    if (!_isSyncEnabled) return;
    try {
      final data = await Clipboard.getData(Clipboard.kTextPlain);
      if (data != null && data.text != null && data.text!.isNotEmpty && data.text != _lastProcessedContent) {
        _lastProcessedContent = data.text!;
        _broadcastClipboardContent(data.text!);
      }
    } catch (e) {
      // Clipboard access can fail when app is in background on Android
    }
  }

  Future<void> _broadcastClipboardContent(String content) async {
    final myId = LocalStorage.instance.deviceId;
    final messageId = const Uuid().v4();
    _processedMessageIds.add(messageId);
    if (_processedMessageIds.length > 100) {
      _processedMessageIds.remove(_processedMessageIds.first);
    }
    final packet = {
      'type': 'clipboard',
      'messageId': messageId,
      'sourceDevice': myId,
      'timestamp': DateTime.now().millisecondsSinceEpoch,
      'content': content,
    };
    await WebSocketManager.instance.broadcastPacket(packet);
  }

  void _handleIncomingMessage(String senderDeviceId, Map<String, dynamic> payload) {
    if (payload['type'] != 'clipboard') return;

    final String messageId = payload['messageId'] as String? ?? '';
    final String sourceDevice = payload['sourceDevice'] as String? ?? '';
    final String content = payload['content'] as String? ?? '';

    final myId = LocalStorage.instance.deviceId;
    if (sourceDevice == myId) return;

    if (_processedMessageIds.contains(messageId)) return;
    if (content == _lastProcessedContent) return;

    _processedMessageIds.add(messageId);
    _lastProcessedContent = content;

    // Check if app is in background on Android
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    final isBackground = lifecycle == AppLifecycleState.paused || lifecycle == AppLifecycleState.detached;

    if (isBackground && Platform.isAndroid) {
      _pendingIncomingClipboard = content;
      AppLogger.instance.info('ClipboardManager', 'App in background on Android. Saved clipboard content as pending.');
    } else {
      try {
        Clipboard.setData(ClipboardData(text: content));
        AppLogger.instance.info('ClipboardManager', 'Set clipboard content successfully.');
      } catch (e) {
        AppLogger.instance.warning('ClipboardManager', 'Failed to set clipboard content: $e. Saving as pending.');
        _pendingIncomingClipboard = content;
      }
    }
  }

  Future<void> _startTcpListener() async {
    try {
      _tcpServer = await ServerSocket.bind(InternetAddress.anyIPv4, 10219);
      _tcpServer!.listen((socket) {
        final List<int> buffer = [];
        socket.listen((data) {
          buffer.addAll(data);
        }, onError: (e) {
          socket.close();
        }, onDone: () {
          try {
            final content = utf8.decode(buffer).trim();
            if (content.isNotEmpty && content != _lastProcessedContent) {
              AppLogger.instance.info('ClipboardManager', 'Received clipboard via raw TCP: $content');
              _lastProcessedContent = content;
              Clipboard.setData(ClipboardData(text: content));
            }
          } catch (e) {
            AppLogger.instance.error('ClipboardManager', 'Error reading raw TCP clipboard data: $e');
          }
          socket.close();
        });
      });
      AppLogger.instance.info('ClipboardManager', 'Raw TCP Clipboard listener started on port 10219');
    } catch (e) {
      AppLogger.instance.error('ClipboardManager', 'Failed to start raw TCP listener: $e');
    }
  }

  void dispose() {
    stopClipboardMonitoring();
    _tcpServer?.close();
    WebSocketManager.instance.removeMessageListener(_handleIncomingMessage);
  }
}
