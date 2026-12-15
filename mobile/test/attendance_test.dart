import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hutieu_mobile/attendance.dart';
import 'package:hutieu_mobile/odoo.dart';

/// Giả lập API chấm công của Odoo (pos.order.hutieu_mobile_attendance / _check).
class FakeOdoo extends Odoo {
  bool inShift = false;
  int checks = 0;
  FakeOdoo() : super(Uri.parse('http://localhost:8069'));
  @override
  Future<dynamic> pos(String action, [RowData values = const {}]) async {
    if (action == 'check') {
      checks++;
      inShift = !inShift;
    }
    return {
      'employee': 'Lê Văn Hùng',
      'checked_in': inShift,
      'since': inShift ? '2026-12-15 01:30:00' : false,
      'hours_today': inShift ? 0.5 : 0.0,
      'shifts': [
        'Ca sáng · 08:00–12:00\n${inShift ? "Đang chấm công" : "Chưa chấm công"}',
      ],
    };
  }
}

void main() {
  testWidgets('Vào ca rồi ra ca, có bước xác nhận', (tester) async {
    final api = FakeOdoo();
    await tester.pumpWidget(MaterialApp(home: AttendancePage(api: api)));
    await tester.pumpAndSettle();
    expect(find.text('Lê Văn Hùng'), findsOneWidget);
    expect(find.text('Ngoài ca'), findsOneWidget);
    expect(find.text('Kế hoạch hôm nay'), findsOneWidget);
    expect(find.textContaining('Ca sáng · 08:00–12:00'), findsOneWidget);

    await tester.tap(find.text('Vào ca'));
    await tester.pumpAndSettle();
    expect(find.text('Vào ca?'), findsOneWidget);
    await tester.tap(find.text('Xác nhận'));
    await tester.pumpAndSettle();
    expect(api.checks, 1);
    expect(find.text('Đang trong ca'), findsOneWidget);
    expect(find.textContaining('Đang chấm công'), findsOneWidget);
    expect(
      find.textContaining('Vào ca lúc 08:30'),
      findsOneWidget,
    ); // 01:30 UTC = 08:30 giờ VN

    await tester.tap(find.text('Ra ca'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Hủy'));
    await tester.pumpAndSettle();
    expect(api.checks, 1, reason: 'Hủy thì không gửi');
  });
}
