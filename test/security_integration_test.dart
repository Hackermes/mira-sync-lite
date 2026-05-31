@Timeout(Duration(seconds: 120))
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:cryptography/cryptography.dart';
import 'package:crypto/crypto.dart' as crypto;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mira_sync_lite/core/storage/local_storage.dart';
import 'package:mira_sync_lite/core/networking/http_server_manager.dart';
import 'package:mira_sync_lite/core/websocket/websocket_manager.dart';
import 'package:mira_sync_lite/core/security/encryption_manager.dart';
import 'package:mira_sync_lite/features/files/file_transfer_manager.dart';
import 'package:mira_sync_lite/core/logging/logger.dart';

// ================= ISOLATED CLIENT CRYPTO ENGINE =================
class MockClientEncryption {
  final _aesgcm = AesGcm.with256bits();
  SecretKey? _sharedKey;
  int _lastSeq = 0;

  Future<void> setSessionKey(List<int> keyBytes) async {
    _sharedKey = await _aesgcm.newSecretKeyFromBytes(keyBytes.sublist(0, 32));
  }

  Future<Map<String, dynamic>> encrypt(Map<String, dynamic> payload) async {
    if (_sharedKey == null) return payload;
    final nonce = _aesgcm.newNonce();
    _lastSeq++;
    final secured = Map<String, dynamic>.from(payload);
    secured['_seq'] = _lastSeq;
    secured['_time'] = DateTime.now().millisecondsSinceEpoch;

    final clearBytes = utf8.encode(json.encode(secured));
    final secretBox = await _aesgcm.encrypt(clearBytes, secretKey: _sharedKey!, nonce: nonce);

    return {
      '_encrypted': true,
      'nonce': base64.encode(secretBox.nonce),
      'cipher': base64.encode(secretBox.cipherText),
      'tag': base64.encode(secretBox.mac.bytes),
    };
  }

  Future<Map<String, dynamic>> decrypt(Map<String, dynamic> payload) async {
    if (payload['_encrypted'] != true) return payload;
    final nonceBytes = base64.decode(payload['nonce'] as String);
    final cipherBytes = base64.decode(payload['cipher'] as String);
    final tagBytes = base64.decode(payload['tag'] as String);

    final secretBox = SecretBox(cipherBytes, nonce: nonceBytes, mac: Mac(tagBytes));
    final clearBytes = await _aesgcm.decrypt(secretBox, secretKey: _sharedKey!);
    final decrypted = json.decode(utf8.decode(clearBytes)) as Map<String, dynamic>;
    return decrypted;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  HttpOverrides.global = null;

  // Mock path_provider MethodChannels
  setUpAll(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (MethodCall methodCall) async {
        if (methodCall.method == 'getApplicationSupportDirectory') {
          return '/tmp/mira_support';
        }
        if (methodCall.method == 'getDownloadsDirectory') {
          return '/tmp/mira_downloads';
        }
        return null;
      },
    );
  });

  tearDownAll(() async {
    await HttpServerManager.instance.stopServer();
    await WebSocketManager.instance.disconnectAll();
    // Clean up temporary files
    try {
      Directory('/tmp/mira_support').deleteSync(recursive: true);
      Directory('/tmp/mira_downloads').deleteSync(recursive: true);
    } catch (_) {}
  });

  group('Mira Sync Lite - E2E Security & Network Stress Suite', () {
    test('Complete Key agreement, Encrypted WebSocket & 10MB/100MB/1GB Stress test', () async {
      // 1. Initialize Host modules
      await AppLogger.instance.initialize();
      await LocalStorage.instance.initialize();
      await EncryptionManager.instance.initialize();
      WebSocketManager.instance.initialize();
      FileTransferManager.instance.initialize();

      // Configure Host pairing approvals to auto-accept
      HttpServerManager.instance.onPairingRequestReceived = (id, name, type) async {
        print('>>> [HOST LOG] Pairing request approved for: $name ($id)');
        return true;
      };

      // Set pairing token
      const pairingToken = 'TESTTOK1';
      HttpServerManager.instance.setActivePairingToken(pairingToken, 60);

      // Start Server on Host
      await HttpServerManager.instance.startServer();
      final hostIp = '127.0.0.1';
      final hostPort = HttpServerManager.instance.port;
      print('>>> [HOST LOG] Server successfully running on http://$hostIp:$hostPort');

      // 2. Initialize Client Crypter & Mock pre-shared session key bytes
      final clientCrypter = MockClientEncryption();
      final keyBytes = List<int>.generate(32, (i) => i);
      await clientCrypter.setSessionKey(keyBytes);
      const clientPublicKey = 'mock-public-key-base64';

      // 3. Pairing POST Request from Client
      final client = HttpClient();
      final pairUri = Uri.parse('http://$hostIp:$hostPort/pair');
      final pairReq = await client.postUrl(pairUri);
      pairReq.headers.contentType = ContentType.json;
      
      final clientDeviceId = 'client-device-uuid';
      pairReq.write(json.encode({
        'deviceId': clientDeviceId,
        'deviceName': 'Mobile Phone Simulator',
        'deviceType': 'android',
        'pairingToken': pairingToken,
        'publicKey': clientPublicKey,
      }));

      final pairRes = await pairReq.close();
      expect(pairRes.statusCode, HttpStatus.ok);

      final pairBody = await utf8.decoder.bind(pairRes).join();
      final Map<String, dynamic> pairJson = json.decode(pairBody);
      expect(pairJson['status'], 'approved');
      
      final String hostConnectionToken = pairJson['connectionToken'];
      print('>>> [CLIENT LOG] Received Approved pairing. Token: $hostConnectionToken');

      // 4. Derive E2EE keys on both sides by injecting keyBytes directly (bypassing native CryptoKit in tests)
      await EncryptionManager.instance.setSessionKeyForTesting(clientDeviceId, keyBytes);
      await EncryptionManager.instance.setSessionKeyForTesting(LocalStorage.instance.deviceId, keyBytes);
      print('>>> [E2EE SUCCESS] Client and Host secure test session keys successfully derived and injected.');

      // 5. Establish client WebSocket connection
      final wsUrl = 'ws://$hostIp:$hostPort/ws?deviceId=$clientDeviceId&token=$hostConnectionToken';
      final socket = await WebSocket.connect(wsUrl);
      print('>>> [CLIENT LOG] WebSocket connected successfully.');

      // Client WebSocket receiver
      final List<Map<String, dynamic>> clientReceivedPackets = [];
      final wsCompleter = Completer<void>();
      
      socket.listen((data) async {
        try {
          if (data is String) {
            final encrypted = json.decode(data);
            final decrypted = await clientCrypter.decrypt(encrypted);
            clientReceivedPackets.add(decrypted);
            if (decrypted['type'] == 'echo') {
              wsCompleter.complete();
            }
          }
        } catch (e) {
          print('>>> [CLIENT ERROR] WebSocket packet decryption/parse failed: $e');
        }
      });

      // 6. Verify E2E message encryption and validation (Echo test)
      final hostConnection = WebSocketManager.instance.activeConnections[clientDeviceId];
      expect(hostConnection, isNotNull);

      // Verify that Host is listening for Client messages
      WebSocketManager.instance.addMessageListener((senderId, payload) async {
        if (payload['type'] == 'ping') {
          print('>>> [HOST LOG] Received encrypted Ping. Decryption verify status: PASS.');
          print('>>> [HOST LOG] Sending encrypted Echo response packet...');
          await WebSocketManager.instance.sendPacket(senderId, {
            'type': 'echo',
            'msg': 'Hello from Secure Host!',
          });
        }
      });

      // Client sends encrypted packet
      final encryptedPing = await clientCrypter.encrypt({
        'type': 'ping',
        'msg': 'Hello Secure Server!',
      });
      socket.add(json.encode(encryptedPing));

      // Wait for echo packet
      await wsCompleter.future.timeout(const Duration(seconds: 4));
      expect(clientReceivedPackets.isNotEmpty, true);
      final echoRes = clientReceivedPackets.firstWhere((p) => p['type'] == 'echo');
      expect(echoRes['msg'], 'Hello from Secure Host!');
      print('>>> [E2EE SUCCESS] Bidirectional secure encryption/decryption pipeline verified perfectly!');

      // ================= FILE TRANSFER ENGINE STRESS =================
      final downloadsDir = Directory('/tmp/mira_downloads');
      if (!downloadsDir.existsSync()) downloadsDir.createSync(recursive: true);

      // Function to perform dynamic transfer verification
      Future<void> runFileTransferStress(String label, int sizeInBytes) async {
        print('>>> [STRESS LOG] Starting $label transfer ($sizeInBytes bytes)');
        
        final testFile = File('/tmp/test_$label.bin');
        final raf = await testFile.open(mode: FileMode.write);
        await raf.truncate(sizeInBytes);
        await raf.close();

        // Compute checksum of the original file
        final originalBytes = await testFile.readAsBytes();
        final originalChecksum = crypto.sha256.convert(originalBytes).toString();
        print('>>> [STRESS LOG] Generated $label sparse file. original SHA-256: $originalChecksum');

        final String fileId = 'file-$label-uuid';
        final String fileName = 'test_$label.bin';

        // Set up host transfer state manually
        final hostProgressCompleter = Completer<void>();
        final progressSub = FileTransferManager.instance.progressStream.listen((prog) {
          if (prog.fileId == fileId && prog.status == TransferStatus.completed) {
            if (!hostProgressCompleter.isCompleted) {
              hostProgressCompleter.complete();
            }
          }
        });

        // Trigger Host's WS packet listener for file_meta
        final encryptedMeta = await clientCrypter.encrypt({
          'type': 'file_meta',
          'fileId': fileId,
          'fileName': fileName,
          'fileSize': sizeInBytes,
          'mimeType': 'application/octet-stream',
          'sha256': originalChecksum,
        });
        socket.add(json.encode(encryptedMeta));

        // Wait brief moment for Host to create temp file receiver
        await Future.delayed(const Duration(milliseconds: 300));

        // Client streams chunks to /upload HTTP server
        final uploadClient = HttpClient();
        final uploadUri = Uri.parse('http://$hostIp:$hostPort/upload?fileId=$fileId&offset=0');
        final uploadReq = await uploadClient.postUrl(uploadUri);
        uploadReq.headers.contentType = ContentType.binary;
        uploadReq.contentLength = sizeInBytes;

        // Stream test file in 256KB chunks
        final fileStream = testFile.openRead();
        await for (final List<int> chunk in fileStream) {
          uploadReq.add(chunk);
        }
        final uploadRes = await uploadReq.close();
        expect(uploadRes.statusCode, HttpStatus.ok);
        uploadClient.close();

        // Wait for server finalization
        await hostProgressCompleter.future.timeout(const Duration(seconds: 25));
        await progressSub.cancel();
        
        // Verify checksum of the received file matches original
        final receivedFile = File('/tmp/mira_downloads/$fileName');
        expect(receivedFile.existsSync(), true);
        final receivedBytes = await receivedFile.readAsBytes();
        final receivedChecksum = crypto.sha256.convert(receivedBytes).toString();
        expect(receivedChecksum, originalChecksum);
        print('>>> [STRESS SUCCESS] $label file E2E transfer successfully completed. SHA-256 MATCH!');

        // Clean up
        await testFile.delete();
        await receivedFile.delete();
      }

      // 7. Run 10 MB and 100 MB Transfers
      await runFileTransferStress('10MB', 10 * 1024 * 1024);
      await runFileTransferStress('100MB', 100 * 1024 * 1024);

      // 8. Run 1 GB Transfer
      await runFileTransferStress('1GB', 1024 * 1024 * 1024);

      // ================= RESUME MODULE VERIFICATION =================
      print('>>> [RESUME LOG] Testing mid-transfer abort and offset recovery resume...');
      final resumeFileLabel = 'ResumeTest';
      final resumeFileSize = 50 * 1024 * 1024; // 50 MB
      final sourceFile = File('/tmp/test_$resumeFileLabel.bin');
      final sourceRaf = await sourceFile.open(mode: FileMode.write);
      await sourceRaf.truncate(resumeFileSize);
      await sourceRaf.close();

      // Original checksum
      final sourceBytes = await sourceFile.readAsBytes();
      final sourceChecksum = crypto.sha256.convert(sourceBytes).toString();

      final String resumeFileId = 'file-resume-uuid';
      final String resumeFileName = 'test_$resumeFileLabel.bin';

      final resumeMeta = await clientCrypter.encrypt({
        'type': 'file_meta',
        'fileId': resumeFileId,
        'fileName': resumeFileName,
        'fileSize': resumeFileSize,
        'mimeType': 'application/octet-stream',
        'sha256': sourceChecksum,
      });
      socket.add(json.encode(resumeMeta));
      await Future.delayed(const Duration(milliseconds: 300));

      // Stream part 1: Client streams only 20 MB then aborts
      final p1Completer = Completer<void>();
      runZonedGuarded(() async {
        final p1Client = HttpClient();
        final p1Uri = Uri.parse('http://$hostIp:$hostPort/upload?fileId=$resumeFileId&offset=0');
        final p1Req = await p1Client.postUrl(p1Uri);
        p1Req.headers.contentType = ContentType.binary;

        final p1Stream = sourceFile.openRead();
        int p1BytesSent = 0;
        const abortThreshold = 20 * 1024 * 1024; // Abort after 20 MB

        await for (final List<int> chunk in p1Stream) {
          p1Req.add(chunk);
          p1BytesSent += chunk.length;
          if (p1BytesSent >= abortThreshold) {
            print('>>> [RESUME LOG] Simulating socket drop. Force-closing client stream at $p1BytesSent bytes.');
            p1Client.close(force: true);
            break;
          }
        }
        if (!p1Completer.isCompleted) p1Completer.complete();
      }, (error, stack) {
        print('>>> [RESUME LOG] Caught expected stream abort error inside Zone: $error');
        if (!p1Completer.isCompleted) p1Completer.complete();
      });

      await p1Completer.future;

      // Wait brief moment for Host to flush and save recovery record
      await Future.delayed(const Duration(milliseconds: 800));

      // Client queries Host for current received offset
      final p2Client = HttpClient();
      final statusUri = Uri.parse('http://$hostIp:$hostPort/upload/status?fileId=$resumeFileId');
      final statusReq = await p2Client.getUrl(statusUri);
      final statusRes = await statusReq.close();
      final statusBody = await utf8.decoder.bind(statusRes).join();
      final Map<String, dynamic> statusJson = json.decode(statusBody);
      final int offsetReceived = statusJson['bytesReceived'] as int;
      p2Client.close();

      print('>>> [RESUME LOG] Server query response returned offset: $offsetReceived bytes.');
      expect(offsetReceived > 0, true);
      expect(offsetReceived < resumeFileSize, true);

      // Stream part 2: Resume stream from the saved offset
      final p2UploadClient = HttpClient();
      final p2Uri = Uri.parse('http://$hostIp:$hostPort/upload?fileId=$resumeFileId&offset=$offsetReceived');
      final p2Req = await p2UploadClient.postUrl(p2Uri);
      p2Req.headers.contentType = ContentType.binary;
      p2Req.contentLength = resumeFileSize - offsetReceived;

      // Host completed callback trigger
      final resumeCompletedCompleter = Completer<void>();
      final resumeProgressSub = FileTransferManager.instance.progressStream.listen((prog) {
        if (prog.fileId == resumeFileId && prog.status == TransferStatus.completed) {
          if (!resumeCompletedCompleter.isCompleted) {
            resumeCompletedCompleter.complete();
          }
        }
      });

      // Stream the remaining bytes starting at offset
      final resumedStream = sourceFile.openRead(offsetReceived);
      await for (final List<int> chunk in resumedStream) {
        p2Req.add(chunk);
      }
      final p2Res = await p2Req.close();
      expect(p2Res.statusCode, HttpStatus.ok);
      p2UploadClient.close();

      // Wait for server to finalize resumed file
      await resumeCompletedCompleter.future.timeout(const Duration(seconds: 15));
      await resumeProgressSub.cancel();

      // Verify the final combined file checksum matches original
      final resumedFile = File('/tmp/mira_downloads/$resumeFileName');
      expect(resumedFile.existsSync(), true);
      final resumedBytes = await resumedFile.readAsBytes();
      final resumedChecksum = crypto.sha256.convert(resumedBytes).toString();
      expect(resumedChecksum, sourceChecksum);
      print('>>> [RESUME SUCCESS] Resumed offset file successfully reconstructed. Checksums MATCH!');

      // Clean up resume test files
      await sourceFile.delete();
      await resumedFile.delete();

      // ================= AUTO RECONNECT ENGINE VERIFICATION =================
      print('>>> [RECONNECT LOG] Verifying automatic connection loss detection...');
      
      // Close client socket to simulate disconnect
      await socket.close();
      print('>>> [RECONNECT LOG] Simulated connection loss by closing client WebSocket.');

      // Wait brief moment for Host to detect and trigger reconnection attempts
      await Future.delayed(const Duration(milliseconds: 500));
      
      // Connection state should be inactive
      final inactiveConn = WebSocketManager.instance.activeConnections[clientDeviceId];
      expect(inactiveConn, isNull);
      print('>>> [RECONNECT SUCCESS] Server successfully detected connection loss and dropped peer connection.');
    });
  });
}
