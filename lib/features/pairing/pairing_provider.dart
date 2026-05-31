import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/storage/local_storage.dart';
import '../../core/networking/http_server_manager.dart';
import '../../core/websocket/websocket_manager.dart';
import '../../core/security/encryption_manager.dart';
import '../../core/logging/logger.dart';

class PendingPairingRequest {
  final String deviceId;
  final String deviceName;
  final DeviceType deviceType;
  final Completer<bool> completer;
  PendingPairingRequest({
    required this.deviceId,
    required this.deviceName,
    required this.deviceType,
    required this.completer,
  });
}

class DesktopPairingState {
  final String? activeToken;
  final int countdown;
  final String? qrPayload;
  final PendingPairingRequest? pendingRequest;

  const DesktopPairingState({
    this.activeToken,
    this.countdown = 60,
    this.qrPayload,
    this.pendingRequest,
  });

  DesktopPairingState copyWith({
    String? activeToken,
    int? countdown,
    String? qrPayload,
    PendingPairingRequest? Function()? pendingRequest,
  }) {
    return DesktopPairingState(
      activeToken: activeToken ?? this.activeToken,
      countdown: countdown ?? this.countdown,
      qrPayload: qrPayload ?? this.qrPayload,
      pendingRequest:
          pendingRequest != null ? pendingRequest() : this.pendingRequest,
    );
  }
}

class DesktopPairingNotifier extends Notifier<DesktopPairingState> {
  Timer? _countdownTimer;

  @override
  DesktopPairingState build() => const DesktopPairingState();

  Future<void> startPairingProcess() async {
    if (!HttpServerManager.instance.isRunning) {
      await HttpServerManager.instance.startServer();
    }
    HttpServerManager.instance.onPairingRequestReceived =
        _handleIncomingPairingRequest;
    _generateNewPairingToken();
  }

  void _generateNewPairingToken() async {
    _countdownTimer?.cancel();
    final random = Random();
    const chars = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789';
    final token =
        List.generate(8, (i) => chars[random.nextInt(chars.length)]).join();
    const lifespanSeconds = 60;
    final expiresAt =
        DateTime.now().millisecondsSinceEpoch + (lifespanSeconds * 1000);
    HttpServerManager.instance.setActivePairingToken(token, lifespanSeconds);
    final settings = await LocalStorage.instance.getSettings();
    final payloadMap = {
      'deviceId': LocalStorage.instance.deviceId,
      'deviceName': settings.deviceName,
      'ip': HttpServerManager.instance.ipAddress,
      'port': HttpServerManager.instance.port,
      'pairingToken': token,
      'expiresAt': expiresAt,
    };
    state = state.copyWith(
      activeToken: token,
      countdown: lifespanSeconds,
      qrPayload: json.encode(payloadMap),
    );
    _countdownTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (state.countdown <= 1) {
        _generateNewPairingToken();
      } else {
        state = state.copyWith(countdown: state.countdown - 1);
      }
    });
  }

  Future<bool> _handleIncomingPairingRequest(
    String clientDeviceId,
    String clientDeviceName,
    DeviceType clientDeviceType,
  ) async {
    _countdownTimer?.cancel();
    final completer = Completer<bool>();
    state = state.copyWith(
      pendingRequest: () => PendingPairingRequest(
        deviceId: clientDeviceId,
        deviceName: clientDeviceName,
        deviceType: clientDeviceType,
        completer: completer,
      ),
    );
    final bool isApproved = await completer.future;
    state = state.copyWith(pendingRequest: () => null);
    if (!isApproved) {
      _generateNewPairingToken();
    } else {
      _countdownTimer?.cancel();
    }
    return isApproved;
  }

  void approvePairing() => state.pendingRequest?.completer.complete(true);
  void denyPairing() => state.pendingRequest?.completer.complete(false);

  void stopPairing() {
    _countdownTimer?.cancel();
    HttpServerManager.instance.invalidateActiveToken();
    HttpServerManager.instance.onPairingRequestReceived = null;
    state = const DesktopPairingState();
  }
}

final desktopPairingProvider =
    NotifierProvider<DesktopPairingNotifier, DesktopPairingState>(
  DesktopPairingNotifier.new,
);

// ─── Mobile Pairing ──────────────────────────────────────────────────────────

class MobilePairingState {
  final bool isConnecting;
  final String? error;
  final bool success;

  const MobilePairingState({
    this.isConnecting = false,
    this.error,
    this.success = false,
  });
}

class MobilePairingNotifier extends Notifier<MobilePairingState> {
  @override
  MobilePairingState build() => const MobilePairingState();

  Future<void> processScannedQR(String qrString) async {
    if (state.isConnecting) return;
    state = const MobilePairingState(isConnecting: true);
    try {
      if (qrString.startsWith('mira://pair')) {
        state = const MobilePairingState(
          error: 'To pair, click "Generate QR" under Device Pairing on your other device and scan that QR code.',
        );
        return;
      }
      final Map<String, dynamic> payload = json.decode(qrString);
      final String hostDeviceId = payload['deviceId'] as String? ?? '';
      final String hostIp = payload['ip'] as String? ?? '';
      final int hostPort = payload['port'] as int? ?? 0;
      final String token = payload['pairingToken'] as String? ?? '';
      final int expiresAt = payload['expiresAt'] as int? ?? 0;

      if (DateTime.now().millisecondsSinceEpoch > expiresAt) {
        state = const MobilePairingState(error: 'QR code has expired.');
        return;
      }

      final settings = await LocalStorage.instance.getSettings();
      final myId = LocalStorage.instance.deviceId;
      final clientType = Platform.isAndroid
          ? 'android'
          : (Platform.isMacOS ? 'macos' : 'windows');
      final myPublicKey = await EncryptionManager.instance.getLocalPublicKeyBase64() ?? '';

      final client = HttpClient();
      client.connectionTimeout = const Duration(seconds: 10);
      final uri = Uri.parse('http://$hostIp:$hostPort/pair');
      final request = await client.postUrl(uri);
      request.headers.contentType = ContentType.json;
      request.write(json.encode({
        'deviceId': myId,
        'deviceName': settings.deviceName,
        'deviceType': clientType,
        'pairingToken': token,
        'publicKey': myPublicKey,
      }));
      final response = await request.close();
      final responseBody = await utf8.decoder.bind(response).join();
      client.close();

      if (response.statusCode == HttpStatus.ok) {
        final Map<String, dynamic> resBody = json.decode(responseBody);
        final String connectionToken = resBody['connectionToken'] as String;
        final String approvedHostName = resBody['deviceName'] as String;
        final String hostPublicKey = resBody['publicKey'] as String? ?? '';
        final hostType =
            Platform.isMacOS ? DeviceType.macos : DeviceType.windows;

        final pairedDevice = PairedDevice(
          deviceId: hostDeviceId,
          customName: approvedHostName,
          deviceType: hostType,
          connectionToken: connectionToken,
          lastKnownIp: hostIp,
          lastKnownPort: hostPort,
        );
        await LocalStorage.instance.addOrUpdatePairedDevice(pairedDevice);

        // Establish ECDH shared session key on client side
        if (hostPublicKey.isNotEmpty) {
          try {
            await EncryptionManager.instance.establishSessionKey(hostDeviceId, hostPublicKey);
            AppLogger.instance.info('MobilePairingNotifier', 'Session key successfully established with host $hostDeviceId during pairing approved.');
          } catch (e) {
            AppLogger.instance.error('MobilePairingNotifier', 'Failed to establish session key with host $hostDeviceId: $e');
          }
        } else {
          AppLogger.instance.warning('MobilePairingNotifier', 'Host public key is missing during pairing handshake approval.');
        }
        final wsConnected =
            await WebSocketManager.instance.connectToDevice(pairedDevice);
        if (wsConnected) {
          state = const MobilePairingState(success: true);
        } else {
          state = const MobilePairingState(
              error: 'Paired but WebSocket connection failed.');
        }
      } else if (response.statusCode == HttpStatus.forbidden) {
        state = const MobilePairingState(error: 'Host denied connection.');
      } else if (response.statusCode == HttpStatus.requestTimeout) {
        state = const MobilePairingState(error: 'Token expired on host.');
      } else {
        state = MobilePairingState(
            error: 'Server error: ${response.statusCode}');
      }
    } catch (e) {
      state = const MobilePairingState(
          error: 'Connection failed. Check your network.');
    }
  }

  void reset() => state = const MobilePairingState();
}

final mobilePairingProvider =
    NotifierProvider<MobilePairingNotifier, MobilePairingState>(
  MobilePairingNotifier.new,
);
