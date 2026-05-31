import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';
import '../logging/logger.dart';
import 'package:permission_handler/permission_handler.dart';

enum DeviceType { android, macos, windows }

String deviceTypeName(DeviceType dt) {
  switch (dt) {
    case DeviceType.android: return 'android';
    case DeviceType.macos: return 'macos';
    case DeviceType.windows: return 'windows';
  }
}

DeviceType parseDeviceType(String val) {
  switch (val.toLowerCase()) {
    case 'macos': return DeviceType.macos;
    case 'windows': return DeviceType.windows;
    default: return DeviceType.android;
  }
}

class PairedDevice {
  final String deviceId;
  String customName;
  final DeviceType deviceType;
  final String connectionToken;
  String lastKnownIp;
  int lastKnownPort;

  PairedDevice({
    required this.deviceId,
    required this.customName,
    required this.deviceType,
    required this.connectionToken,
    required this.lastKnownIp,
    required this.lastKnownPort,
  });

  Map<String, dynamic> toJson() => {
    'deviceId': deviceId,
    'customName': customName,
    'deviceType': deviceTypeName(deviceType),
    'connectionToken': connectionToken,
    'lastKnownIp': lastKnownIp,
    'lastKnownPort': lastKnownPort,
  };

  factory PairedDevice.fromJson(Map<String, dynamic> json) => PairedDevice(
    deviceId: json['deviceId'] as String,
    customName: json['customName'] as String,
    deviceType: parseDeviceType(json['deviceType'] as String),
    connectionToken: json['connectionToken'] as String,
    lastKnownIp: json['lastKnownIp'] as String,
    lastKnownPort: json['lastKnownPort'] as int,
  );
}

class AppSettings {
  String deviceName;
  bool isDarkMode;
  bool isAutoClipboardSync;
  bool isAutoDownload;
  bool isAutoReconnect;
  bool isAutoUpdate;
  bool isDownloadDirectoryConfigured;
  String downloadDirectory;
  String updateOwner;
  String updateRepo;
  String themeColor;

  AppSettings({
    required this.deviceName,
    this.isDarkMode = false,
    this.isAutoClipboardSync = true,
    this.isAutoDownload = false,
    this.isAutoReconnect = true,
    this.isAutoUpdate = true,
    this.isDownloadDirectoryConfigured = false,
    required this.downloadDirectory,
    this.updateOwner = 'Hackermes',
    this.updateRepo = 'mira-sync-lite',
    this.themeColor = 'purple',
  });

  Map<String, dynamic> toJson() => {
    'deviceName': deviceName,
    'isDarkMode': isDarkMode,
    'isAutoClipboardSync': isAutoClipboardSync,
    'isAutoDownload': isAutoDownload,
    'isAutoReconnect': isAutoReconnect,
    'isAutoUpdate': isAutoUpdate,
    'isDownloadDirectoryConfigured': isDownloadDirectoryConfigured,
    'downloadDirectory': downloadDirectory,
    'updateOwner': updateOwner,
    'updateRepo': updateRepo,
    'themeColor': themeColor,
  };

  factory AppSettings.fromJson(Map<String, dynamic> json, String defaultDir) =>
      AppSettings(
        deviceName: json['deviceName'] as String? ?? 'Device',
        isDarkMode: json['isDarkMode'] as bool? ?? false,
        isAutoClipboardSync: json['isAutoClipboardSync'] as bool? ?? true,
        isAutoDownload: json['isAutoDownload'] as bool? ?? false,
        isAutoReconnect: json['isAutoReconnect'] as bool? ?? true,
        isAutoUpdate: json['isAutoUpdate'] as bool? ?? true,
        isDownloadDirectoryConfigured: json['isDownloadDirectoryConfigured'] as bool? ?? false,
        downloadDirectory: json['downloadDirectory'] as String? ?? defaultDir,
        updateOwner: json['updateOwner'] as String? ?? 'Hackermes',
        updateRepo: json['updateRepo'] as String? ?? 'mira-sync-lite',
        themeColor: json['themeColor'] as String? ?? 'purple',
      );
}

class HistoryRecord {
  final String fileId;
  final String fileName;
  final int fileSize;
  final String sender;
  final String receiver;
  final int timestamp;
  final String status;
  final int duration;
  final int averageSpeed;

  HistoryRecord({
    required this.fileId,
    required this.fileName,
    required this.fileSize,
    required this.sender,
    required this.receiver,
    required this.timestamp,
    required this.status,
    required this.duration,
    required this.averageSpeed,
  });

  Map<String, dynamic> toJson() => {
    'fileId': fileId,
    'fileName': fileName,
    'fileSize': fileSize,
    'sender': sender,
    'receiver': receiver,
    'timestamp': timestamp,
    'status': status,
    'duration': duration,
    'averageSpeed': averageSpeed,
  };

  factory HistoryRecord.fromJson(Map<String, dynamic> json) => HistoryRecord(
    fileId: json['fileId'] as String,
    fileName: json['fileName'] as String,
    fileSize: json['fileSize'] as int,
    sender: json['sender'] as String,
    receiver: json['receiver'] as String,
    timestamp: json['timestamp'] as int,
    status: json['status'] as String,
    duration: json['duration'] as int? ?? 0,
    averageSpeed: json['averageSpeed'] as int? ?? 0,
  );
}

class RecoveryRecord {
  final String fileId;
  final int offset;
  final int timestamp;
  final String targetDevice;

  RecoveryRecord({
    required this.fileId,
    required this.offset,
    required this.timestamp,
    required this.targetDevice,
  });

  Map<String, dynamic> toJson() => {
    'fileId': fileId,
    'offset': offset,
    'timestamp': timestamp,
    'targetDevice': targetDevice,
  };

  factory RecoveryRecord.fromJson(Map<String, dynamic> json) => RecoveryRecord(
    fileId: json['fileId'] as String,
    offset: json['offset'] as int,
    timestamp: json['timestamp'] as int,
    targetDevice: json['targetDevice'] as String,
  );
}

class LocalStorage {
  LocalStorage._internal();
  static final LocalStorage instance = LocalStorage._internal();

  late final Directory _appDir;
  late String _deviceId;
  bool _isInitialized = false;

  late final File _pairedDevicesFile;
  late final File _settingsFile;
  late final File _historyFile;
  late final File _recoveryFile;

  Future<void> initialize() async {
    if (_isInitialized) return;
    _appDir = await getApplicationSupportDirectory();
    if (!_appDir.existsSync()) {
      _appDir.createSync(recursive: true);
    }
    _pairedDevicesFile = File('${_appDir.path}/paired_devices.json');
    _settingsFile = File('${_appDir.path}/settings.json');
    _historyFile = File('${_appDir.path}/transfer_history.json');
    _recoveryFile = File('${_appDir.path}/transfer_recovery.json');

    final deviceIdFile = File('${_appDir.path}/device_id.txt');
    if (deviceIdFile.existsSync()) {
      _deviceId = deviceIdFile.readAsStringSync().trim();
    } else {
      _deviceId = const Uuid().v4();
      deviceIdFile.writeAsStringSync(_deviceId);
    }
    _isInitialized = true;
  }

  /// Test-only initializer to inject custom directories and prevent path_provider failures.
  @visibleForTesting
  void initializeForTesting(Directory customDir) {
    _appDir = customDir;
    _pairedDevicesFile = File('${_appDir.path}/paired_devices.json');
    _settingsFile = File('${_appDir.path}/settings.json');
    _historyFile = File('${_appDir.path}/transfer_history.json');
    _recoveryFile = File('${_appDir.path}/transfer_recovery.json');
    _deviceId = 'host-test-device-uuid';
    _isInitialized = true;
  }

  String get deviceId => _deviceId;

  Future<String> getDefaultDownloadsDirectory() async {
    if (Platform.isAndroid) {
      // If Manage External Storage (All Files Access) is granted, use the public Download folder!
      try {
        if (await Permission.manageExternalStorage.isGranted) {
          final publicDownloads = Directory('/storage/emulated/0/Download/MiraSyncLite');
          if (!publicDownloads.existsSync()) {
            publicDownloads.createSync(recursive: true);
          }
          return publicDownloads.path;
        }
      } catch (e) {
        AppLogger.instance.warning('LocalStorage', 'Failed to check manageExternalStorage permission: $e');
      }

      // On Android 10+, scoped storage blocks writes to /storage/emulated/0/Download.
      // Use app-specific external directory instead — always writable without permissions.
      try {
        final extDirs = await getExternalStorageDirectories(type: StorageDirectory.downloads);
        if (extDirs != null && extDirs.isNotEmpty) {
          final miraSyncDir = Directory('${extDirs.first.path}/MiraSyncLite');
          if (!miraSyncDir.existsSync()) {
            miraSyncDir.createSync(recursive: true);
          }
          return miraSyncDir.path;
        }
      } catch (e) {
        AppLogger.instance.warning('LocalStorage', 'Failed to get external storage dir: $e');
      }
      // Final fallback: app support directory
      final fallback = Directory('${_appDir.path}/Downloads/MiraSyncLite');
      if (!fallback.existsSync()) {
        fallback.createSync(recursive: true);
      }
      return fallback.path;
    }
    // macOS / Windows: use system Downloads directory
    final dir = await getDownloadsDirectory();
    return dir?.path ?? _appDir.path;
  }

  Future<List<PairedDevice>> getPairedDevices() async {
    try {
      if (!_pairedDevicesFile.existsSync()) return [];
      final content = _pairedDevicesFile.readAsStringSync();
      if (content.trim().isEmpty) return [];
      final List<dynamic> list = json.decode(content);
      return list.map((e) => PairedDevice.fromJson(e as Map<String, dynamic>)).toList();
    } catch (e) {
      debugPrint('Error reading paired devices: $e');
      return [];
    }
  }

  Future<void> savePairedDevices(List<PairedDevice> devices) async {
    final jsonList = devices.map((d) => d.toJson()).toList();
    _pairedDevicesFile.writeAsStringSync(json.encode(jsonList), flush: true);
  }

  Future<void> addOrUpdatePairedDevice(PairedDevice device) async {
    final devices = await getPairedDevices();
    final index = devices.indexWhere((d) => d.deviceId == device.deviceId);
    if (index >= 0) {
      devices[index] = device;
    } else {
      devices.add(device);
    }
    await savePairedDevices(devices);
  }

  Future<void> removePairedDevice(String deviceId) async {
    final devices = await getPairedDevices();
    devices.removeWhere((d) => d.deviceId == deviceId);
    await savePairedDevices(devices);
  }

  Future<AppSettings> getSettings() async {
    final defaultDir = await getDefaultDownloadsDirectory();
    try {
      if (!_settingsFile.existsSync()) {
        final s = AppSettings(deviceName: _getDefaultDeviceName(), downloadDirectory: defaultDir);
        await saveSettings(s);
        return s;
      }
      final content = _settingsFile.readAsStringSync();
      if (content.trim().isEmpty) {
        return AppSettings(deviceName: _getDefaultDeviceName(), downloadDirectory: defaultDir);
      }
      return AppSettings.fromJson(json.decode(content) as Map<String, dynamic>, defaultDir);
    } catch (e) {
      debugPrint('Error reading settings: $e');
      return AppSettings(deviceName: _getDefaultDeviceName(), downloadDirectory: defaultDir);
    }
  }

  Future<void> saveSettings(AppSettings settings) async {
    _settingsFile.writeAsStringSync(json.encode(settings.toJson()), flush: true);
  }

  String _getDefaultDeviceName() {
    if (Platform.isMacOS) return 'MacBook Pro';
    if (Platform.isWindows) return 'Windows PC';
    if (Platform.isAndroid) return 'Android Phone';
    return 'Unknown Device';
  }

  Future<List<HistoryRecord>> getHistory() async {
    try {
      if (!_historyFile.existsSync()) return [];
      final content = _historyFile.readAsStringSync();
      if (content.trim().isEmpty) return [];
      final List<dynamic> list = json.decode(content);
      return list.map((e) => HistoryRecord.fromJson(e as Map<String, dynamic>)).toList();
    } catch (e) {
      debugPrint('Error reading history: $e');
      return [];
    }
  }

  Future<void> addHistoryRecord(HistoryRecord record) async {
    final records = await getHistory();
    records.insert(0, record);
    if (records.length > 500) records.removeRange(500, records.length);
    final jsonList = records.map((r) => r.toJson()).toList();
    _historyFile.writeAsStringSync(json.encode(jsonList), flush: true);
  }

  Future<void> clearHistory() async {
    if (_historyFile.existsSync()) {
      _historyFile.writeAsStringSync('[]', flush: true);
    }
  }

  Future<RecoveryRecord?> getRecoveryRecord() async {
    try {
      if (!_recoveryFile.existsSync()) return null;
      final content = _recoveryFile.readAsStringSync();
      if (content.trim().isEmpty) return null;
      return RecoveryRecord.fromJson(json.decode(content) as Map<String, dynamic>);
    } catch (e) {
      debugPrint('Error reading recovery: $e');
      return null;
    }
  }

  Future<void> saveRecoveryRecord(RecoveryRecord record) async {
    _recoveryFile.writeAsStringSync(json.encode(record.toJson()), flush: true);
  }

  Future<void> clearRecoveryRecord() async {
    if (_recoveryFile.existsSync()) _recoveryFile.deleteSync();
  }
}
