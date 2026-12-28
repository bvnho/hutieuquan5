import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hutieu_mobile/generic/form.dart';
import 'package:hutieu_mobile/generic/module.dart';
import 'package:hutieu_mobile/generic/records.dart';
import 'package:hutieu_mobile/generic/ui_api.dart';
import 'package:hutieu_mobile/odoo.dart';
import 'package:hutieu_mobile/ui/ios.dart';
import 'package:hutieu_mobile/work.dart' show shopNow;

import 'fonts.dart';

String iso(DateTime d) => d.toIso8601String().substring(0, 10);

class _Api extends Odoo {
  _Api() : super(Uri.https('odoo.example'));
  final calls = <(String, RowData)>[];
  List<RowData> events = [];

  RowData item(String name, String label, String type, [RowData more = const {}]) =>
      {'name': name, 'string': label, 'type': type, ...more};

  @override
  Future<dynamic> rpc(String path, RowData params) async {
    final kwargs = asMap(params['kwargs']);
    calls.add(('${params['method']}', kwargs));
    return switch (params['method']) {
      'mobile_view' => {
        'columns': [item('start', 'Bắt đầu', 'datetime')],
        'filters': [
          {'name': 'mine', 'string': 'Của tôi', 'domain': "[('x','=',1)]", 'group': 0},
        ],
        'can_create': true,
      },
      'mobile_list' => {
        'rows': [
          {'id': 5, 'name': 'Dòng trong danh sách', 'values': {}},
        ],
        'total': 1,
      },
      'mobile_calendar' => {
        'events': events,
        'more': false,
        'date_only': false,
        'start_field': 'start',
        'stop_field': 'stop',
        'can_create': true,
      },
      'mobile_read' => {
        'id': kwargs['res_id'],
        'name': 'Nước sâm',
        'can_write': true,
        'mods': {},
        'values': {
          'favorite': {'raw': false, 'display': false},
          'image': {'raw': false, 'display': false},
          'ref': {'raw': false, 'display': false},
          'price': {'raw': 10000, 'display': '10.000 ₫'},
          'barcode': {'raw': false, 'display': false},
        },
        'view': {
          'form': {
            'title': [],
            'sections': [
              {
                'items': [
                  item('favorite', 'Yêu thích', 'boolean'),
                  item('image', 'Hình ảnh', 'binary'),
                  item('ref', 'Mã nội bộ', 'char'),
                ],
              },
            ],
            'pages': [
              {
                'key': 'p1',
                'label': 'Thông tin chung',
                'sections': [
                  {
                    'items': [item('price', 'Giá bán', 'monetary')],
                  },
                ],
              },
              {
                'key': 'p2',
                'label': 'Tồn kho',
                'sections': [
                  {
                    'items': [item('barcode', 'Mã vạch', 'char')],
                  },
                ],
              },
            ],
          },
        },
      },
      _ => throw UnsupportedError('${params['method']}'),
    };
  }
}

const action = {
  'type': 'window',
  'name': 'Lịch',
  'model': 'calendar.event',
  'views': [
    [7, 'calendar'],
    [false, 'list'],
    [false, 'form'],
  ],
  'context': {'search_default_mine': 1},
};

void main() {
  setUpAll(loadAppFonts);
  void phone(WidgetTester tester, [Size size = const Size(360, 760)]) {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    addTearDown(tester.view.reset);
  }

  Future<void> show(WidgetTester tester, Widget page) async {
    await tester.pumpWidget(MaterialApp(theme: buildAppTheme(), home: page));
    await tester.pumpAndSettle();
  }

  group('Lịch', () {
    final today = DateUtils.dateOnly(shopNow());
    final month = DateTime(today.year, today.month);
    // ngày trong tháng này, khác hôm nay
    final other = today.day == 15 ? DateTime(today.year, today.month, 16) : DateTime(today.year, today.month, 15);

    testWidgets('Mở ra lịch tháng, bấm ngày thì thấy việc của ngày đó', (tester) async {
      phone(tester);
      final api = _Api()
        ..events = [
          {'id': 1, 'name': 'Giao bánh', 'first': iso(today), 'last': iso(today), 'time': '08:00 – 09:00'},
          {'id': 2, 'name': 'Họp quán', 'first': iso(other), 'last': iso(other), 'time': '14:00 – 15:00'},
        ];
      await show(tester, ActionView(api: api, action: action));
      expect(find.text('Tháng ${month.month}, ${month.year}'), findsOneWidget);
      expect(find.text('Giao bánh'), findsOneWidget);
      expect(find.text('Họp quán'), findsNothing);
      await tester.tap(find.byKey(ValueKey('day-${iso(other)}')));
      await tester.pumpAndSettle();
      expect(find.text('Họp quán'), findsOneWidget);
      expect(find.text('14:00 – 15:00'), findsOneWidget);
      expect(find.text('Giao bánh'), findsNothing);
      // hỏi đúng khoảng ngày đang hiện và đúng bộ lọc bật sẵn như web
      final asked = api.calls.firstWhere((c) => c.$1 == 'mobile_calendar').$2;
      expect(DateTime.parse('${asked['start']}').weekday, DateTime.monday);
      expect(DateTime.parse('${asked['start']}').isAfter(month), isFalse);
      expect(asked['view_id'], 7);
      expect(asked['filter_groups'], [
        ["[('x','=',1)]"],
      ]);
    });

    testWidgets('Sang tháng sau, về Hôm nay', (tester) async {
      phone(tester);
      await show(tester, ActionView(api: _Api(), action: action));
      final next = DateTime(month.year, month.month + 1);
      await tester.tap(find.byTooltip('Tháng sau'));
      await tester.pumpAndSettle();
      expect(find.text('Tháng ${next.month}, ${next.year}'), findsOneWidget);
      await tester.tap(find.text('Hôm nay'));
      await tester.pumpAndSettle();
      expect(find.text('Tháng ${month.month}, ${month.year}'), findsOneWidget);
    });

    testWidgets('Xem theo tuần chỉ còn bảy ngày', (tester) async {
      phone(tester);
      await show(tester, ActionView(api: _Api(), action: action));
      Finder days() => find.byWidgetPredicate(
        (w) => w.key is ValueKey<String> && (w.key as ValueKey<String>).value.startsWith('day-'),
      );
      expect(days().evaluate().length, greaterThanOrEqualTo(28));
      await tester.tap(find.text('Tuần'));
      await tester.pumpAndSettle();
      expect(days(), findsNWidgets(7));
      expect(find.byKey(ValueKey('day-${iso(today)}')), findsOneWidget);
    });

    testWidgets('Việc kéo dài nhiều ngày hiện ở mọi ngày', (tester) async {
      phone(tester);
      final from = DateTime(month.year, month.month, 10), to = DateTime(month.year, month.month, 12);
      final api = _Api()
        ..events = [
          {'id': 1, 'name': 'Nghỉ lễ', 'first': iso(from), 'last': iso(to), 'time': 'Cả ngày'},
        ];
      await show(tester, ActionView(api: api, action: action));
      for (final (day, seen) in [(9, false), (10, true), (11, true), (12, true), (13, false)]) {
        await tester.tap(find.byKey(ValueKey('day-${iso(DateTime(month.year, month.month, day))}')));
        await tester.pumpAndSettle();
        expect(find.text('Nghỉ lễ'), seen ? findsOneWidget : findsNothing, reason: 'ngày $day');
      }
    });

    testWidgets('Nút thêm điền sẵn ngày đang chọn', (tester) async {
      phone(tester);
      final api = _Api();
      await show(tester, ActionView(api: api, action: action));
      await tester.tap(find.byKey(ValueKey('day-${iso(other)}')));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(FloatingActionButton));
      await tester.pumpAndSettle();
      final ctx = asMap(api.calls.lastWhere((c) => c.$1 == 'mobile_read').$2['context']);
      expect(ctx['default_start'], '${iso(other)} 02:00:00'); // 9 giờ sáng ở quán
      expect(ctx['default_stop'], '${iso(other)} 03:00:00');
    });

    testWidgets('Vẫn xem được dạng danh sách', (tester) async {
      phone(tester);
      await show(tester, ActionView(api: _Api(), action: action));
      expect(find.text('Dòng trong danh sách'), findsNothing);
      await tester.tap(find.byTooltip('Xem danh sách'));
      await tester.pumpAndSettle();
      expect(find.text('Dòng trong danh sách'), findsOneWidget);
    });

    testWidgets('Chữ to gấp đôi, máy hẹp vẫn không tràn', (tester) async {
      phone(tester, const Size(320, 600));
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await show(tester, ActionView(api: _Api(), action: action));
      expect(tester.takeException(), isNull);
    });
  });

  group('Biểu mẫu', () {
    testWidgets('Thấy giá ngay; ô trống được gom lại', (tester) async {
      phone(tester);
      await show(tester, RecordForm(api: _Api(), model: 'product.template', resId: 1));
      expect(find.text('10.000 ₫'), findsOneWidget);
      expect(find.text('Yêu thích'), findsNothing);
      expect(find.text('Hình ảnh'), findsNothing);
      expect(find.text('Mã vạch'), findsNothing);
      await tester.tap(find.text('Hiện 4 ô trống'));
      await tester.pumpAndSettle();
      expect(find.text('Yêu thích'), findsOneWidget);
      expect(find.text('Mã nội bộ'), findsOneWidget);
    });

    testWidgets('Bấm Sửa thì mọi ô đều hiện để nhập', (tester) async {
      phone(tester);
      await show(tester, RecordForm(api: _Api(), model: 'product.template', resId: 1));
      await tester.tap(find.text('Sửa'));
      await tester.pumpAndSettle();
      expect(find.text('Yêu thích'), findsOneWidget);
      expect(find.text('Mã nội bộ'), findsOneWidget);
      expect(find.textContaining('ô trống'), findsNothing);
    });
  });

  testWidgets('Thanh dưới của module: tên dài xuống hai dòng, không bị cắt', (tester) async {
    phone(tester);
    const names = ['Báo cáo tổng quan', 'Không gian nội bộ', 'Nhà cung cấp', 'Doanh số', 'Lịch'];
    await show(
      tester,
      ModulePage(
        api: _Api(),
        app: {
          'id': 1,
          'name': 'Kế toán',
          'children': [
            for (final n in names) {'id': n.hashCode, 'name': n, 'children': []},
          ],
        },
      ),
    );
    final bar = find.byType(NavigationBar);
    for (final n in names) {
      final label = find.descendant(of: bar, matching: find.text(n));
      expect(label, findsOneWidget, reason: n);
      final paragraph = tester.renderObject(
        find.descendant(of: label, matching: find.byType(RichText)),
      );
      expect((paragraph as dynamic).didExceedMaxLines, isFalse, reason: n);
      expect(tester.getRect(label).bottom, lessThanOrEqualTo(tester.getRect(bar).bottom), reason: n);
    }
    expect(tester.takeException(), isNull);
  });

  test('Mỗi mục có biểu tượng đúng nghĩa', () {
    expect(menuIcon('Doanh số'), isNot(menuIcon('Mục lạ')));
    expect(menuIcon('Mở máy chấm công'), isNot(menuIcon('Chấm công')));
  });
}
