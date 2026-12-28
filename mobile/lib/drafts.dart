import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

import 'odoo.dart';

/// Đơn đang gọi dở, giữ trên máy để app bị tắt vẫn còn. Chỉ có mã món, số lượng, ghi chú;
/// tên và giá luôn lấy lại từ Odoo. Không chứa mật khẩu hay phiên đăng nhập.
class DraftStore {
  final File? file;
  String? _text;
  Future<void> _last = Future.value();
  DraftStore(File this.file);

  /// Bản chỉ nằm trong bộ nhớ (test, hoặc khi máy không cho ghi file).
  DraftStore.memory() : file = null;

  static Future<DraftStore> forUser(Odoo api) async {
    try {
      final dir = await getApplicationSupportDirectory();
      return DraftStore(File('${dir.path}/draft-${api.accountKey}.json'));
    } catch (_) {
      return DraftStore.memory(); // không có chỗ lưu thì vẫn bán được
    }
  }

  /// File hỏng thì coi như không có đơn dở, không chặn bán hàng.
  Future<List<RowData>?> read() async {
    try {
      final target = file;
      final text = target == null
          ? _text
          : await target.exists()
          ? await target.readAsString()
          : null;
      if (text == null) return null;
      return [for (final row in jsonDecode(text) as List) Map<String, dynamic>.from(row as Map)];
    } catch (_) {
      return null;
    }
  }

  /// Ghi lần lượt theo đúng thứ tự gọi. Danh sách rỗng thì xóa file.
  Future<void> write(List<RowData> orders) {
    final text = orders.isEmpty ? null : jsonEncode(orders);
    return _last = _last.then((_) async {
      final target = file;
      if (target == null) {
        _text = text;
        return;
      }
      try {
        if (text == null) {
          if (await target.exists()) await target.delete();
          return;
        }
        final temporary = File('${target.path}.tmp');
        await temporary.writeAsString(text, flush: true);
        await temporary.rename(target.path);
      } on FileSystemException {
        return; // máy hết chỗ: vẫn bán được, chỉ không giữ được đơn dở
      }
    });
  }
}
