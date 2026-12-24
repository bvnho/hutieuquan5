import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

/// Tùy chọn hiển thị lưu trên máy (chế độ sáng/tối, ứng dụng đã ghim). Không chứa dữ liệu của quán.
class Prefs {
  final File? file;
  final Map<String, dynamic> _data;
  Prefs._(this.file, this._data);

  /// Bản chỉ nằm trong bộ nhớ (test, hoặc khi máy không cho ghi file).
  Prefs.memory() : this._(null, {});

  static Prefs instance = Prefs.memory();

  static Future<void> load() async {
    try {
      final file = File('${(await getApplicationSupportDirectory()).path}/prefs.json');
      final raw = await file.exists() ? jsonDecode(await file.readAsString()) : null;
      instance = Prefs._(file, raw is Map ? Map<String, dynamic>.from(raw) : {});
    } catch (_) {
      instance = Prefs.memory();
    }
  }

  void _set(String key, dynamic value) {
    _data[key] = value;
    final target = file;
    if (target == null) return;
    // Ghi hỏng chỉ mất tùy chọn hiển thị, không ảnh hưởng bán hàng.
    try {
      target.writeAsStringSync(jsonEncode(_data));
    } on FileSystemException {
      return;
    }
  }

  /// 'system', 'light' hoặc 'dark'.
  String get appearance => _data['appearance'] is String ? _data['appearance'] : 'system';
  set appearance(String v) => _set('appearance', v);

  List<String> pins(String account) {
    final all = _data['pins'];
    final own = all is Map ? all[account] : null;
    return own is List ? [for (final x in own) '$x'] : [];
  }

  void setPins(String account, List<String> pins) =>
      _set('pins', {if (_data['pins'] is Map) ..._data['pins'] as Map, account: pins});
}
