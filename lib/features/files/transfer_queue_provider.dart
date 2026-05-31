import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'file_transfer_manager.dart';

class TransferQueueNotifier extends Notifier<Map<String, TransferProgress>> {
  StreamSubscription<TransferProgress>? _subscription;

  @override
  Map<String, TransferProgress> build() {
    _subscription = FileTransferManager.instance.progressStream.listen((progress) {
      state = {
        ...state,
        progress.fileId: progress,
      };
    });

    ref.onDispose(() {
      _subscription?.cancel();
    });

    return {};
  }

  void cancelTransfer(String fileId) {
    // Delegate to FileTransferManager so the actual upload/download stream is aborted
    FileTransferManager.instance.cancelTransfer(fileId);
  }

  void clearCompleted() {
    final active = <String, TransferProgress>{};
    state.forEach((id, progress) {
      if (progress.status == TransferStatus.transferring ||
          progress.status == TransferStatus.pending) {
        active[id] = progress;
      }
    });
    state = active;
  }
}

final transferQueueProvider =
    NotifierProvider<TransferQueueNotifier, Map<String, TransferProgress>>(
  TransferQueueNotifier.new,
);
