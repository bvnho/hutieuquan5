import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/cupertino.dart' show CupertinoAlertDialog, CupertinoDialogAction;
import 'package:flutter/material.dart';
import '../odoo.dart';
import '../style.dart';
import '../ui/ios.dart';
import 'app_catalog.dart';

/// Gọi API giao diện native (model hutieu.mobile.ui trên Odoo).
extension MobileUi on Odoo {
  /// `context` (nếu có) là ngữ cảnh của hành động; được gộp với ngôn ngữ, múi giờ
  /// của người dùng rồi gửi theo kiểu call_kw như web.
  Future<dynamic> ui(String method, [RowData kwargs = const {}]) {
    final args = Map<String, dynamic>.from(kwargs);
    final ctx = args.remove('context');
    return rpc('dataset/call_kw', {
      'model': 'hutieu.mobile.ui',
      'method': 'mobile_$method',
      'args': [],
      'kwargs': {
        ...args,
        'context': {
          ...userContext,
          if (ctx is Map) ...Map<String, dynamic>.from(ctx),
        },
      },
    });
  }

  Future<RowData> uiMap(String method, [RowData kwargs = const {}]) async =>
      Map<String, dynamic>.from(await ui(method, kwargs) as Map);
}

RowData asMap(dynamic v) =>
    v is Map ? Map<String, dynamic>.from(v) : <String, dynamic>{};
List<RowData> asList(dynamic v) =>
    v is List ? [for (final x in v) asMap(x)] : <RowData>[];

/// Odoo không có icon cho menu con, nên đoán theo tên mục.
IconData menuIcon(String name) {
  final n = name.toLowerCase();
  // mục cụ thể đặt trước mục chung
  const map = <String, IconData>{
    'máy chấm công': Icons.tablet_android_outlined,
    'doanh số': Icons.trending_up,
    'doanh thu': Icons.trending_up,
    'báo cáo': Icons.bar_chart,
    'phân tích': Icons.insights,
    'cấu hình': Icons.settings_outlined,
    'thiết lập': Icons.settings_outlined,
    'tham số': Icons.tune,
    'thực đơn': Icons.restaurant_menu,
    'món': Icons.restaurant_menu,
    'nồi': Icons.soup_kitchen_outlined,
    'vận hành': Icons.soup_kitchen_outlined,
    'nguyên liệu': Icons.egg_outlined,
    'sản phẩm': Icons.inventory_2_outlined,
    'kho': Icons.warehouse_outlined,
    'tồn': Icons.warehouse_outlined,
    'nhân viên': Icons.badge_outlined,
    'chấm công': Icons.access_time,
    'lương': Icons.payments_outlined,
    'kế toán': Icons.account_balance_outlined,
    'hóa đơn': Icons.receipt_long_outlined,
    'thanh toán': Icons.payment,
    'khách hàng': Icons.people_outline,
    'liên hệ': Icons.contacts_outlined,
    'nhà cung cấp': Icons.local_shipping_outlined,
    'mua': Icons.shopping_cart_outlined,
    'bán': Icons.point_of_sale,
    'pos': Icons.point_of_sale,
    'đơn': Icons.receipt_outlined,
    'công việc': Icons.task_alt,
    'lịch': Icons.event_outlined,
    'nghỉ': Icons.beach_access_outlined,
    'sản xuất': Icons.precision_manufacturing_outlined,
    'kế hoạch': Icons.view_timeline_outlined,
    'hỗ trợ': Icons.support_agent,
    'helpdesk': Icons.support_agent,
    'phiếu': Icons.confirmation_number_outlined,
    'thảo luận': Icons.forum_outlined,
    'marketing': Icons.campaign_outlined,
    'tổng quan': Icons.dashboard_outlined,
    'ứng dụng': Icons.apps,
    'không gian': Icons.folder_shared_outlined,
  };
  for (final e in map.entries) {
    if (n.contains(e.key)) return e.value;
  }
  return Icons.folder_outlined;
}

const _palette = [
  brandFill,
  Color(0xff198754),
  Color(0xff0d6efd),
  Color(0xffd63384),
  Color(0xfffd7e14),
  Color(0xff20c997),
  Color(0xff6f42c1),
  Color(0xff795548),
];

Color colorFor(String s) => _palette[s.hashCode.abs() % _palette.length];

final _iconCache = <String, Uint8List?>{};

/// Biểu tượng gốc của Odoo (ảnh PNG trong menu). Ứng dụng không có ảnh thì vẽ biểu tượng theo nhóm.
class AppIcon extends StatelessWidget {
  final RowData app;
  final double size;
  const AppIcon({super.key, required this.app, this.size = 54});

  @override
  Widget build(BuildContext context) {
    final data = app['icon'];
    // khóa theo cả nội dung: đổi máy chủ hoặc Odoo đổi hình thì không dùng nhầm ảnh cũ
    final key = data is String ? '${app['id']}|${data.length}|${data.hashCode}' : '';
    if (data is String &&
        !_iconCache.containsKey(key) &&
        (data.startsWith('data:image/png') || data.startsWith('data:image/jpeg'))) {
      try {
        _iconCache[key] = base64Decode(data.split(',').last);
      } catch (_) {
        _iconCache[key] = null;
      }
    }
    final bytes = _iconCache[key];
    if (bytes == null) return _drawn();
    return ClipRRect(
      borderRadius: BorderRadius.circular(size * .26),
      child: Image.memory(
        bytes,
        width: size,
        height: size,
        gaplessPlayback: true,
        excludeFromSemantics: true, // tên ứng dụng đã nằm ngay bên dưới
        errorBuilder: (_, _, _) => _drawn(),
      ),
    );
  }

  Widget _drawn() {
    final look = appLook('${app['name']}');
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [look.group.top, look.group.bottom],
        ),
        borderRadius: BorderRadius.circular(size * .27),
      ),
      child: Icon(look.icon, color: Colors.white, size: size * .52),
    );
  }
}

/// Số kiểu Việt Nam, tối đa 2 số lẻ: 1234.5 → 1.234,5.
String fmtNum(num n) {
  final parts = n.abs().toStringAsFixed(2).split('.');
  final whole = parts[0].replaceAllMapped(RegExp(r'\d(?=(\d{3})+$)'), (m) => '${m[0]}.');
  final decimals = parts[1].replaceAll(RegExp(r'0+$'), '');
  final text = decimals.isEmpty ? whole : '$whole,$decimals';
  return n < 0 && text != '0' ? '-$text' : text;
}

/// Giá trị hiển thị (đã được Odoo định dạng sẵn: tiền, ngày…).
String showValue(dynamic v, [String? type]) {
  if (v == null) return '—';
  if (v is bool) {
    if (type == 'boolean') return v ? 'Có' : 'Không';
    return v ? 'Có' : '—';
  }
  if (v is Map) return '${v['name'] ?? '—'}';
  if (v is num) return fmtNum(v);
  if (v is List) return v.isEmpty ? '—' : '${v.length} dòng';
  final s = '$v'.trim();
  return s.isEmpty ? '—' : s;
}

bool isEmptyValue(dynamic v) =>
    v == null || v == false || (v is String && v.trim().isEmpty);

class ErrorBox extends StatelessWidget {
  final String message;
  final VoidCallback? onRetry;
  const ErrorBox(this.message, {super.key, this.onRetry});
  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.error_outline, color: errorRed, size: 40),
          const SizedBox(height: 8),
          Text(message, textAlign: TextAlign.center),
          if (onRetry != null)
            TextButton.icon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh),
              label: const Text('Thử lại'),
            ),
        ],
      ),
    ),
  );
}

void toast(BuildContext context, String message) {
  ScaffoldMessenger.maybeOf(context)
    ?..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(content: Text(message), behavior: SnackBarBehavior.floating),
    );
}

Future<bool> confirmBox(
  BuildContext context,
  String title, [
  String? body,
  String ok = 'Đồng ý',
  bool danger = false,
  String no = 'Hủy',
]) async =>
    await showDialog<bool>(
      context: context,
      builder: (c) => CupertinoAlertDialog(
        title: Text(title, style: const TextStyle(fontFamily: appFont, fontFamilyFallback: appFontParts)),
        content: body == null ? null : Text(body, style: const TextStyle(fontFamily: appFont, fontFamilyFallback: appFontParts)),
        actions: [
          CupertinoDialogAction(
            textStyle: TextStyle(color: odooPrimary, fontFamily: appFont, fontFamilyFallback: appFontParts),
            onPressed: () => Navigator.pop(c, false),
            child: Text(no),
          ),
          CupertinoDialogAction(
            isDefaultAction: true,
            isDestructiveAction: danger,
            textStyle: TextStyle(color: danger ? errorRed : odooPrimary, fontFamily: appFont, fontFamilyFallback: appFontParts),
            onPressed: () => Navigator.pop(c, true),
            child: Text(ok),
          ),
        ],
      ),
    ) ==
    true;

/// Thẻ nền trắng gọn dùng chung cho mọi màn hình.
class Panel extends StatelessWidget {
  final Widget child;
  final EdgeInsets padding;
  final VoidCallback? onTap;
  const Panel({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(14),
    this.onTap,
  });
  @override
  Widget build(BuildContext context) => PressScale(enabled: onTap != null, child: Card(
    elevation: 0,
    color: brandSurface,
    margin: const EdgeInsets.symmetric(vertical: 5),
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(16),
      side: BorderSide(color: brandBorder, width: .7),
    ),
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: onTap,
      child: Padding(padding: padding, child: child),
    ),
  ));
}
