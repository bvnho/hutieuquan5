import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hutieu_mobile/work.dart';
import 'package:hutieu_mobile/odoo.dart';

class WorkFake extends Odoo {
  WorkFake() : super(Uri.parse('https://example.invalid'));
  List? lastDomain;
  RowData? saved;
  bool manager = true;
  @override
  Future<dynamic> work(
    String model,
    String method, [
    List args = const [],
    RowData kwargs = const {},
  ]) async {
    if (method == 'mobile_options') {
      return {
        'tabs': {
          for (final t in {
            'ticket': 'Helpdesk',
            'shift': 'Kế hoạch',
            if (manager) 'appointment': 'Lịch hẹn',
          }.entries)
            t.key: {
              'title': t.value,
              'states': {'new': 'Dự kiến'},
              'fields': ['name'],
            },
        },
        'colors': {
          'new': ['#ffedc2', '#754800'],
        },
        'priority': {'0': 'Thường'},
        'plan': manager,
        'pay_manager': manager,
        'pay_modes': {
          'monthly': 'Lương tháng',
          'hourly': 'Theo giờ',
          'fixed': 'Cố định theo ca',
        },
        'booking': manager,
        'company': 1,
        'employees': [
          {'id': 2, 'name': 'Thu ngân A'},
        ],
        'tables': [],
      };
    }
    if (method == 'search_read') {
      lastDomain = args.first;
      return <RowData>[
        if (model == 'shift')
          {
            'id': 2,
            'revision': 'v1',
            'pay_mode': 'hourly',
            'pay_rate': 30000,
            'attendance_summary': 'Đã đối chiếu · 180.000 ₫',
            'name': 'Ca sáng',
            'employee_id': [2, 'Thu ngân A'],
            'state': 'new',
            'start_at': '2026-12-15 00:00:00',
            'end_at': '2026-12-15 06:00:00',
          },
      ];
    }
    if (method == 'payroll_preview') {
      return {
        'title': 'Tháng thử',
        'summary': '1/1 ca · 180.000 ₫',
        'lines': ['Ca sáng'],
        'ready': true,
        'revision': 'calc1',
        'notice': 'Chờ duyệt',
      };
    }
    if (method == 'prepare_shift_slip') {
      expect(args.last, 'calc1');
      return {'number': 'P001'};
    }
    saved = args.last;
    return true;
  }
}

void main() {
  test('Vietnam date crosses UTC day', () {
    expect(serverTime(DateTime.utc(2026, 12, 15, 1)), '2026-12-14 18:00:00');
    expect(shopTime('2026-12-14 18:00:00'), DateTime.utc(2026, 12, 15, 1));
  });
  testWidgets('Day/week, shift editing, revision and role refresh', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 720);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    final api = WorkFake();
    await tester.pumpWidget(MaterialApp(home: WorkPage(api: api)));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Kế hoạch'));
    await tester.pumpAndSettle();
    expect(find.textContaining('07:00 – 13:00'), findsOneWidget);
    await tester.tap(find.text('Lịch tuần'));
    await tester.pumpAndSettle();
    expect(
      shopTime(
        api.lastDomain![1][2],
      ).difference(shopTime(api.lastDomain![2][2])).inDays,
      7,
    );
    await tester.tap(find.text('Ca sáng'));
    await tester.pumpAndSettle();
    expect(find.text('Thu ngân A'), findsOneWidget);
    await tester.tap(find.text('Lưu'));
    await tester.pumpAndSettle();
    expect(api.saved!['revision'], 'v1');
    expect(api.saved!['employee_id'], 2);
    expect(api.saved!['pay_rate'], 30000);
    await tester.tap(find.text('Bảng công tháng'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Tính phiếu chờ duyệt'));
    await tester.pumpAndSettle();
    expect(find.textContaining('P001'), findsOneWidget);
    api.manager = false;
    await tester.tap(find.byTooltip('Tải lại'));
    await tester.pumpAndSettle();
    expect(find.text('Lịch hẹn'), findsNothing);
    expect(find.text('Mới'), findsNothing);
    await tester.tap(find.text('Bảng công tháng'));
    await tester.pumpAndSettle();
    expect(find.text('Tháng thử'), findsOneWidget);
    expect(find.text('Tính phiếu chờ duyệt'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });
}
