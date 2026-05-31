import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/storage/local_storage.dart';
import '../../core/websocket/websocket_manager.dart';
import '../../core/logging/logger.dart';

enum DeviceConnectionState { active, background, offline }

class DeviceStateInfo {
  final PairedDevice device;
  final DeviceConnectionState connectionState;

  DeviceStateInfo({
    required this.device,
    required this.connectionState,
  });

  DeviceStateInfo copyWith({
    DeviceConnectionState? connectionState,
    PairedDevice? device,
  }) {
    return DeviceStateInfo(
      device: device ?? this.device,
      connectionState: connectionState ?? this.connectionState,
    );
  }
}

class ConnectionStateNotifier extends Notifier<Map<String, DeviceStateInfo>> {
  StreamSubscription<String>? _wsSubscription;

  @override
  Map<String, DeviceStateInfo> build() {
    // Listen for WebSocket connection changes
    _wsSubscription = WebSocketManager.instance.connectionStateStream.listen((_) {
      _refreshConnectionStates();
    });

    // Listen for state telemetry messages
    WebSocketManager.instance.addMessageListener(_handleIncomingTelemetry);

    // Initial load
    final initialMap = <String, DeviceStateInfo>{};
    _loadInitialDevices(initialMap);
    return initialMap;
  }

  Future<void> _loadInitialDevices(Map<String, DeviceStateInfo> map) async {
    final paired = await LocalStorage.instance.getPairedDevices();
    final activeConns = WebSocketManager.instance.activeConnections;
    for (final dev in paired) {
      final isConnected = activeConns.containsKey(dev.deviceId);
      map[dev.deviceId] = DeviceStateInfo(
        device: dev,
        connectionState: isConnected ? DeviceConnectionState.active : DeviceConnectionState.offline,
      );
    }
    state = Map.from(map);
  }

  Future<void> _refreshConnectionStates() async {
    final paired = await LocalStorage.instance.getPairedDevices();
    final activeConns = WebSocketManager.instance.activeConnections;
    final updated = <String, DeviceStateInfo>{};

    for (final dev in paired) {
      final isConnected = activeConns.containsKey(dev.deviceId);
      final currentInfo = state[dev.deviceId];
      DeviceConnectionState connState = DeviceConnectionState.offline;

      if (isConnected) {
        // If it was already marked background, preserve it; otherwise active.
        if (currentInfo != null && currentInfo.connectionState == DeviceConnectionState.background) {
          connState = DeviceConnectionState.background;
        } else {
          connState = DeviceConnectionState.active;
        }
      }

      updated[dev.deviceId] = DeviceStateInfo(
        device: dev,
        connectionState: connState,
      );
    }
    state = updated;
  }

  void _handleIncomingTelemetry(String senderDeviceId, Map<String, dynamic> payload) {
    if (payload['type'] == 'peer_state') {
      final String? stateStr = payload['state'] as String?;
      AppLogger.instance.info('ConnectionStateNotifier', 'Peer $senderDeviceId sent connection state: $stateStr');
      if (stateStr != null) {
        DeviceConnectionState? newState;
        if (stateStr == 'active') {
          newState = DeviceConnectionState.active;
        } else if (stateStr == 'background') {
          newState = DeviceConnectionState.background;
        } else if (stateStr == 'offline') {
          newState = DeviceConnectionState.offline;
        }

        if (newState != null && state.containsKey(senderDeviceId)) {
          final current = state[senderDeviceId]!;
          state = {
            ...state,
            senderDeviceId: current.copyWith(connectionState: newState),
          };
        }
      }
    }
  }

  Future<void> updatePeerState(String deviceId, DeviceConnectionState newState) async {
    if (state.containsKey(deviceId)) {
      state = {
        ...state,
        deviceId: state[deviceId]!.copyWith(connectionState: newState),
      };
    }
  }

  void dispose() {
    _wsSubscription?.cancel();
    WebSocketManager.instance.removeMessageListener(_handleIncomingTelemetry);
  }
}

final connectionStateProvider =
    NotifierProvider<ConnectionStateNotifier, Map<String, DeviceStateInfo>>(
  ConnectionStateNotifier.new,
);
