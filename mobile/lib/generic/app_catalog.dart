import 'package:flutter/material.dart';

import '../odoo.dart';

/// Nhóm ứng dụng trên app. Màu và biểu tượng ở đây chỉ dùng khi Odoo không có ảnh cho ứng dụng.
enum AppGroup {
  sales('Bán hàng', Color(0xff1f63dd), Color(0xff0d43aa)),
  stock('Kho và sản xuất', Color(0xff12857a), Color(0xff0a5e57)),
  people('Nhân sự', Color(0xff7a58cf), Color(0xff5636a6)),
  finance('Kế toán và giấy tờ', Color(0xff2f7d4a), Color(0xff1d5a33)),
  work('Lịch và công việc', Color(0xffbd5a0c), Color(0xff8f3f04)),
  reach('Khách hàng và liên lạc', Color(0xffbf3f6d), Color(0xff932a50)),
  system('Hệ thống', Color(0xff566a85), Color(0xff3b4c63));

  final String label;
  final Color top, bottom;
  const AppGroup(this.label, this.top, this.bottom);
}

typedef AppLook = ({AppGroup group, IconData icon});

/// Nhận theo tên (tiếng Việt và tiếng Anh). Mục cụ thể đặt trước mục chung.
final _rules = <(RegExp, AppGroup, IconData)>[
  (RegExp(r'hủ tiếu'), AppGroup.sales, Icons.ramen_dining),
  (RegExp(r'mã vạch|barcode'), AppGroup.stock, Icons.qr_code_scanner),
  (RegExp(r'^pos$|điểm bán|point of sale'), AppGroup.sales, Icons.point_of_sale),
  (RegExp(r'mua hàng|purchase'), AppGroup.stock, Icons.shopping_cart),
  (RegExp(r'tồn kho|kho hàng|inventory'), AppGroup.stock, Icons.warehouse),
  (RegExp(r'sản xuất|manufactur'), AppGroup.stock, Icons.precision_manufacturing),
  (RegExp(r'plm|vòng đời'), AppGroup.stock, Icons.schema),
  (RegExp(r'bảo dưỡng|bảo trì|maintenance'), AppGroup.stock, Icons.build),
  (RegExp(r'sửa chữa|repair'), AppGroup.stock, Icons.handyman),
  (RegExp(r'chất lượng|quality'), AppGroup.stock, Icons.verified),
  (RegExp(r'đội xe|fleet'), AppGroup.stock, Icons.local_shipping),
  (RegExp(r'thuê bao|subscription'), AppGroup.sales, Icons.autorenew),
  (RegExp(r'cho thuê|rental'), AppGroup.sales, Icons.key),
  (RegExp(r'thẻ quà|khách hàng thân thiết|loyalty'), AppGroup.sales, Icons.card_giftcard),
  (RegExp(r'bán hàng|sales'), AppGroup.sales, Icons.storefront),
  (RegExp(r'bảng lương|payroll|lương'), AppGroup.people, Icons.payments),
  (RegExp(r'chấm công|attendance'), AppGroup.people, Icons.fingerprint),
  (RegExp(r'ngày nghỉ|nghỉ phép|time off'), AppGroup.people, Icons.beach_access),
  (RegExp(r'tuyển dụng|recruit'), AppGroup.people, Icons.person_search),
  (RegExp(r'đánh giá|appraisal'), AppGroup.people, Icons.reviews),
  (RegExp(r'elearning|đào tạo|khóa học|academy|học'), AppGroup.people, Icons.school),
  (RegExp(r'nhân viên|employee|nhân sự'), AppGroup.people, Icons.badge),
  (RegExp(r'ăn trưa|lunch'), AppGroup.people, Icons.lunch_dining),
  (RegExp(r'chi phí|expense'), AppGroup.finance, Icons.receipt),
  (RegExp(r'hóa đơn|kế toán|invoic|account'), AppGroup.finance, Icons.request_quote),
  (RegExp(r'ký tài liệu|chữ ký|\bsign\b|ký điện tử|ký '), AppGroup.finance, Icons.draw),
  (RegExp(r'tài liệu|document'), AppGroup.finance, Icons.folder),
  (RegExp(r'phê duyệt|approval'), AppGroup.finance, Icons.fact_check),
  (RegExp(r'báo cáo|tổng quan|dashboard|bảng tính|spreadsheet'), AppGroup.finance, Icons.insights),
  (RegExp(r'lịch hẹn|cuộc hẹn|appointment'), AppGroup.work, Icons.event_available),
  (RegExp(r'kế hoạch|planning'), AppGroup.work, Icons.view_week),
  (RegExp(r'lịch|calendar'), AppGroup.work, Icons.calendar_month),
  (RegExp(r'việc cần làm|to-?do|ghi chú'), AppGroup.work, Icons.checklist),
  (RegExp(r'dự án|project'), AppGroup.work, Icons.view_kanban),
  (RegExp(r'dịch vụ hiện trường|field service'), AppGroup.work, Icons.home_repair_service),
  (RegExp(r'bệnh viện|phòng khám|hospital|y tế'), AppGroup.work, Icons.medical_services),
  (RegExp(r'hỗ trợ|helpdesk|support'), AppGroup.reach, Icons.support_agent),
  (RegExp(r'thảo luận|discuss'), AppGroup.reach, Icons.forum),
  (RegExp(r'whatsapp|live ?chat|trò chuyện'), AppGroup.reach, Icons.chat),
  (RegExp(r'sms'), AppGroup.reach, Icons.sms),
  (RegExp(r'mạng xã hội|social'), AppGroup.reach, Icons.thumb_up),
  (RegExp(r'email|marketing'), AppGroup.reach, Icons.campaign),
  (RegExp(r'sự kiện|event'), AppGroup.reach, Icons.confirmation_number),
  (RegExp(r'khảo sát|survey'), AppGroup.reach, Icons.poll),
  (RegExp(r'trang web|website|thương mại điện tử'), AppGroup.reach, Icons.language),
  (RegExp(r'crm|cơ hội'), AppGroup.reach, Icons.handshake),
  (RegExp(r'liên hệ|contact|danh bạ'), AppGroup.reach, Icons.contacts),
  (RegExp(r'kiến thức|tri thức|knowledge'), AppGroup.work, Icons.menu_book),
  (RegExp(r'studio'), AppGroup.system, Icons.design_services),
  (RegExp(r'cài đặt|thiết lập|settings'), AppGroup.system, Icons.settings),
  (RegExp(r'ứng dụng|apps'), AppGroup.system, Icons.widgets),
];

AppLook appLook(String name) {
  final n = name.trim().toLowerCase();
  for (final (rule, group, icon) in _rules) {
    if (rule.hasMatch(n)) return (group: group, icon: icon);
  }
  return (group: AppGroup.system, icon: Icons.extension);
}

/// Khóa ổn định để ghim: mã menu của Odoo, không phụ thuộc tên hay ngôn ngữ.
String appKey(RowData app) {
  final xmlid = '${app['xmlid'] ?? ''}';
  return xmlid.isNotEmpty ? xmlid : '${app['name']}';
}
