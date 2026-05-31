import 'dart:async';
import 'dart:convert';
import 'dart:io';
import '../storage/local_storage.dart';
import '../networking/http_server_manager.dart';
import '../networking/relay_engine.dart';
import '../logging/logger.dart';
import '../security/encryption_manager.dart';


typedef WebSocketMessageCallback = void Function(
  String senderDeviceId,
  Map<String, dynamic> payload,
);

class WebSocketConnection {
  final String deviceId;
  final WebSocket socket;
  late final StreamSubscription<dynamic> subscription;

  WebSocketConnection({
    required this.deviceId,
    required this.socket,
    required void Function(dynamic data) onData,
    required void Function() onDone,
    required void Function(dynamic err) onError,
  }) {
    socket.pingInterval = const Duration(seconds: 5);
    subscription = socket.listen(onData, onDone: onDone, onError: onError, cancelOnError: true);
  }

  void send(String data) {
    try { socket.add(data); } catch (e) {
      AppLogger.instance.error('WebSocketConnection', 'Send to $deviceId failed: $e');
    }
  }

  Future<void> close() async {
    await subscription.cancel();
    await socket.close();
  }
}

class WebSocketManager {
  WebSocketManager._internal();
  static final WebSocketManager instance = WebSocketManager._internal();

  final Map<String, WebSocketConnection> _connections = {};
  final List<WebSocketMessageCallback> _messageListeners = [];
  final StreamController<String> _connectionStateController = StreamController<String>.broadcast();
  Stream<String> get connectionStateStream => _connectionStateController.stream;
  Map<String, WebSocketConnection> get activeConnections => Map.unmodifiable(_connections);

  final Map<String, int> _reconnectAttempts = {};
  final Map<String, Timer?> _reconnectTimers = {};


  Timer? _networkMonitorTimer;
  Set<String> _lastKnownIps = {};

  void initialize() {
    HttpServerManager.instance.onWebSocketUpgradeRequest = _handleServerUpgrade;
    _startNetworkInterfaceMonitor();
  }

  void _startNetworkInterfaceMonitor() {
    _networkMonitorTimer?.cancel();
    _networkMonitorTimer = Timer.periodic(const Duration(seconds: 5), (_) async {
      try {
        final interfaces = await NetworkInterface.list(
          includeLoopback: false,
          type: InternetAddressType.IPv4,
        );
        final currentIps = <String>{};
        for (final iface in interfaces) {
          for (final addr in iface.addresses) {
            currentIps.add(addr.address);
          }
        }
        
        if (_lastKnownIps.isNotEmpty && !_areSetsEqual(_lastKnownIps, currentIps)) {
          AppLogger.instance.info('WebSocketManager', 'Local network interface change detected: $_lastKnownIps ➔ $currentIps. Triggering auto-reconnect mesh...');
          RelayEngine.instance.autoReconnectAll();
        }
        _lastKnownIps = currentIps;
      } catch (e) {
        AppLogger.instance.warning('WebSocketManager', 'Network interface query failed: $e');
      }
    });
  }

  bool _areSetsEqual(Set<String> a, Set<String> b) {
    if (a.length != b.length) return false;
    return a.containsAll(b);
  }

  void addMessageListener(WebSocketMessageCallback listener) {
    _messageListeners.add(listener);
  }

  void removeMessageListener(WebSocketMessageCallback listener) {
    _messageListeners.remove(listener);
  }

  Future<void> _handleServerUpgrade(HttpRequest request) async {
    final queryParams = request.uri.queryParameters;
    final String clientDeviceId = queryParams['deviceId'] ?? '';
    final String clientToken = queryParams['token'] ?? '';

    final pairedDevices = await LocalStorage.instance.getPairedDevices();
    PairedDevice? deviceRecord;
    for (final d in pairedDevices) {
      if (d.deviceId == clientDeviceId) {
        deviceRecord = d;
        break;
      }
    }

    if (deviceRecord == null || deviceRecord.connectionToken != clientToken) {
      request.response.statusCode = HttpStatus.forbidden;
      await request.response.close();
      return;
    }

    try {
      final socket = await WebSocketTransformer.upgrade(request);
      deviceRecord.lastKnownIp = request.connectionInfo?.remoteAddress.address ?? deviceRecord.lastKnownIp;
      await LocalStorage.instance.addOrUpdatePairedDevice(deviceRecord);
      _registerConnection(clientDeviceId, socket);
    } catch (e) {
      AppLogger.instance.error('WebSocketManager', 'WS Upgrade failed: $e');
    }
  }

  Future<bool> connectToDevice(PairedDevice targetDevice) async {
    if (_connections.containsKey(targetDevice.deviceId)) return true;
    final String url = 'ws://${targetDevice.lastKnownIp}:${targetDevice.lastKnownPort}/ws?deviceId=${LocalStorage.instance.deviceId}&token=${targetDevice.connectionToken}';
    try {
      final socket = await WebSocket.connect(url).timeout(const Duration(seconds: 4));
      _registerConnection(targetDevice.deviceId, socket);
      return true;
    } catch (e) {
      AppLogger.instance.warning('WebSocketManager', 'Connect to ${targetDevice.customName} failed: $e');
      return false;
    }
  }

  void _registerConnection(String peerDeviceId, WebSocket socket) {
    _connections[peerDeviceId]?.close();
    _reconnectTimers[peerDeviceId]?.cancel();
    _reconnectTimers.remove(peerDeviceId);
    _reconnectAttempts.remove(peerDeviceId);

    final conn = WebSocketConnection(
      deviceId: peerDeviceId,
      socket: socket,
      onData: (data) => _onMessageReceived(peerDeviceId, data),
      onDone: () => _onConnectionClosed(peerDeviceId),
      onError: (err) => _onConnectionError(peerDeviceId, err),
    );
    _connections[peerDeviceId] = conn;
    _connectionStateController.add(peerDeviceId);
  }

  void _onMessageReceived(String senderDeviceId, dynamic data) async {
    try {
      if (data is String) {
        final Map<String, dynamic> encryptedPayload = json.decode(data);
        final Map<String, dynamic> payload = await EncryptionManager.instance.decryptPayload(senderDeviceId, encryptedPayload);
        AppLogger.instance.info('WebSocketManager', 'Decrypted packet successfully received from $senderDeviceId');
        for (final listener in _messageListeners) {
          listener(senderDeviceId, payload);
        }
      }
    } catch (e) {
      AppLogger.instance.error('WebSocketManager', 'Parse/Decryption error from $senderDeviceId: $e');
    }
  }

  void _onConnectionClosed(String peerDeviceId) {
    AppLogger.instance.warning('WebSocketManager', 'Connection closed for $peerDeviceId');
    _connections.remove(peerDeviceId);
    _connectionStateController.add(peerDeviceId);
    _triggerReconnection(peerDeviceId);
  }

  void _onConnectionError(String peerDeviceId, dynamic err) {
    AppLogger.instance.error('WebSocketManager', 'Connection error for $peerDeviceId: $err');
    _connections.remove(peerDeviceId);
    _connectionStateController.add(peerDeviceId);
    _triggerReconnection(peerDeviceId);
  }

  void _triggerReconnection(String peerDeviceId) async {
    if (_connections.containsKey(peerDeviceId)) return;

    final pairedDevices = await LocalStorage.instance.getPairedDevices();
    PairedDevice? targetDevice;
    for (final d in pairedDevices) {
      if (d.deviceId == peerDeviceId) {
        targetDevice = d;
        break;
      }
    }

    if (targetDevice == null) {
      AppLogger.instance.warning('WebSocketManager', 'Reconnection skipped: peer $peerDeviceId is not paired.');
      return;
    }

    final attempts = _reconnectAttempts[peerDeviceId] ?? 0;
    if (attempts >= 10) {
      AppLogger.instance.error('WebSocketManager', 'Max reconnection attempts (10) reached for ${targetDevice.customName}.');
      _reconnectAttempts.remove(peerDeviceId);
      return;
    }

    _reconnectAttempts[peerDeviceId] = attempts + 1;
    AppLogger.instance.info('WebSocketManager', 'Reconnecting to ${targetDevice.customName} (attempt ${attempts + 1}/10) in 5 seconds...');

    _reconnectTimers[peerDeviceId]?.cancel();
    _reconnectTimers[peerDeviceId] = Timer(const Duration(seconds: 5), () async {
      if (_connections.containsKey(peerDeviceId)) return;
      final success = await RelayEngine.instance.attemptAutoReconnect(targetDevice!);
      if (success) {
        AppLogger.instance.info('WebSocketManager', 'Successfully reconnected to ${targetDevice.customName}!');
        _reconnectAttempts.remove(peerDeviceId);
      } else {
        _triggerReconnection(peerDeviceId);
      }
    });
  }

  Future<void> sendPacket(String destinationDeviceId, Map<String, dynamic> packet) async {
    final conn = _connections[destinationDeviceId];
    if (conn != null) {
      try {
        final encryptedPacket = await EncryptionManager.instance.encryptPayload(destinationDeviceId, packet);
        conn.send(json.encode(encryptedPacket));
        AppLogger.instance.info('WebSocketManager', 'Encrypted packet successfully sent to $destinationDeviceId');
      } catch (e) {
        AppLogger.instance.error('WebSocketManager', 'Encryption/Send failed for $destinationDeviceId: $e');
      }
    }
  }

  Future<void> broadcastPacket(Map<String, dynamic> packet) async {
    for (final conn in _connections.values) {
      try {
        final encryptedPacket = await EncryptionManager.instance.encryptPayload(conn.deviceId, packet);
        conn.send(json.encode(encryptedPacket));
        AppLogger.instance.info('WebSocketManager', 'Encrypted packet successfully broadcast to ${conn.deviceId}');
      } catch (e) {
        AppLogger.instance.error('WebSocketManager', 'Encryption/Broadcast failed for ${conn.deviceId}: $e');
      }
    }
  }

  Future<void> disconnectAll() async {
    _networkMonitorTimer?.cancel();
    _networkMonitorTimer = null;
    final ids = List<String>.from(_connections.keys);
    for (final id in ids) {
      _reconnectTimers[id]?.cancel();
      await _connections[id]?.close();
      _connections.remove(id);
    }
    _reconnectTimers.clear();
    _reconnectAttempts.clear();
  }
}
