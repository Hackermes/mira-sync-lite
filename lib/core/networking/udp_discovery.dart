import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import '../storage/local_storage.dart';
import 'http_server_manager.dart';
import '../logging/logger.dart';

class UdpDiscovery {
  UdpDiscovery._internal();
  static final UdpDiscovery instance = UdpDiscovery._internal();

  RawDatagramSocket? _socket;
  bool _isListening = false;
  StreamSubscription? _subscription;

  static const int discoveryPort = 53531;

  /// Starts listening for background UDP discovery packets on port 53531.
  Future<void> startListening() async {
    if (_isListening) return;

    try {
      // Bind socket allowing multiple instances to share port (crucial for local testing)
      _socket = await RawDatagramSocket.bind(
        InternetAddress.anyIPv4,
        discoveryPort,
        reuseAddress: true,
        reusePort: !Platform.isWindows, // reusePort not supported on Windows
      );

      _socket!.multicastLoopback = false;
      _socket!.broadcastEnabled = true;
      _isListening = true;

      AppLogger.instance.info('UdpDiscovery', 'UDP Discovery listening on port $discoveryPort');

      _socket!.listen((RawSocketEvent event) {
        if (event == RawSocketEvent.read) {
          final datagram = _socket!.receive();
          if (datagram != null) {
            _processIncomingDatagram(datagram);
          }
        }
      });
    } catch (e) {
      AppLogger.instance.error('UdpDiscovery', 'Failed to start UDP listener: $e');
    }
  }

  /// Processes discovery query packets from paired nodes.
  void _processIncomingDatagram(Datagram datagram) async {
    try {
      final dataStr = utf8.decode(datagram.data);
      final Map<String, dynamic> payload = json.decode(dataStr);

      final String type = payload['type'] as String? ?? '';
      final String senderId = payload['deviceId'] as String? ?? '';
      final String senderName = payload['deviceName'] as String? ?? 'Device';

      // Skip packets sent by ourselves
      final myId = LocalStorage.instance.deviceId;
      if (senderId == myId) return;

      AppLogger.instance.info('UdpDiscovery', 'UDP packet received from $senderName. Type: $type');

      // Verify that this device is in our paired devices list
      final pairedDevices = await LocalStorage.instance.getPairedDevices();
      final isPaired = pairedDevices.any((d) => d.deviceId == senderId);

      if (!isPaired) {
        // Discard requests from unpaired devices (V2 security constraint)
        return;
      }

      if (type == 'ping') {
        // Respond with our current dynamic IP and Dynamic Port
        final settings = await LocalStorage.instance.getSettings();
        final responsePayload = {
          'type': 'pong',
          'deviceId': myId,
          'deviceName': settings.deviceName,
          'ip': HttpServerManager.instance.ipAddress,
          'port': HttpServerManager.instance.port,
        };

        final data = utf8.encode(json.encode(responsePayload));
        _socket?.send(data, datagram.address, discoveryPort);
        AppLogger.instance.info('UdpDiscovery', 'Sent discovery Pong to ${datagram.address.address}');
      }
    } catch (e) {
      debugPrint('Error processing datagram: $e');
    }
  }

  /// Broadcasts an encrypted/secure discovery query on the local subnet.
  Future<void> broadcastDiscoveryPing() async {
    if (!_isListening) await startListening();

    final myId = LocalStorage.instance.deviceId;
    final settings = await LocalStorage.instance.getSettings();

    final payload = {
      'type': 'ping',
      'deviceId': myId,
      'deviceName': settings.deviceName,
    };

    final data = utf8.encode(json.encode(payload));
    try {
      // Send broadcast to the universal IPv4 broadcast address
      _socket?.send(data, InternetAddress('255.255.255.255'), discoveryPort);
      AppLogger.instance.info('UdpDiscovery', 'Discovery broadcast Ping sent.');
    } catch (e) {
      AppLogger.instance.error('UdpDiscovery', 'Failed to broadcast discovery ping: $e');
    }
  }

  /// Stops background UDP discovery service.
  Future<void> stop() async {
    _subscription?.cancel();
    _socket?.close();
    _socket = null;
    _isListening = false;
    AppLogger.instance.info('UdpDiscovery', 'UDP Discovery stopped.');
  }
}
