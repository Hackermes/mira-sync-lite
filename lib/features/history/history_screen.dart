import 'dart:io';
import 'package:flutter/services.dart';
import 'package:flutter/material.dart';
import '../../core/storage/local_storage.dart';
import '../../core/theme/app_theme.dart';

class TransferHistoryScreen extends StatefulWidget {
  const TransferHistoryScreen({super.key});
  @override
  State<TransferHistoryScreen> createState() => _TransferHistoryScreenState();
}

class _TransferHistoryScreenState extends State<TransferHistoryScreen> {
  List<HistoryRecord> _records = [];
  bool _isLoading = true;

  @override
  void initState() { super.initState(); _loadHistory(); }

  Future<void> _loadHistory() async {
    final records = await LocalStorage.instance.getHistory();
    if (mounted) setState(() { _records = records; _isLoading = false; });
  }

  String _formatBytes(int bytes) {
    if (bytes <= 0) return '0 B';
    const suffixes = ['B', 'KB', 'MB', 'GB', 'TB'];
    var i = 0; double size = bytes.toDouble();
    while (size >= 1024 && i < suffixes.length - 1) { size /= 1024; i++; }
    return '${size.toStringAsFixed(1)} ${suffixes[i]}';
  }

  Future<void> _showFileOptionsSheet(BuildContext context, String fileName) async {
    final settings = await LocalStorage.instance.getSettings();
    final filePath = '${settings.downloadDirectory}/$fileName';
    final file = File(filePath);

    if (!await file.exists()) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text('File "$fileName" does not exist on disk.'),
          backgroundColor: AppTheme.errorRed,
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        ));
      }
      return;
    }

    final isVideo = fileName.toLowerCase().endsWith('.mp4') ||
        fileName.toLowerCase().endsWith('.mov') ||
        fileName.toLowerCase().endsWith('.mkv') ||
        fileName.toLowerCase().endsWith('.avi') ||
        fileName.toLowerCase().endsWith('.3gp') ||
        fileName.toLowerCase().endsWith('.webm');

    final isImage = fileName.toLowerCase().endsWith('.jpg') ||
        fileName.toLowerCase().endsWith('.jpeg') ||
        fileName.toLowerCase().endsWith('.png') ||
        fileName.toLowerCase().endsWith('.webp') ||
        fileName.toLowerCase().endsWith('.gif') ||
        fileName.toLowerCase().endsWith('.heic');

    if (!context.mounted) return;

    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Container(
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.surface,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
        ),
        padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 16),
        child: SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 40,
                height: 4,
                margin: const EdgeInsets.only(bottom: 20),
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.onSurfaceVariant.withValues(alpha: 0.2),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              Text(
                fileName,
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              const SizedBox(height: 20),
              ListTile(
                leading: Icon(
                  isVideo
                      ? Icons.play_circle_outline_rounded
                      : (isImage ? Icons.image_outlined : Icons.insert_drive_file_outlined),
                  color: Theme.of(context).colorScheme.primary,
                ),
                title: Text(
                  isVideo ? 'Play Video' : (isImage ? 'View Photo' : 'Open File'),
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                subtitle: const Text('Open with default system player/viewer'),
                onTap: () async {
                  Navigator.pop(ctx);
                  await _openFileDirectly(context, filePath);
                },
              ),
              const Divider(),
              ListTile(
                leading: Icon(
                  Icons.folder_open_rounded,
                  color: Theme.of(context).colorScheme.primary,
                ),
                title: const Text(
                  'Show in Folder',
                  style: TextStyle(fontWeight: FontWeight.w600),
                ),
                subtitle: const Text('Open containing directory'),
                onTap: () async {
                  Navigator.pop(ctx);
                  await _openFileFolder(context, filePath);
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _openFileDirectly(BuildContext context, String filePath) async {
    try {
      if (Platform.isMacOS) {
        await Process.run('open', [filePath]);
      } else if (Platform.isAndroid) {
        const channel = MethodChannel('com.mira.sync.mira_sync_lite/background');
        await channel.invokeMethod('openFileLocation', {'filePath': filePath, 'isDirectory': false});
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text('Could not play/open file: $e'),
          backgroundColor: AppTheme.errorRed,
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        ));
      }
    }
  }

  Future<void> _openFileFolder(BuildContext context, String filePath) async {
    try {
      if (Platform.isMacOS) {
        await Process.run('open', ['-R', filePath]);
      } else if (Platform.isAndroid) {
        const channel = MethodChannel('com.mira.sync.mira_sync_lite/background');
        final file = File(filePath);
        final parentPath = file.parent.path;
        await channel.invokeMethod('openFileLocation', {'filePath': parentPath, 'isDirectory': true});
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text('Could not open folder: $e'),
          backgroundColor: AppTheme.errorRed,
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        ));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (_isLoading) return const Center(child: CircularProgressIndicator());
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          Text('Transfer History', style: theme.textTheme.titleMedium),
          if (_records.isNotEmpty) TextButton.icon(
            onPressed: () async { await LocalStorage.instance.clearHistory(); _loadHistory(); },
            icon: const Icon(Icons.delete_sweep_outlined, size: 18), label: const Text('Clear'),
            style: TextButton.styleFrom(foregroundColor: Colors.redAccent),
          ),
        ]),
        const SizedBox(height: 16),
        Expanded(
          child: _records.isEmpty
              ? Center(child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                  Icon(Icons.history_toggle_off, size: 48, color: theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.4)),
                  const SizedBox(height: 12), const Text('No transfers recorded.'),
                ]))
              : ListView.separated(
                  itemCount: _records.length, separatorBuilder: (_, s) => const SizedBox(height: 12),
                  itemBuilder: (ctx, idx) {
                    final r = _records[idx];
                    final ok = r.status.toLowerCase() == 'completed';
                    return Card(
                      child: ListTile(
                        onTap: ok ? () => _showFileOptionsSheet(context, r.fileName) : null,
                        leading: CircleAvatar(
                          backgroundColor: (ok ? AppTheme.successGreen : AppTheme.errorRed).withValues(alpha: 0.08),
                          child: Icon(ok ? Icons.check_circle_outline : Icons.error_outline, color: ok ? AppTheme.successGreen : AppTheme.errorRed),
                        ),
                        title: Text(r.fileName, maxLines: 1, overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontWeight: ok ? FontWeight.w600 : FontWeight.normal)),
                        subtitle: Text('${_formatBytes(r.fileSize)} • ${r.sender} → ${r.receiver}'),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(r.status, style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: ok ? AppTheme.successGreen : AppTheme.errorRed)),
                            if (ok) ...[
                              const SizedBox(width: 8),
                              Icon(Icons.folder_open_rounded, size: 18, color: AppTheme.successGreen),
                            ],
                          ],
                        ),
                      ),
                    );
                  },
                ),
        ),
      ]),
    );
  }
}
