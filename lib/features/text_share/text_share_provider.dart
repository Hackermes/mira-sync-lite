import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';
import '../../core/storage/local_storage.dart';
import '../../core/websocket/websocket_manager.dart';
import '../../core/logging/logger.dart';

enum TextContentType { plain, url, otp, note, command }

class TextShareItem {
  final String messageId;
  final String senderName;
  final String content;
  final TextContentType type;
  final int timestamp;
  final bool isOutgoing;

  const TextShareItem({
    required this.messageId,
    required this.senderName,
    required this.content,
    required this.type,
    required this.timestamp,
    required this.isOutgoing,
  });
}

class TextShareNotifier extends Notifier<List<TextShareItem>> {
  @override
  List<TextShareItem> build() {
    WebSocketManager.instance.addMessageListener(_handleIncomingTextShare);
    return [];
  }

  TextContentType _classifyContent(String text) {
    if (text.trim().startsWith('http://') ||
        text.trim().startsWith('https://')) {
      return TextContentType.url;
    }
    final otpRegExp = RegExp(r'^\d{4,8}$');
    if (otpRegExp.hasMatch(text.trim())) {
      return TextContentType.otp;
    }
    if (text.trim().startsWith(r'$ ') ||
        text.trim().startsWith('./') ||
        text.trim().startsWith('git ')) {
      return TextContentType.command;
    }
    return TextContentType.note;
  }

  Future<void> sendText(String destinationDeviceId, String content) async {
    final mySettings = await LocalStorage.instance.getSettings();
    final myId = LocalStorage.instance.deviceId;
    final messageId = const Uuid().v4();
    final timestamp = DateTime.now().millisecondsSinceEpoch;
    final contentType = _classifyContent(content);

    final packet = {
      'type': 'text_share',
      'messageId': messageId,
      'sourceDevice': myId,
      'senderName': mySettings.deviceName,
      'timestamp': timestamp,
      'content': content,
      'contentType': contentType.name,
    };

    await WebSocketManager.instance.sendPacket(destinationDeviceId, packet);
    AppLogger.instance
        .info('TextShareNotifier', 'Text share sent to $destinationDeviceId.');

    final item = TextShareItem(
      messageId: messageId,
      senderName: 'Me',
      content: content,
      type: contentType,
      timestamp: timestamp,
      isOutgoing: true,
    );
    state = [item, ...state];
  }

  void _handleIncomingTextShare(
      String senderDeviceId, Map<String, dynamic> payload) {
    if (payload['type'] != 'text_share') return;

    final String messageId = payload['messageId'] as String? ?? '';
    final String senderName = payload['senderName'] as String? ?? 'Peer';
    final String content = payload['content'] as String? ?? '';
    final String contentTypeStr =
        payload['contentType'] as String? ?? 'note';
    final int timestamp = payload['timestamp'] as int? ?? 0;

    TextContentType contentType = TextContentType.note;
    for (final val in TextContentType.values) {
      if (val.name == contentTypeStr) {
        contentType = val;
        break;
      }
    }

    final item = TextShareItem(
      messageId: messageId,
      senderName: senderName,
      content: content,
      type: contentType,
      timestamp: timestamp,
      isOutgoing: false,
    );
    state = [item, ...state];
  }

  void clearSharedItems() => state = [];
}

final textShareProvider =
    NotifierProvider<TextShareNotifier, List<TextShareItem>>(
  TextShareNotifier.new,
);
