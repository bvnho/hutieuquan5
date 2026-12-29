import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../generic/ui_api.dart';
import '../odoo.dart';

/// Việc người dùng vừa bấm trên thông báo hay màn hình cuộc gọi của máy.
class PushEvent {
  PushEvent(RowData data)
    : action = '${data['action']}',
      channel = data['channel'] is int ? data['channel'] as int : 0,
      title = '${data['title'] ?? ''}',
      muted = data['muted'] == true;
  final String action, title;
  final int channel;
  final bool muted;
}

/// Cầu nối tới thông báo của máy (Push.kt trên Android, PushCenter trong AppDelegate.swift trên iPhone).
/// Máy chủ chưa có khóa, hoặc máy không hỗ trợ, thì app chạy bình thường, chỉ không có thông báo.
class Push {
  static const _native = MethodChannel('hutieu/push');
  static String? _token;

  static Future<dynamic> _call(String method, [Object? args]) async {
    try {
      return await _native.invokeMethod<dynamic>(method, args);
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  /// Nghe việc từ thông báo. Việc bấm lúc app còn tắt được gửi lại ngay khi bắt đầu nghe.
  static Future<void> listen(void Function(PushEvent) onEvent) {
    _native.setMethodCallHandler((call) async {
      if (call.method == 'event') onEvent(PushEvent(asMap(call.arguments)));
    });
    return _call('listen');
  }

  static Future<void> pause() {
    _native.setMethodCallHandler(null);
    return _call('pause');
  }

  /// Xin quyền rồi báo máy chủ mã của máy này. Gọi sau khi đăng nhập.
  static Future<void> start(Odoo api) async {
    try {
      final config = await api.uiMap('push_config');
      final ready = switch (defaultTargetPlatform) {
        TargetPlatform.iOS => config['ios'] == true,
        TargetPlatform.android => config['android'] is Map,
        _ => false,
      };
      if (!ready) return; // không hỏi quyền khi chưa dùng tới
      final device = await _call('start', {
        ...config,
        'server': api.server.toString(),
        'db': api.db,
      });
      if (device is! Map) return;
      await api.ui('push_register', Map<String, dynamic>.from(device));
      _token = '${device['token']}';
    } catch (_) {
      return; // lần mở app sau đăng ký lại
    }
  }

  /// Đăng xuất: máy này không nhận thông báo của tài khoản cũ nữa, kể cả khi đang mất mạng.
  static Future<void> stop(Odoo api) async {
    final token = _token;
    _token = null;
    await _call('stop');
    if (token == null) return;
    try {
      await api.ui('push_unregister', {'token': token}).timeout(const Duration(seconds: 5));
    } catch (_) {
      return;
    }
  }

  /// Đã đọc trong app thì thông báo của cuộc trò chuyện đó không còn cần.
  static void clear(int channel) => unawaited(_call('clear', channel));

  static void callEnded(int channel) => unawaited(_call('callEnded', channel));
}
