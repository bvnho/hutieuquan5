import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hutieu_mobile/work.dart';
import 'package:hutieu_mobile/odoo.dart';

class WorkFake extends Odoo {
  WorkFake() : super(Uri.parse('https://example.invalid'));
  List? lastDomain;
  RowData? saved;
  bool manager = true;
  bool published = false;
  int preparedSlips = 0;
  RowData? shiftContext;

  @override
  Future<dynamic> rpc(String path, RowData params) async {
    final kwargs = params['kwargs'] as RowData;
    expect(kwargs['model'], 'hutieu.shift');
    expect(kwargs['context']['allowed_company_ids'], [1, 3]);
    if (params['method'] == 'mobile_button') {
      expect(kwargs['name'], 'action_publish');
      published = true;
      return {'type': 'done'};
    }
    if (params['method'] == 'mobile_save') saved = kwargs['vals'] as RowData;
    return {
      'id': 2,
      'can_write': manager,
      'view': {
        'form': {
          'sections': [
            {
              'items': [
                {'name': 'name', 'type': 'char', 'string': 'Tên ca'},
                {
                  'name': 'employee_id',
                  'type': 'many2one',
                  'string': 'Nhân viên',
                },
              ],
            },
          ],
          'buttons': [
            if (!published && manager)
              {
                'name': 'action_publish',
                'key': 'action_publish',
                'type': 'object',
                'string': 'Công bố lịch',
                'confirm': '',
              },
          ],
        },
      },
      'values': {
        'name': {'raw': saved?['name'] ?? 'Ca sáng'},
        'employee_id': {'raw': 2, 'name': 'Thu ngân A'},
        'revision': {'raw': 'v1'},
      },
    };
  }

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
              'states': {'new': 'Nháp', 'ready': 'Đã công bố'},
              'fields': ['name'],
            },
        },
        'colors': {
          'new': ['#ffedc2', '#754800'],
          'ready': ['#d9ebff', '#144b87'],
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
        'planning_companies': [
          {'id': 1, 'name': 'Quận 5'},
          {'id': 3, 'name': 'Quận thử'},
        ],
        'employees': [
          {'id': 2, 'name': 'Thu ngân A'},
        ],
        'tables': [],
      };
    }
    if (method == 'search_read') {
      lastDomain = args.first;
      if (model == 'shift') shiftContext = kwargs['context'] as RowData;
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
            'state': published ? 'ready' : 'new',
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
      preparedSlips++;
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
  testWidgets('Planning uses the module header on iOS', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(platform: TargetPlatform.iOS),
        home: Scaffold(
          appBar: AppBar(title: const Text('Lịch ca')),
          body: WorkPage(
            api: WorkFake(),
            only: 'shift',
            showWeek: true,
            embedded: true,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(AppBar), findsOneWidget);
    expect(find.byTooltip('Lịch ngày'), findsOneWidget);
    expect(find.textContaining('07:00 – 13:00'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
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
      shopTime(api.lastDomain!.firstWhere((term) => term[0] == 'start_at')[2])
          .difference(
            shopTime(
              api.lastDomain!.firstWhere((term) => term[0] == 'end_at')[2],
            ),
          )
          .inDays,
      7,
    );
    expect(api.shiftContext!['allowed_company_ids'], [1, 3]);
    await tester.tap(find.text('Tất cả chi nhánh'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Quận thử').last);
    await tester.pumpAndSettle();
    expect(api.lastDomain!.firstWhere((term) => term[0] == 'company_id'), [
      'company_id',
      '=',
      3,
    ]);
    await tester.tap(find.text('Ca sáng'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sửa'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).first, 'Ca sáng mới');
    await tester.tap(find.text('Lưu'));
    await tester.pumpAndSettle();
    expect(api.saved!['revision'], 'v1');
    expect(api.saved!['name'], 'Ca sáng mới');
    await tester.tap(find.text('Công bố lịch'));
    await tester.pumpAndSettle();
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('Đã công bố'), findsOneWidget);
    await tester.tap(find.text('Bảng công tháng'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Tính phiếu chờ duyệt'));
    await tester.pumpAndSettle();
    expect(api.preparedSlips, 1);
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
