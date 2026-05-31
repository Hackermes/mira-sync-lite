import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/services.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';
import '../storage/local_storage.dart';
import '../logging/logger.dart';

class UpdateInfo {
  final String latestVersion;
  final String currentVersion;
  final String changelog;
  final String downloadUrl;
  final String fileName;
  final bool isUpdateAvailable;

  UpdateInfo({
    required this.latestVersion,
    required this.currentVersion,
    required this.changelog,
    required this.downloadUrl,
    required this.fileName,
    required this.isUpdateAvailable,
  });
}

class VersionManager {
  VersionManager._internal();
  static final VersionManager instance = VersionManager._internal();

  static const _installerChannel = MethodChannel('com.mira.sync.mira_sync_lite/installer');

  /// Checks for update on GitHub Releases API.
  Future<UpdateInfo?> checkForUpdate() async {
    try {
      final settings = await LocalStorage.instance.getSettings();
      final owner = settings.updateOwner;
      final repo = settings.updateRepo;

      AppLogger.instance.info('VersionManager', 'Checking for updates on $owner/$repo...');

      final url = Uri.parse('https://api.github.com/repos/$owner/$repo/releases/latest');
      final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
      
      final request = await client.getUrl(url);
      // GitHub API requires a User-Agent header
      request.headers.add(HttpHeaders.userAgentHeader, 'MiraSyncLite-UpdateManager');
      
      final response = await request.close();
      if (response.statusCode != HttpStatus.ok) {
        AppLogger.instance.error('VersionManager', 'Failed to check updates: Status ${response.statusCode}');
        return null;
      }

      final responseBody = await response.transform(utf8.decoder).join();
      final Map<String, dynamic> json = jsonDecode(responseBody);

      final String tagName = json['tag_name'] as String? ?? '';
      final String changelog = json['body'] as String? ?? 'No release notes provided.';
      final List<dynamic> assets = json['assets'] as List<dynamic>? ?? [];

      if (tagName.isEmpty) {
        AppLogger.instance.warning('VersionManager', 'GitHub release tag_name is empty.');
        return null;
      }

      // Identify installed version using package_info_plus
      final packageInfo = await PackageInfo.fromPlatform();
      final String currentVersion = packageInfo.version;

      AppLogger.instance.info('VersionManager', 'Current: $currentVersion, Latest: $tagName');

      // Filter assets based on platform
      String? downloadUrl;
      String? fileName;

      for (final asset in assets) {
        final String name = asset['name'] as String? ?? '';
        final String url = asset['browser_download_url'] as String? ?? '';

        if (Platform.isAndroid && name.endsWith('.apk')) {
          downloadUrl = url;
          fileName = name;
          break;
        } else if (Platform.isMacOS && (name.endsWith('.dmg') || name.endsWith('.zip'))) {
          downloadUrl = url;
          fileName = name;
          break;
        }
      }

      if (downloadUrl == null || fileName == null) {
        AppLogger.instance.warning('VersionManager', 'No compatible asset found for this platform.');
        return null;
      }

      final bool hasNewer = isNewer(currentVersion, tagName);

      return UpdateInfo(
        latestVersion: tagName,
        currentVersion: currentVersion,
        changelog: changelog,
        downloadUrl: downloadUrl,
        fileName: fileName,
        isUpdateAvailable: hasNewer,
      );
    } catch (e) {
      AppLogger.instance.error('VersionManager', 'Error checking for updates: $e');
      return null;
    }
  }

  /// SemVer check. Returns true if latest version is higher than current version.
  bool isNewer(String current, String latest) {
    // Strip prefixes like "v" and any suffix (e.g. +build)
    final cleanCurrent = current.replaceAll(RegExp(r'^v'), '').split('+')[0];
    final cleanLatest = latest.replaceAll(RegExp(r'^v'), '').split('+')[0];

    final currentParts = cleanCurrent.split('.');
    final latestParts = cleanLatest.split('.');

    for (int i = 0; i < latestParts.length; i++) {
      final latestVal = int.tryParse(latestParts[i]) ?? 0;
      final currentVal = i < currentParts.length ? (int.tryParse(currentParts[i]) ?? 0) : 0;

      if (latestVal > currentVal) return true;
      if (latestVal < currentVal) return false;
    }
    return false;
  }

  /// Downloads release asset to temporary directory, streaming progress callbacks.
  Future<File?> downloadUpdate(String url, String fileName, Function(double) onProgress) async {
    try {
      AppLogger.instance.info('VersionManager', 'Downloading update from $url...');
      final tempDir = await getTemporaryDirectory();
      final saveFile = File('${tempDir.path}/$fileName');

      // Delete existing temporary file if present
      if (saveFile.existsSync()) {
        saveFile.deleteSync();
      }

      final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
      final request = await client.getUrl(Uri.parse(url));
      request.headers.add(HttpHeaders.userAgentHeader, 'MiraSyncLite-UpdateManager');
      
      final response = await request.close();
      if (response.statusCode != HttpStatus.ok) {
        AppLogger.instance.error('VersionManager', 'Download failed: Status ${response.statusCode}');
        return null;
      }

      final contentLength = response.contentLength;
      if (contentLength <= 0) {
        AppLogger.instance.warning('VersionManager', 'Response content length is zero or negative.');
      }

      int bytesDownloaded = 0;
      final IOSink sink = saveFile.openWrite();

      await for (final List<int> chunk in response) {
        bytesDownloaded += chunk.length;
        sink.add(chunk);

        if (contentLength > 0) {
          final progress = bytesDownloaded / contentLength;
          onProgress(progress);
        }
      }

      await sink.flush();
      await sink.close();

      AppLogger.instance.info('VersionManager', 'Download complete: ${saveFile.path}');
      return saveFile;
    } catch (e) {
      AppLogger.instance.error('VersionManager', 'Error downloading update: $e');
      return null;
    }
  }

  /// Installs/reveals downloaded asset based on current platform.
  Future<bool> installUpdate(File file) async {
    if (Platform.isAndroid) {
      try {
        AppLogger.instance.info('VersionManager', 'Launching native installer platform channel for Android...');
        final bool? result = await _installerChannel.invokeMethod<bool>(
          'installApk',
          {'filePath': file.path},
        );
        return result ?? false;
      } catch (e) {
        AppLogger.instance.error('VersionManager', 'Failed to launch installer intent: $e');
        return false;
      }
    } else if (Platform.isMacOS) {
      try {
        AppLogger.instance.info('VersionManager', 'Revealing file in macOS Finder: ${file.path}');
        // Reveal file in macOS Finder
        await Process.run('open', ['-R', file.path]);
        return true;
      } catch (e) {
        AppLogger.instance.error('VersionManager', 'Failed to reveal in Finder: $e');
        return false;
      }
    }
    return false;
  }
}
