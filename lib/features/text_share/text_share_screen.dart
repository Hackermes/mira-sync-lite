import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import 'text_share_provider.dart';
import '../../core/websocket/websocket_manager.dart';
import '../../core/theme/app_theme.dart';

class TextShareScreen extends ConsumerStatefulWidget {
  const TextShareScreen({super.key});
  @override
  ConsumerState<TextShareScreen> createState() => _TextShareScreenState();
}

class _TextShareScreenState extends ConsumerState<TextShareScreen> {
  final TextEditingController _textController = TextEditingController();

  void _showDeviceSelector(BuildContext context, WidgetRef ref, String content) {
    final activeConns = WebSocketManager.instance.activeConnections;
    if (activeConns.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('No devices connected.'), backgroundColor: AppTheme.warningAmber));
      return;
    }
    showDialog(context: context, builder: (ctx) => AlertDialog(
      title: const Text('Select Recipient'),
      content: SizedBox(width: double.maxFinite, child: ListView.builder(
        shrinkWrap: true, itemCount: activeConns.length,
        itemBuilder: (c, idx) {
          final deviceId = activeConns.keys.elementAt(idx);
          return ListTile(
            leading: const Icon(Icons.devices),
            title: Text(deviceId.substring(0, deviceId.length.clamp(0, 10))),
            onTap: () {
              ref.read(textShareProvider.notifier).sendText(deviceId, content);
              Navigator.of(ctx).pop();
              _textController.clear();
            },
          );
        },
      )),
      actions: [TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('Cancel'))],
    ));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final textShares = ref.watch(textShareProvider);
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(children: [
        Card(child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(children: [
            Expanded(child: TextField(controller: _textController, maxLines: null, decoration: const InputDecoration(hintText: 'Type text, URL, OTP...', border: InputBorder.none))),
            const SizedBox(width: 8),
            CircleAvatar(backgroundColor: theme.colorScheme.primary, child: IconButton(
              icon: const Icon(Icons.send, color: Colors.white),
              onPressed: () { final c = _textController.text.trim(); if (c.isNotEmpty) _showDeviceSelector(context, ref, c); },
            )),
          ]),
        )),
        const SizedBox(height: 16),
        Expanded(
          child: textShares.isEmpty
              ? Center(child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                  Icon(Icons.speaker_notes_off_outlined, size: 48, color: theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.4)),
                  const SizedBox(height: 12), const Text('No text shared yet.'),
                ]))
              : ListView.separated(
                  itemCount: textShares.length, separatorBuilder: (_, s) => const SizedBox(height: 12),
                  itemBuilder: (ctx, idx) {
                    final item = textShares[idx];
                    return Align(
                      alignment: item.isOutgoing ? Alignment.centerRight : Alignment.centerLeft,
                      child: FractionallySizedBox(widthFactor: 0.8, child: Container(
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: item.isOutgoing ? theme.colorScheme.primary.withValues(alpha: 0.12) : theme.colorScheme.surfaceContainerHighest,
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                            Text(item.isOutgoing ? 'Me' : item.senderName, style: theme.textTheme.bodySmall),
                            _buildTypeTag(theme, item.type),
                          ]),
                          const SizedBox(height: 8),
                          if (item.type == TextContentType.command)
                            Container(
                              width: double.infinity, padding: const EdgeInsets.all(8),
                              decoration: BoxDecoration(color: Colors.black.withValues(alpha: 0.5), borderRadius: BorderRadius.circular(8)),
                              child: Text(item.content, style: GoogleFonts.firaCode(fontSize: 12, color: Colors.greenAccent)),
                            )
                          else
                            Text(item.content, style: item.type == TextContentType.url ? theme.textTheme.bodyLarge?.copyWith(color: Colors.blueAccent, decoration: TextDecoration.underline) : theme.textTheme.bodyLarge),
                          const SizedBox(height: 8),
                          Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                            Text(DateTime.fromMillisecondsSinceEpoch(item.timestamp).toString().substring(11, 16), style: theme.textTheme.bodySmall),
                            IconButton(icon: const Icon(Icons.copy, size: 16), onPressed: () {
                              Clipboard.setData(ClipboardData(text: item.content));
                              ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Copied!'), duration: Duration(seconds: 1)));
                            }),
                          ]),
                        ]),
                      )),
                    );
                  },
                ),
        ),
      ]),
    );
  }

  Widget _buildTypeTag(ThemeData theme, TextContentType type) {
    String label = 'NOTE';
    Color color = Colors.grey;
    switch (type) {
      case TextContentType.url: label = 'LINK'; color = Colors.blue; break;
      case TextContentType.otp: label = 'OTP'; color = AppTheme.successGreen; break;
      case TextContentType.command: label = 'CMD'; color = Colors.orange; break;
      default: break;
    }
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(color: color.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(4)),
      child: Text(label, style: GoogleFonts.outfit(fontSize: 8, fontWeight: FontWeight.bold, color: color, letterSpacing: 1)),
    );
  }
}
