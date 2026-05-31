import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

enum LogLevel { info, warning, error }

String logLevelName(LogLevel level) {
  switch (level) {
    case LogLevel.info: return 'INFO';
    case LogLevel.warning: return 'WARNING';
    case LogLevel.error: return 'ERROR';
  }
}

class AppLogger {
  AppLogger._internal();
  static final AppLogger instance = AppLogger._internal();

  late final File _logFile;
  late final File _backupLogFile;
  bool _isInitialized = false;
  static const int maxLogSizeBytes = 10 * 1024 * 1024;

  Future<void> initialize() async {
    if (_isInitialized) return;
    final appDir = await getApplicationSupportDirectory();
    _logFile = File('${appDir.path}/logs.json');
    _backupLogFile = File('${appDir.path}/logs.1.json');
    _isInitialized = true;
  }

  void info(String module, String message) => _log(LogLevel.info, module, message);
  void warning(String module, String message) => _log(LogLevel.warning, module, message);
  void error(String module, String message) => _log(LogLevel.error, module, message);

  Future<void> _log(LogLevel level, String module, String message) async {
    final entry = {
      'timestamp': DateTime.now().millisecondsSinceEpoch,
      'level': logLevelName(level),
      'module': module,
      'message': message,
    };
    if (kDebugMode) {
      print('[${entry['level']}][$module] $message');
    }
    if (!_isInitialized) return;
    try {
      if (_logFile.existsSync() && _logFile.lengthSync() > maxLogSizeBytes) {
        if (_backupLogFile.existsSync()) _backupLogFile.deleteSync();
        _logFile.renameSync(_backupLogFile.path);
      }
      _logFile.writeAsStringSync('${json.encode(entry)}\n', mode: FileMode.append, flush: true);
    } catch (e) {
      debugPrint('Failed to write log: $e');
    }
  }
}
