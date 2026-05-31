import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';
import 'package:flutter/services.dart';
import '../../core/storage/local_storage.dart';
import '../../core/networking/http_server_manager.dart';
import '../../core/networking/chunk_optimizer.dart';
import '../../core/websocket/websocket_manager.dart';
import '../../core/logging/logger.dart';

enum TransferDirection { send, receive }
enum TransferStatus { pending, transferring, paused, completed, failed, cancelled }

typedef DownloadDirectoryPromptCallback = Future<String?> Function(String fileName);

class TransferProgress {
  final String fileId;
  final String fileName;
  final int fileSize;
  final TransferDirection direction;
  final TransferStatus status;
  final int bytesTransferred;
  final double speedMBs;
  final int remainingSeconds;
  final String? thumbnailBase64;
  final String? error;
  final String? filePath;

  TransferProgress({
    required this.fileId,
    required this.fileName,
    required this.fileSize,
    required this.direction,
    required this.status,
    required this.bytesTransferred,
    this.speedMBs = 0.0,
    this.remainingSeconds = 0,
    this.thumbnailBase64,
    this.error,
    this.filePath,
  });

  double get progress => fileSize == 0 ? 0.0 : bytesTransferred / fileSize;

  TransferProgress copyWith({
    TransferStatus? status,
    int? bytesTransferred,
    double? speedMBs,
    int? remainingSeconds,
    String? error,
  }) {
    return TransferProgress(
      fileId: fileId,
      fileName: fileName,
      fileSize: fileSize,
      direction: direction,
      status: status ?? this.status,
      bytesTransferred: bytesTransferred ?? this.bytesTransferred,
      speedMBs: speedMBs ?? this.speedMBs,
      remainingSeconds: remainingSeconds ?? this.remainingSeconds,
      thumbnailBase64: thumbnailBase64,
      error: error ?? this.error,
      filePath: filePath,
    );
  }
}

class FileTransferManager {
  FileTransferManager._internal();
  static final FileTransferManager instance = FileTransferManager._internal();

  static const _backgroundChannel = MethodChannel('com.mira.sync.mira_sync_lite/background');

  DownloadDirectoryPromptCallback? onDownloadDirectoryPrompt;

  final Map<String, TransferProgress> _activeTransfers = {};
  final StreamController<TransferProgress> _progressController =
      StreamController<TransferProgress>.broadcast();
  Stream<TransferProgress> get progressStream => _progressController.stream;

  final Map<String, ByteConversionSink> _hashSinks = {};
  final Map<String, Digest?> _hashResults = {};
  final Map<String, File> _tempFiles = {};
  final Map<String, ChunkOptimizer> _chunkOptimizers = {};
  final Map<String, bool> _cancellationTokens = {};
  final Map<String, int> _transferStartTimes = {};

  void initialize() {
    HttpServerManager.instance.onUploadRequest = _handleIncomingUploadStream;
    HttpServerManager.instance.onUploadStatusRequest = _handleStatusRequest;
    WebSocketManager.instance.addMessageListener(
        _handleIncomingWebSocketMessage);
  }

  // ================= SERVER HANDLERS (RECEIVER SIDE) =================

  Future<void> _handleIncomingUploadStream(HttpRequest request) async {
    final query = request.uri.queryParameters;
    final String fileId = query['fileId'] ?? '';
    final int offset = int.tryParse(query['offset'] ?? '0') ?? 0;

    AppLogger.instance.info(
        'FileTransferManager',
        'Server receiving file stream for $fileId at offset $offset');

    final progress = _activeTransfers[fileId];
    if (progress == null) {
      AppLogger.instance.error(
          'FileTransferManager',
          'Upload stream rejected: transfer not initialized.');
      request.response.statusCode = HttpStatus.badRequest;
      await request.response.close();
      return;
    }

    final File tempFile = _tempFiles[fileId]!;
    final IOSink fileSink = tempFile.openWrite(
        mode: offset == 0 ? FileMode.write : FileMode.writeOnlyAppend);
    final optimizer = _chunkOptimizers[fileId]!;

    int bytesReceivedSinceStart = offset;
    final startTime = DateTime.now().millisecondsSinceEpoch;
    int chunkStartTime = startTime;

    try {
      await for (final List<int> chunk in request) {
        if (_activeTransfers[fileId]?.status == TransferStatus.cancelled) {
          throw Exception('Cancelled by user');
        }

        fileSink.add(chunk);

        // Incremental SHA-256 hashing
        final hashSink = _hashSinks[fileId];
        if (hashSink != null) {
          hashSink.add(chunk);
        }

        bytesReceivedSinceStart += chunk.length;

        final int now = DateTime.now().millisecondsSinceEpoch;
        optimizer.registerChunkSample(chunk.length, now - chunkStartTime);
        chunkStartTime = now;

        final elapsedSecs = (now - startTime) / 1000.0;
        final double speedMBs = elapsedSecs <= 0
            ? 0.0
            : ((bytesReceivedSinceStart - offset) / (1024 * 1024)) /
                elapsedSecs;
        final int remainingBytes =
            progress.fileSize - bytesReceivedSinceStart;
        final int eta = speedMBs <= 0
            ? 0
            : (remainingBytes / (speedMBs * 1024 * 1024)).round();

        final updated = progress.copyWith(
          status: TransferStatus.transferring,
          bytesTransferred: bytesReceivedSinceStart,
          speedMBs: speedMBs,
          remainingSeconds: eta,
        );
        _activeTransfers[fileId] = updated;
        _progressController.add(updated);

        await LocalStorage.instance.saveRecoveryRecord(
          RecoveryRecord(
            fileId: fileId,
            offset: bytesReceivedSinceStart,
            timestamp: now,
            targetDevice: 'host',
          ),
        );
      }

      await fileSink.flush();
      await fileSink.close();

      if (bytesReceivedSinceStart >= progress.fileSize) {
        await _finalizeTransfer(fileId);
      }

      request.response.statusCode = HttpStatus.ok;
      request.response.write(json.encode({'status': 'ok'}));
      await request.response.close();
    } catch (e) {
      AppLogger.instance.error(
          'FileTransferManager', 'Server upload stream failed: $e');
      await fileSink.close();

      final failed =
          progress.copyWith(status: TransferStatus.failed, error: e.toString());
      _activeTransfers[fileId] = failed;
      _progressController.add(failed);

      request.response.statusCode = HttpStatus.internalServerError;
      await request.response.close();
    }
  }

  Future<void> _handleStatusRequest(HttpRequest request) async {
    final query = request.uri.queryParameters;
    final String fileId = query['fileId'] ?? '';
    final file = _tempFiles[fileId];

    if (file != null && await file.exists()) {
      final len = await file.length();
      request.response.statusCode = HttpStatus.ok;
      request.response.write(json.encode({'bytesReceived': len}));
      await request.response.close();
    } else {
      request.response.statusCode = HttpStatus.ok;
      request.response.write(json.encode({'bytesReceived': 0}));
      await request.response.close();
    }
  }

  Future<void> _finalizeTransfer(String fileId) async {
    final progress = _activeTransfers[fileId];
    if (progress == null) return;

    final tempFile = _tempFiles[fileId]!;

    // Close SHA-256 sink
    final hashSink = _hashSinks[fileId];
    if (hashSink != null) {
      hashSink.close();
    }

    final digest = _hashResults[fileId];
    final String calculatedHash =
        digest != null ? digest.toString() : 'no-hash';

    AppLogger.instance.info(
        'FileTransferManager',
        'Transfer done. Verification hash: $calculatedHash');

    // Move to downloads directory
    try {
      final settings = await LocalStorage.instance.getSettings();
      final String downloadDir = settings.downloadDirectory;

      // Ensure download directory exists
      final dirFile = Directory(downloadDir);
      if (!await dirFile.exists()) {
        await dirFile.create(recursive: true);
      }

      final String targetPath = '$downloadDir/${progress.fileName}';
      final finalFile = File(targetPath);

      if (await finalFile.exists()) {
        await finalFile.delete();
      }
      await _safeMoveFile(tempFile, targetPath);

      // Verify the file was actually written
      final savedFile = File(targetPath);
      if (!await savedFile.exists()) {
        throw Exception('File was not saved to target path: $targetPath');
      }
      final savedSize = await savedFile.length();
      if (savedSize != progress.fileSize) {
        AppLogger.instance.warning('FileTransferManager',
            'File size mismatch: expected ${progress.fileSize}, got $savedSize');
      }

      AppLogger.instance.info('FileTransferManager',
          'File saved successfully to: $targetPath ($savedSize bytes)');

      // Trigger media scan on Android so it appears in the gallery immediately
      if (Platform.isAndroid) {
        try {
          await _backgroundChannel.invokeMethod('scanFile', {'filePath': targetPath});
          AppLogger.instance.info('FileTransferManager', 'Triggered system media scan for gallery sync: $targetPath');
        } catch (scanError) {
          AppLogger.instance.warning('FileTransferManager', 'Media scan invocation failed: $scanError');
        }
      }
    } catch (e) {
      AppLogger.instance.error('FileTransferManager',
          'Failed to save file to downloads directory: $e');
      final failed = progress.copyWith(
          status: TransferStatus.failed,
          error: 'Failed to save file: $e');
      _activeTransfers[fileId] = failed;
      _progressController.add(failed);
      _cleanupTransferMaps(fileId);
      rethrow; // Let the caller handle the HTTP response status
    }

    // Save to history
    final int startMs = _transferStartTimes[fileId] ?? DateTime.now().millisecondsSinceEpoch;
    final int duration = ((DateTime.now().millisecondsSinceEpoch - startMs) / 1000).round().clamp(1, 999999);
    final averageSpeed = duration > 0 ? progress.fileSize ~/ duration : 0;

    final record = HistoryRecord(
      fileId: fileId,
      fileName: progress.fileName,
      fileSize: progress.fileSize,
      sender:
          progress.direction == TransferDirection.receive ? 'Peer' : 'Me',
      receiver:
          progress.direction == TransferDirection.receive ? 'Me' : 'Peer',
      timestamp: DateTime.now().millisecondsSinceEpoch,
      status: 'Completed',
      duration: duration,
      averageSpeed: averageSpeed,
    );
    await LocalStorage.instance.addHistoryRecord(record);
    await LocalStorage.instance.clearRecoveryRecord();

    final completed = progress.copyWith(
        status: TransferStatus.completed,
        bytesTransferred: progress.fileSize);
    _activeTransfers[fileId] = completed;
    _progressController.add(completed);

    _cleanupTransferMaps(fileId);
  }

  void _cleanupTransferMaps(String fileId) {
    _hashSinks.remove(fileId);
    _hashResults.remove(fileId);
    _tempFiles.remove(fileId);
    _chunkOptimizers.remove(fileId);
    _transferStartTimes.remove(fileId);
  }

  Future<void> _safeMoveFile(File sourceFile, String targetPath) async {
    final targetFile = File(targetPath);
    final parentDir = targetFile.parent;
    if (!await parentDir.exists()) {
      await parentDir.create(recursive: true);
    }

    try {
      await sourceFile.rename(targetPath);
    } catch (e) {
      AppLogger.instance.warning(
          'FileTransferManager',
          'Rename failed ($e). Falling back to copy & delete for cross-device move.');
      await sourceFile.copy(targetPath);
      await sourceFile.delete();
    }
  }

  // ================= CLIENT HANDLERS (SENDER SIDE) =================

  Future<void> startUpload(String peerDeviceId, String filePath) async {
    final file = File(filePath);
    if (!await file.exists()) {
      AppLogger.instance.error(
          'FileTransferManager', 'File does not exist: $filePath');
      return;
    }

    final int fileSize = await file.length();
    final String fileName = sanitizeFileName(filePath.split('/').last);
    final String fileId = const Uuid().v4();

    final metadata = {
      'type': 'file_meta',
      'fileId': fileId,
      'fileName': fileName,
      'fileSize': fileSize,
      'mimeType': _getMimeType(fileName),
      'sha256': 'computed-sha-placeholder',
    };

    AppLogger.instance.info(
        'FileTransferManager', 'Sending file handshake for $fileName');
    await WebSocketManager.instance.sendPacket(peerDeviceId, metadata);

    final progress = TransferProgress(
      fileId: fileId,
      fileName: fileName,
      fileSize: fileSize,
      direction: TransferDirection.send,
      status: TransferStatus.pending,
      bytesTransferred: 0,
      filePath: filePath,
    );
    _activeTransfers[fileId] = progress;
    _progressController.add(progress);
    _cancellationTokens[fileId] = false;
    _transferStartTimes[fileId] = DateTime.now().millisecondsSinceEpoch;
  }

  Future<void> _executeUploadStream(
      String fileId, String peerIp, int peerPort) async {
    final progress = _activeTransfers[fileId];
    if (progress == null || progress.filePath == null) return;

    // Check resume position on peer
    int offset = 0;
    try {
      final client = HttpClient();
      client.connectionTimeout = const Duration(seconds: 4);
      final statusUri = Uri.parse(
          'http://$peerIp:$peerPort/upload/status?fileId=$fileId');
      final statusReq = await client.getUrl(statusUri);
      final statusRes = await statusReq.close();
      final statusBody = await utf8.decoder.bind(statusRes).join();
      if (statusRes.statusCode == HttpStatus.ok) {
        final body = json.decode(statusBody);
        offset = body['bytesReceived'] as int? ?? 0;
      }
      client.close();
    } catch (_) {}

    // Stream bytes from File
    final file = File(progress.filePath!);
    if (!await file.exists()) {
      AppLogger.instance.error(
          'FileTransferManager',
          'File vanished during handshake: ${progress.filePath}');
      return;
    }

    AppLogger.instance.info(
        'FileTransferManager',
        'Uploading chunks for $fileId starting from offset $offset');

    final client = HttpClient();
    try {
      final url = Uri.parse(
          'http://$peerIp:$peerPort/upload?fileId=$fileId&offset=$offset');
      final req = await client.postUrl(url);
      req.headers.contentType = ContentType.binary;
      req.contentLength = progress.fileSize - offset;

      final fileStream = file.openRead(offset);
      final startTime = DateTime.now().millisecondsSinceEpoch;
      int bytesSent = offset;

      await for (final List<int> chunk in fileStream) {
        if (_cancellationTokens[fileId] == true) {
          req.abort();
          throw Exception('Cancelled by user');
        }

        req.add(chunk);
        bytesSent += chunk.length;

        final int now = DateTime.now().millisecondsSinceEpoch;
        final elapsedSecs = (now - startTime) / 1000.0;
        final double speedMBs = elapsedSecs <= 0
            ? 0.0
            : ((bytesSent - offset) / (1024 * 1024)) / elapsedSecs;
        final int remainingBytes = progress.fileSize - bytesSent;
        final int eta = speedMBs <= 0
            ? 0
            : (remainingBytes / (speedMBs * 1024 * 1024)).round();

        final updated = progress.copyWith(
          status: TransferStatus.transferring,
          bytesTransferred: bytesSent,
          speedMBs: speedMBs,
          remainingSeconds: eta,
        );
        _activeTransfers[fileId] = updated;
        _progressController.add(updated);
      }

      final response = await req.close();
      AppLogger.instance.info(
          'FileTransferManager', 'Upload finished. Server response: ${response.statusCode}');

      if (response.statusCode != HttpStatus.ok) {
        final body = await response.transform(utf8.decoder).join().catchError((_) => '');
        throw Exception('Server rejected upload (Status ${response.statusCode}): $body');
      }

      final completed = progress.copyWith(
          status: TransferStatus.completed,
          bytesTransferred: progress.fileSize);
      _activeTransfers[fileId] = completed;
      _progressController.add(completed);
    } catch (e) {
      AppLogger.instance.error(
          'FileTransferManager', 'Upload stream failed: $e');
      final failed =
          progress.copyWith(status: TransferStatus.failed, error: e.toString());
      _activeTransfers[fileId] = failed;
      _progressController.add(failed);
    } finally {
      client.close();
    }
  }

  // ================= P2P METADATA SIGNALING (WEBSOCKET) =================

  void _handleIncomingWebSocketMessage(
      String senderDeviceId, Map<String, dynamic> payload) async {
    final type = payload['type'];
    if (type == 'file_meta') {
      final String fileId = payload['fileId'] as String;
      final String fileName = sanitizeFileName(payload['fileName'] as String);
      final int fileSize = payload['fileSize'] as int;

      AppLogger.instance.info(
          'FileTransferManager',
          'Received handshake metadata request for $fileName');

      // Check if download directory is configured.
      // On Android, auto-configure to always-writable app-specific directory (skip dialog).
      // On macOS/desktop, prompt user if not configured.
      final settings = await LocalStorage.instance.getSettings();
      bool approved = true;

      if (!settings.isDownloadDirectoryConfigured) {
        if (Platform.isAndroid) {
          // Auto-configure on Android — the default dir is always writable
          final defaultDir = await LocalStorage.instance.getDefaultDownloadsDirectory();
          settings.downloadDirectory = defaultDir;
          settings.isDownloadDirectoryConfigured = true;
          await LocalStorage.instance.saveSettings(settings);
          AppLogger.instance.info('FileTransferManager',
              'Auto-configured Android download directory: $defaultDir');
        } else if (onDownloadDirectoryPrompt != null) {
          AppLogger.instance.info('FileTransferManager', 'Downloads directory not configured. Prompting user...');
          final chosenDir = await onDownloadDirectoryPrompt!(fileName);
          if (chosenDir == null) {
            approved = false;
          }
        }
      }

      if (approved) {
        final progress = TransferProgress(
          fileId: fileId,
          fileName: fileName,
          fileSize: fileSize,
          direction: TransferDirection.receive,
          status: TransferStatus.pending,
          bytesTransferred: 0,
        );
        _activeTransfers[fileId] = progress;
        _progressController.add(progress);

        // Record start time for duration tracking
        _transferStartTimes[fileId] = DateTime.now().millisecondsSinceEpoch;

        // Create temp file
        final supportDir = await getApplicationSupportDirectory();
        final tempFile = File('${supportDir.path}/tmp_$fileId.part');
        _tempFiles[fileId] = tempFile;
        _chunkOptimizers[fileId] = ChunkOptimizer();

        // Set up incremental SHA-256 using crypto package's chunked API
        final sink = sha256.startChunkedConversion(
          ChunkedConversionSink<Digest>.withCallback((List<Digest> digests) {
            if (digests.isNotEmpty) _hashResults[fileId] = digests.first;
          }),
        );
        _hashSinks[fileId] = sink;
        _hashResults[fileId] = null;
      }

      // Send the accept/reject packet
      final acceptPacket = {
        'type': 'file_accept',
        'fileId': fileId,
        'approved': approved,
        'ip': HttpServerManager.instance.ipAddress,
        'port': HttpServerManager.instance.port,
      };
      await WebSocketManager.instance.sendPacket(senderDeviceId, acceptPacket);

      if (!approved) {
        // If rejected, broadcast a failed state immediately so UI reports failure
        final progress = TransferProgress(
          fileId: fileId,
          fileName: fileName,
          fileSize: fileSize,
          direction: TransferDirection.receive,
          status: TransferStatus.failed,
          bytesTransferred: 0,
          error: 'Save directory configuration cancelled',
        );
        _activeTransfers[fileId] = progress;
        _progressController.add(progress);
      }
    } else if (type == 'file_accept') {
      final String fileId = payload['fileId'] as String;
      final bool approved = payload['approved'] as bool;
      String peerIp = payload['ip'] as String;
      final int peerPort = payload['port'] as int;

      // Correct self-reported IP using the verified active socket connection IP
      try {
        final paired = await LocalStorage.instance.getPairedDevices();
        final matched = paired.firstWhere((d) => d.deviceId == senderDeviceId);
        if (matched.lastKnownIp.isNotEmpty && matched.lastKnownIp != '127.0.0.1') {
          peerIp = matched.lastKnownIp;
        }
      } catch (_) {}

      AppLogger.instance.info(
          'FileTransferManager',
          'Peer response for $fileId pairing: approved=$approved');

      final progress = _activeTransfers[fileId];
      if (progress != null) {
        if (approved) {
          _executeUploadStream(fileId, peerIp, peerPort);
        } else {
          final rejected = progress.copyWith(
              status: TransferStatus.failed, error: 'Rejected by peer');
          _activeTransfers[fileId] = rejected;
          _progressController.add(rejected);
        }
      }
    }
  }

  // ================= GENERAL HELPERS =================

  String sanitizeFileName(String name) {
    try {
      name = Uri.decodeComponent(name);
    } catch (_) {}

    int qIndex = name.indexOf('?');
    if (qIndex != -1) name = name.substring(0, qIndex);

    int aIndex = name.indexOf('&');
    if (aIndex != -1 && name.contains('=')) {
      final eqIndex = name.indexOf('=');
      final sub = name.substring(0, eqIndex);
      final lastAmp = sub.lastIndexOf('&');
      if (lastAmp != -1) {
        name = name.substring(0, lastAmp);
      }
    }

    final dotIndex = name.lastIndexOf('.');
    if (dotIndex != -1) {
      var ext = name.substring(dotIndex);
      var base = name.substring(0, dotIndex);

      int extQ = ext.indexOf('?');
      if (extQ != -1) ext = ext.substring(0, extQ);
      int extA = ext.indexOf('&');
      if (extA != -1) ext = ext.substring(0, extA);

      final cleanedBase = base.replaceAll(RegExp(r'[^\w\-\s]'), '_');
      final cleanedExt = ext.replaceAll(RegExp(r'[^\w\.]'), '');
      return '$cleanedBase$cleanedExt';
    } else {
      return name.replaceAll(RegExp(r'[^\w\-\s]'), '_');
    }
  }

  String _getMimeType(String filename) {
    final ext = filename.split('.').last.toLowerCase();
    switch (ext) {
      case 'jpg':
      case 'jpeg':
        return 'image/jpeg';
      case 'png':
        return 'image/png';
      case 'webp':
        return 'image/webp';
      case 'pdf':
        return 'application/pdf';
      case 'zip':
        return 'application/zip';
      default:
        return 'application/octet-stream';
    }
  }

  void cancelTransfer(String fileId) {
    final progress = _activeTransfers[fileId];
    if (progress != null) {
      _cancellationTokens[fileId] = true;
      final cancelled = progress.copyWith(status: TransferStatus.cancelled);
      _activeTransfers[fileId] = cancelled;
      _progressController.add(cancelled);
      _transferStartTimes.remove(fileId);
      AppLogger.instance.warning(
          'FileTransferManager', 'Transfer $fileId cancelled by user.');
    }
  }
}
