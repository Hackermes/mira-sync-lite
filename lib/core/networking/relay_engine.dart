import 'dart:async';
import '../storage/local_storage.dart';
import 'udp_discovery.dart';
import '../websocket/websocket_manager.dart';
import '../logging/logger.dart';

class RelayEngine {
  RelayEngine._internal();
  static final RelayEngine instance = RelayEngine._internal();

  /// Attempts silent background reconnect to a paired device using the priority ladder:
  /// Direct Connect -> UDP Discovery -> WebSocket Restore.
  Future<bool> attemptAutoReconnect(PairedDevice device) async {
    AppLogger.instance.info(
      'RelayEngine',
      'Initiating reconnect ladder for paired device: ${device.customName}',
    );

    // ---------------- LADDER STEP 1: Direct Connect ----------------
    AppLogger.instance.info('RelayEngine', '[Step 1] Attempting direct socket probe to ${device.lastKnownIp}:${device.lastKnownPort}');
    final bool directSuccess = await WebSocketManager.instance.connectToDevice(device);
    if (directSuccess) {
      AppLogger.instance.info('RelayEngine', 'Direct connection restored successfully.');
      return true;
    }

    // ---------------- LADDER STEP 2: UDP Discovery ----------------
    AppLogger.instance.info('RelayEngine', '[Step 2] Probe failed. Triggering local UDP discovery...');
    
    // Start listening if not already
    await UdpDiscovery.instance.startListening();

    final Completer<PairedDevice?> udpCompleter = Completer<PairedDevice?>();
    
    // Listen to raw messages to intercept Pongs from our target device
    void listener(String senderId, Map<String, dynamic> payload) {
      if (senderId == device.deviceId && payload['type'] == 'pong') {
        final String newIp = payload['ip'] as String? ?? '';
        final int newPort = payload['port'] as int? ?? 0;
        AppLogger.instance.info('RelayEngine', 'UDP Pong from ${device.customName} ($newIp:$newPort)');
        device.lastKnownIp = newIp;
        device.lastKnownPort = newPort;
        if (!udpCompleter.isCompleted) udpCompleter.complete(device);
      }
    }

    WebSocketManager.instance.addMessageListener(listener);
    
    // Broadcast ping
    await UdpDiscovery.instance.broadcastDiscoveryPing();

    // Await up to 3 seconds for dynamic resolution
    PairedDevice? resolvedDevice;
    try {
      resolvedDevice = await udpCompleter.future.timeout(const Duration(seconds: 3));
    } catch (_) {
      AppLogger.instance.warning('RelayEngine', 'UDP discovery query timed out.');
    } finally {
      WebSocketManager.instance.removeMessageListener(listener);
    }

    if (resolvedDevice != null) {
      // ---------------- LADDER STEP 3: WebSocket Restore ----------------
      AppLogger.instance.info('RelayEngine', '[Step 3] Re-initiating persistent WebSocket upgrade...');
      final bool restoreSuccess = await WebSocketManager.instance.connectToDevice(resolvedDevice);
      if (restoreSuccess) {
        // Save new dynamic parameters to local database
        await LocalStorage.instance.addOrUpdatePairedDevice(resolvedDevice);
        AppLogger.instance.info('RelayEngine', 'P2P mesh restored via local UDP mapping.');
        return true;
      }
    }

    // ---------------- STEP 4: All Failed ----------------
    AppLogger.instance.error('RelayEngine', 'Failed to reconnect. Devices Not Reachable.');
    return false;
  }

  /// Bulk triggers auto-reconnections on launch across all paired device logs.
  Future<void> autoReconnectAll() async {
    final pairedList = await LocalStorage.instance.getPairedDevices();
    if (pairedList.isEmpty) return;

    AppLogger.instance.info('RelayEngine', 'Running bulk launch mesh reconnections (${pairedList.length} devices)');
    for (final device in pairedList) {
      // Run asynchronously so devices don't block main startup thread
      unawaited(attemptAutoReconnect(device));
    }
  }
}
