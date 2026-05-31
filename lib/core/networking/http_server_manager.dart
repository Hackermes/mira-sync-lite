import 'dart:convert';
import 'dart:io';
import 'package:uuid/uuid.dart';
import '../storage/local_storage.dart';
import '../logging/logger.dart';
import '../security/encryption_manager.dart';

typedef PairingApprovalCallback = Future<bool> Function(
  String clientDeviceId,
  String clientDeviceName,
  DeviceType clientDeviceType,
);

class HttpServerManager {
  HttpServerManager._internal();
  static final HttpServerManager instance = HttpServerManager._internal();

  HttpServer? _server;
  int _port = 0;
  String _ipAddress = '127.0.0.1';
  bool _isRunning = false;

  String? _activePairingToken;
  int _activePairingExpiration = 0;

  PairingApprovalCallback? onPairingRequestReceived;
  Future<void> Function(HttpRequest request)? onWebSocketUpgradeRequest;
  Future<void> Function(HttpRequest request)? onUploadRequest;
  Future<void> Function(HttpRequest request)? onDownloadRequest;
  Future<void> Function(HttpRequest request)? onUploadStatusRequest;

  int get port => _port;
  String get ipAddress => _ipAddress;
  bool get isRunning => _isRunning;

  Future<void> startServer() async {
    if (_isRunning) return;
    try {
      _server = await HttpServer.bind(InternetAddress.anyIPv4, 0);
      _port = _server!.port;
      _ipAddress = await _resolveLocalIPAddress() ?? '127.0.0.1';
      _isRunning = true;
      AppLogger.instance.info('HttpServerManager', 'Server at http://$_ipAddress:$_port');
      _server!.listen(_handleRequest, onError: (e) {
        AppLogger.instance.error('HttpServerManager', 'Socket error: $e');
      });
    } catch (e) {
      AppLogger.instance.error('HttpServerManager', 'Failed to start server: $e');
      _isRunning = false;
      rethrow;
    }
  }

  void setActivePairingToken(String token, int lifespanSeconds) {
    _activePairingToken = token;
    _activePairingExpiration = DateTime.now().millisecondsSinceEpoch + (lifespanSeconds * 1000);
  }

  void invalidateActiveToken() {
    _activePairingToken = null;
    _activePairingExpiration = 0;
  }

  Future<String?> _resolveLocalIPAddress() async {
    try {
      final interfaces = await NetworkInterface.list(
        includeLoopback: false,
        type: InternetAddressType.IPv4,
      );
      for (final iface in interfaces) {
        for (final addr in iface.addresses) {
          final ip = addr.address;
          if (!addr.isLoopback && (ip.startsWith('192.168.') || ip.startsWith('10.') || ip.startsWith('172.'))) {
            return ip;
          }
        }
      }
      if (interfaces.isNotEmpty && interfaces.first.addresses.isNotEmpty) {
        return interfaces.first.addresses.first.address;
      }
    } catch (e) {
      AppLogger.instance.error('HttpServerManager', 'Error resolving local IP: $e');
    }
    return null;
  }

  Future<void> _handleRequest(HttpRequest request) async {
    request.response.headers.add('Access-Control-Allow-Origin', '*');
    request.response.headers.add('Access-Control-Allow-Methods', 'GET, POST, OPTIONS');
    request.response.headers.add('Access-Control-Allow-Headers', 'Content-Type, X-Device-Id');

    if (request.method == 'OPTIONS') {
      request.response.statusCode = HttpStatus.ok;
      await request.response.close();
      return;
    }

    final path = request.uri.path;
    try {
      if (path == '/pair' && request.method == 'POST') {
        await _handlePairRequest(request);
      } else if (path == '/ws' && request.method == 'GET') {
        if (onWebSocketUpgradeRequest != null) {
          await onWebSocketUpgradeRequest!(request);
        } else {
          request.response.statusCode = HttpStatus.notFound;
          await request.response.close();
        }
      } else if (path == '/upload' && request.method == 'POST') {
        if (onUploadRequest != null) {
          await onUploadRequest!(request);
        } else {
          request.response.statusCode = HttpStatus.notFound;
          await request.response.close();
        }
      } else if (path == '/upload/status' && request.method == 'GET') {
        if (onUploadStatusRequest != null) {
          await onUploadStatusRequest!(request);
        } else {
          request.response.statusCode = HttpStatus.notFound;
          await request.response.close();
        }
      } else {
        request.response.statusCode = HttpStatus.notFound;
        request.response.write('Not Found');
        await request.response.close();
      }
    } catch (e) {
      AppLogger.instance.error('HttpServerManager', 'Error handling $path: $e');
      try {
        request.response.statusCode = HttpStatus.internalServerError;
        await request.response.close();
      } catch (_) {}
    }
  }

  Future<void> _handlePairRequest(HttpRequest request) async {
    try {
      final bodyString = await utf8.decoder.bind(request).join();
      final Map<String, dynamic> body = json.decode(bodyString);

      final String clientDeviceId = body['deviceId'] as String? ?? '';
      final String clientDeviceName = body['deviceName'] as String? ?? 'Unknown';
      final String clientTypeStr = body['deviceType'] as String? ?? 'android';
      final String clientPairingToken = body['pairingToken'] as String? ?? '';
      final String clientPublicKey = body['publicKey'] as String? ?? '';

      final now = DateTime.now().millisecondsSinceEpoch;
      if (_activePairingToken == null ||
          _activePairingToken != clientPairingToken ||
          now > _activePairingExpiration) {
        request.response.statusCode = HttpStatus.requestTimeout;
        request.response.write(json.encode({'status': 'rejected', 'reason': 'Token expired or invalid'}));
        await request.response.close();
        return;
      }

      if (onPairingRequestReceived != null) {
        final clientType = parseDeviceType(clientTypeStr);
        final bool isApproved = await onPairingRequestReceived!(clientDeviceId, clientDeviceName, clientType);

        if (isApproved) {
          final String connectionToken = const Uuid().v4();
          final mySettings = await LocalStorage.instance.getSettings();

          final pairedDevice = PairedDevice(
            deviceId: clientDeviceId,
            customName: clientDeviceName,
            deviceType: clientType,
            connectionToken: connectionToken,
            lastKnownIp: request.connectionInfo?.remoteAddress.address ?? '127.0.0.1',
            lastKnownPort: 0,
          );
          await LocalStorage.instance.addOrUpdatePairedDevice(pairedDevice);

          // Establish ECDH shared session key
          if (clientPublicKey.isNotEmpty) {
            try {
              await EncryptionManager.instance.establishSessionKey(clientDeviceId, clientPublicKey);
              AppLogger.instance.info('HttpServerManager', 'Session key successfully established with $clientDeviceId during pairing approved.');
            } catch (e) {
              AppLogger.instance.error('HttpServerManager', 'Failed to establish session key with $clientDeviceId: $e');
            }
          } else {
            AppLogger.instance.warning('HttpServerManager', 'Client public key is missing during pairing handshake approval.');
          }

          final myPublicKey = await EncryptionManager.instance.getLocalPublicKeyBase64() ?? '';

          request.response.statusCode = HttpStatus.ok;
          request.response.headers.contentType = ContentType.json;
          request.response.write(json.encode({
            'status': 'approved',
            'deviceId': LocalStorage.instance.deviceId,
            'deviceName': mySettings.deviceName,
            'connectionToken': connectionToken,
            'publicKey': myPublicKey,
          }));
          await request.response.close();
          invalidateActiveToken();
        } else {
          request.response.statusCode = HttpStatus.forbidden;
          request.response.write(json.encode({'status': 'rejected', 'reason': 'Denied by host'}));
          await request.response.close();
        }
      } else {
        request.response.statusCode = HttpStatus.internalServerError;
        await request.response.close();
      }
    } catch (e) {
      AppLogger.instance.error('HttpServerManager', 'Pair request failed: $e');
      request.response.statusCode = HttpStatus.badRequest;
      await request.response.close();
    }
  }

  Future<void> stopServer() async {
    if (!_isRunning) return;
    await _server?.close(force: true);
    _server = null;
    _isRunning = false;
    _port = 0;
  }
}
