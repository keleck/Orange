/// 敏感数据加密工具
///
/// 用于加密本地存储中的敏感信息（如订阅 URL、token 等），
/// 防止配置目录被复制、备份包被转发时泄露订阅地址。
///
/// 安全模型：
/// - 算法：AES-256-GCM（带认证，密文被篡改会解密失败而不是返回垃圾）
/// - 密钥：每次安装随机生成，存在系统钥匙串（macOS）/ DPAPI（Windows），
///   见 [SecureStore]。密钥不在二进制里。
/// - 兼容：旧的 `ENC:` 前缀是早期 XOR 混淆（密钥写死在代码里，等同没有加密），
///   仍可解密，但下次保存会写成新的 `ENC2:` 格式，自动迁移。
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:encrypt/encrypt.dart' as enc;

import 'secure_store.dart';

/// 敏感数据加密器
class SensitiveDataEncryptor {
  /// 新格式：AES-GCM
  static const String _encryptedPrefix = 'ENC2:';

  /// 旧格式：XOR 混淆，仅用于兼容与迁移
  static const String _legacyPrefix = 'ENC:';
  static const String _legacyKey = 'FlClash_Local_Storage_2024_secure_key';

  static const int _nonceLength = 12;

  static enc.Encrypter? _encrypter;

  static enc.Encrypter? _buildEncrypter() {
    if (!SecureStore.isReady) return null;
    return _encrypter ??= enc.Encrypter(
      enc.AES(enc.Key(SecureStore.key), mode: enc.AESMode.gcm),
    );
  }

  /// 加密字符串（AES-256-GCM）
  static String encrypt(String plainText) {
    if (plainText.isEmpty) return plainText;
    try {
      final encrypter = _buildEncrypter();
      if (encrypter == null) return plainText;
      final iv = enc.IV.fromSecureRandom(_nonceLength);
      final encrypted = encrypter.encrypt(plainText, iv: iv);
      final payload = Uint8List.fromList([...iv.bytes, ...encrypted.bytes]);
      return '$_encryptedPrefix${base64.encode(payload)}';
    } catch (_) {
      // 加密失败就存明文，宁可少一层保护也不能丢数据
      return plainText;
    }
  }

  /// 解密字符串，兼容旧的 XOR 格式
  static String decrypt(String text) {
    if (text.isEmpty) return text;
    if (text.startsWith(_encryptedPrefix)) {
      return _decryptGcm(text);
    }
    if (text.startsWith(_legacyPrefix)) {
      return _decryptLegacy(text);
    }
    // 没有前缀：早期明文数据
    return text;
  }

  static String _decryptGcm(String text) {
    try {
      final encrypter = _buildEncrypter();
      if (encrypter == null) return text;
      final raw = base64.decode(text.substring(_encryptedPrefix.length));
      if (raw.length <= _nonceLength) return text;
      final nonce = raw.sublist(0, _nonceLength);
      final body = raw.sublist(_nonceLength);
      return encrypter.decrypt(
        enc.Encrypted(Uint8List.fromList(body)),
        iv: enc.IV(Uint8List.fromList(nonce)),
      );
    } catch (_) {
      // 密钥变了（例如钥匙串被拒、换了设备）时解不开。
      // 返回空串而不是把密文当 URL 用，界面上表现为「需要重新添加订阅」。
      return '';
    }
  }

  /// 旧格式：XOR + base64。仅用于把历史数据读出来，之后会以新格式重写。
  static String _decryptLegacy(String text) {
    try {
      final encoded = text.substring(_legacyPrefix.length);
      final bytes = base64.decode(encoded);
      final keyBytes = utf8.encode(_legacyKey);
      final out = Uint8List(bytes.length);
      for (var i = 0; i < bytes.length; i++) {
        out[i] = bytes[i] ^ keyBytes[i % keyBytes.length];
      }
      return utf8.decode(out);
    } catch (_) {
      return text;
    }
  }

  /// 检查字符串是否已加密（新格式）
  static bool isEncrypted(String text) {
    return text.startsWith(_encryptedPrefix);
  }

  /// 是否是历史 XOR 格式，需要在下次保存时迁移
  static bool isLegacyEncrypted(String text) {
    return text.startsWith(_legacyPrefix);
  }

  /// 加密 URL（如果是有效的 HTTP/HTTPS URL）
  static String encryptUrl(String url) {
    if (url.isEmpty) return url;
    if (url.toLowerCase().startsWith('http://') ||
        url.toLowerCase().startsWith('https://')) {
      return encrypt(url);
    }
    return url;
  }

  /// 解密 URL
  static String decryptUrl(String url) {
    return decrypt(url);
  }
}
