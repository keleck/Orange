import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/services.dart';

import 'path.dart';

/// 本地敏感数据的密钥管理。
///
/// 密钥不写在代码里（写死在二进制里的密钥等于没有加密）。
/// 优先向原生层要：macOS 用系统钥匙串（Keychain），
/// 拿不到时退化成「应用数据目录下的随机密钥文件」——
/// 至少是每台设备随机生成，而不是所有人共用一个常量。
class SecureStore {
  static const MethodChannel _channel = MethodChannel('mxycloud/keystore');
  static const String _keyFileName = '.mxy_secure_key';

  static Uint8List? _key;
  static bool _fromKeychain = false;

  static bool get isReady => _key != null;

  /// 是否来自系统钥匙串（false 表示退化到了本地文件）
  static bool get isFromKeychain => _fromKeychain;

  static Uint8List get key {
    final value = _key;
    if (value == null) {
      throw StateError('SecureStore 尚未初始化，请在启动时 await ensureKey()');
    }
    return value;
  }

  /// 启动时调用一次。必须在读取配置之前完成。
  static Future<void> ensureKey() async {
    if (_key != null) return;
    final fromNative = await _loadFromNative();
    if (fromNative != null) {
      _key = fromNative;
      _fromKeychain = true;
      return;
    }
    _key = await _loadOrCreateFileKey();
  }

  static Future<Uint8List?> _loadFromNative() async {
    if (!(Platform.isMacOS || Platform.isWindows)) return null;
    try {
      final raw = await _channel.invokeMethod<String>('key');
      if (raw == null || raw.isEmpty) return null;
      final bytes = base64.decode(raw);
      return bytes.length == 32 ? bytes : null;
    } catch (_) {
      return null;
    }
  }

  static Future<Uint8List> _loadOrCreateFileKey() async {
    try {
      final dir = await AppPath().dataDir.future;
      final file = File('${dir.path}/$_keyFileName');
      if (await file.exists()) {
        final bytes = await file.readAsBytes();
        if (bytes.length == 32) return bytes;
      }
      final fresh = _randomBytes(32);
      await file.writeAsBytes(fresh, flush: true);
      // 尽力收紧权限，失败也不影响功能
      if (!Platform.isWindows) {
        try {
          await Process.run('chmod', ['600', file.path]);
        } catch (_) {}
      }
      return fresh;
    } catch (_) {
      // 极端情况：目录不可写。用进程内随机密钥，本次运行内可用
      return _randomBytes(32);
    }
  }

  static Uint8List _randomBytes(int length) {
    final random = Random.secure();
    return Uint8List.fromList(
      List<int>.generate(length, (_) => random.nextInt(256)),
    );
  }
}
