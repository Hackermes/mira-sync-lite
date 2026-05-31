import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'version_manager.dart';

class UpdateState {
  final bool isChecking;
  final bool isDownloading;
  final double downloadProgress;
  final UpdateInfo? updateInfo;
  final String? error;

  UpdateState({
    this.isChecking = false,
    this.isDownloading = false,
    this.downloadProgress = 0.0,
    this.updateInfo,
    this.error,
  });

  UpdateState copyWith({
    bool? isChecking,
    bool? isDownloading,
    double? downloadProgress,
    UpdateInfo? updateInfo,
    String? error,
    bool clearError = false,
  }) {
    return UpdateState(
      isChecking: isChecking ?? this.isChecking,
      isDownloading: isDownloading ?? this.isDownloading,
      downloadProgress: downloadProgress ?? this.downloadProgress,
      updateInfo: updateInfo ?? this.updateInfo,
      error: clearError ? null : (error ?? this.error),
    );
  }
}

class UpdateNotifier extends Notifier<UpdateState> {
  @override
  UpdateState build() => UpdateState();

  /// Trigger checks for latest version
  Future<UpdateInfo?> checkForUpdate() async {
    state = state.copyWith(isChecking: true, clearError: true);
    final info = await VersionManager.instance.checkForUpdate();
    state = state.copyWith(isChecking: false, updateInfo: info);
    return info;
  }

  /// Downloads release asset and starts automatic installation flow.
  Future<bool> downloadAndInstall() async {
    final info = state.updateInfo;
    if (info == null) return false;

    state = state.copyWith(isDownloading: true, downloadProgress: 0.0, clearError: true);

    final file = await VersionManager.instance.downloadUpdate(
      info.downloadUrl,
      info.fileName,
      (progress) {
        state = state.copyWith(downloadProgress: progress);
      },
    );

    if (file == null) {
      state = state.copyWith(isDownloading: false, error: 'Failed to download update.');
      return false;
    }

    state = state.copyWith(isDownloading: false);
    final success = await VersionManager.instance.installUpdate(file);
    if (!success) {
      state = state.copyWith(error: 'Failed to launch application installer.');
    }
    return success;
  }
}

final updateProvider = NotifierProvider<UpdateNotifier, UpdateState>(UpdateNotifier.new);
