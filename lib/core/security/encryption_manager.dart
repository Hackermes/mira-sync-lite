import 'dart:convert';
import 'package:cryptography/cryptography.dart';
import 'package:flutter/foundation.dart';
import '../logging/logger.dart';

class EncryptionManager {
  EncryptionManager._internal();
  static final EncryptionManager instance = EncryptionManager._internal();

  // AES-256-GCM for symmetric encryption
  final _aesgcm = AesGcm.with256bits();

  // ECDH P-256 for key exchange (length = 32 for P-256 shared secret)
  final _ecdh = Ecdh.p256(length: 32);

  // Local keypair generated once per session bootup
  EcKeyPair? _localKeyPair;
  EcPublicKey? _localPublicKey;

  // Active derived session keys mapped by device ID
  final Map<String, SecretKey> _sessionKeys = {};

  // Separate sequence numbers for TX (transmit) and RX (receive) per device for replay protection
  final Map<String, int> _lastTxSequenceNumbers = {};
  final Map<String, int> _lastRxSequenceNumbers = {};

  bool _isInitialized = false;

  Future<void> initialize() async {
    if (_isInitialized) return;
    try {
      _localKeyPair = await _ecdh.newKeyPair();
      _localPublicKey = await _localKeyPair!.extractPublicKey();
      _isInitialized = true;
      AppLogger.instance.info(
          'EncryptionManager', 'Secure P-256 ECDH keypair generated successfully.');
    } catch (e) {
      AppLogger.instance.error(
          'EncryptionManager', 'Failed to generate session keypair: $e');
    }
  }

  /// Exports the local public key as a Base64 string to be embedded in handshakes.
  Future<String?> getLocalPublicKeyBase64() async {
    if (!_isInitialized) await initialize();
    if (_localPublicKey == null) return null;
    // Encode x + y coordinates
    final xBytes = _localPublicKey!.x;
    final yBytes = _localPublicKey!.y;
    final combined = [...xBytes, ...yBytes];
    return base64.encode(combined);
  }

  /// Establishes the shared session key by performing ECDH key agreement with peer.
  Future<void> establishSessionKey(
      String peerDeviceId, String peerPublicKeyBase64) async {
    if (!_isInitialized) await initialize();
    try {
      final allBytes = base64.decode(peerPublicKeyBase64);
      final half = allBytes.length ~/ 2;
      final peerPublicKey = EcPublicKey(
        x: allBytes.sublist(0, half),
        y: allBytes.sublist(half),
        type: KeyPairType.p256,
      );

      final sharedSecret = await _ecdh.sharedSecretKey(
        keyPair: _localKeyPair!,
        remotePublicKey: peerPublicKey,
      );

      final sharedSecretBytes = await sharedSecret.extractBytes();

      // Derive 256-bit AES key from shared secret
      final derivedKey = await _aesgcm.newSecretKeyFromBytes(
        sharedSecretBytes.sublist(0, 32),
      );

      _sessionKeys[peerDeviceId] = derivedKey;
      _lastTxSequenceNumbers[peerDeviceId] = 0;
      _lastRxSequenceNumbers[peerDeviceId] = 0;

      AppLogger.instance.info(
          'EncryptionManager',
          'AES-256 Session Key derived for peer: $peerDeviceId');
    } catch (e) {
      AppLogger.instance.error(
          'EncryptionManager', 'Failed to perform ECDH key agreement: $e');
      rethrow;
    }
  }

  /// Test-only method to manually inject a session key for integration testing.
  @visibleForTesting
  Future<void> setSessionKeyForTesting(String peerDeviceId, List<int> keyBytes) async {
    final derivedKey = await _aesgcm.newSecretKeyFromBytes(keyBytes.sublist(0, 32));
    _sessionKeys[peerDeviceId] = derivedKey;
    _lastTxSequenceNumbers[peerDeviceId] = 0;
    _lastRxSequenceNumbers[peerDeviceId] = 0;
  }

  // ================= ENCRYPTION / DECRYPTION ENGINE =================

  /// Encrypts plaintext with AES-256-GCM and adds replay attack headers.
  Future<Map<String, dynamic>> encryptPayload(
      String peerDeviceId, Map<String, dynamic> payload) async {
    final key = _sessionKeys[peerDeviceId];
    if (key == null) return payload; // no session key yet → pass through

    try {
      final nonce = _aesgcm.newNonce();
      final int nextSeq = (_lastTxSequenceNumbers[peerDeviceId] ?? 0) + 1;
      _lastTxSequenceNumbers[peerDeviceId] = nextSeq;

      final securedPayload = Map<String, dynamic>.from(payload);
      securedPayload['_seq'] = nextSeq;
      securedPayload['_time'] = DateTime.now().millisecondsSinceEpoch;

      final clearBytes = utf8.encode(json.encode(securedPayload));

      final secretBox = await _aesgcm.encrypt(
        clearBytes,
        secretKey: key,
        nonce: nonce,
      );

      return {
        '_encrypted': true,
        'nonce': base64.encode(secretBox.nonce),
        'cipher': base64.encode(secretBox.cipherText),
        'tag': base64.encode(secretBox.mac.bytes),
      };
    } catch (e) {
      AppLogger.instance.error('EncryptionManager', 'Encryption failure: $e');
      rethrow;
    }
  }

  /// Decrypts an encrypted GCM frame and validates sequence + timestamp.
  Future<Map<String, dynamic>> decryptPayload(
      String peerDeviceId, Map<String, dynamic> payload) async {
    if (payload['_encrypted'] != true) return payload;

    final key = _sessionKeys[peerDeviceId];
    if (key == null) {
      throw Exception('Session key not established for device $peerDeviceId');
    }

    try {
      final nonceBytes = base64.decode(payload['nonce'] as String);
      final cipherBytes = base64.decode(payload['cipher'] as String);
      final tagBytes = base64.decode(payload['tag'] as String);

      final secretBox = SecretBox(
        cipherBytes,
        nonce: nonceBytes,
        mac: Mac(tagBytes),
      );

      final clearBytes = await _aesgcm.decrypt(secretBox, secretKey: key);
      final Map<String, dynamic> decrypted = json.decode(utf8.decode(clearBytes));

      // Replay attack: check sequence is increasing
      final int seq = decrypted['_seq'] as int? ?? 0;
      final int lastSeq = _lastRxSequenceNumbers[peerDeviceId] ?? 0;
      if (seq <= lastSeq) {
        throw Exception(
            'Replay protection: seq $seq <= lastSeq $lastSeq');
      }
      _lastRxSequenceNumbers[peerDeviceId] = seq;

      // Timestamp check: reject frames older than 5 seconds
      final int timestamp = decrypted['_time'] as int? ?? 0;
      final int now = DateTime.now().millisecondsSinceEpoch;
      if ((now - timestamp).abs() > 5000) {
        throw Exception(
            'Replay protection: timestamp delta ${(now - timestamp).abs()}ms');
      }

      decrypted.remove('_seq');
      decrypted.remove('_time');
      return decrypted;
    } catch (e) {
      AppLogger.instance.error('EncryptionManager', 'Decryption failure: $e');
      rethrow;
    }
  }

  /// Rotates the session key for a specific device (call every 30 minutes).
  Future<void> rotateSessionKey(String peerDeviceId) async {
    AppLogger.instance.info(
        'EncryptionManager', 'Key rotation triggered for $peerDeviceId');
    _localKeyPair = await _ecdh.newKeyPair();
    _localPublicKey = await _localKeyPair!.extractPublicKey();
    // Both nodes must re-run establishSessionKey after rotation.
  }
}
