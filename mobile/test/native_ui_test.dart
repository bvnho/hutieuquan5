import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hutieu_mobile/app/open_order.dart';
import 'package:hutieu_mobile/app/shell.dart';
import 'package:hutieu_mobile/generic/module.dart';
import 'package:hutieu_mobile/generic/ui_api.dart';
import 'package:hutieu_mobile/odoo.dart';

/// Giả lập API hutieu.mobile.ui (menu → hành động → danh sách → biểu mẫu).
class FakeUi extends Odoo {
  final calls = <String>[];
  RowData? saved;
  final passwordChange = Completer<bool>();
  FakeUi() : super(Uri.parse('http://localhost:8069'));

  @override
  Future<dynamic> rpc(String path, RowData params) async {
    final method = '${params['method']}'.replaceFirst('mobile_', '');
    final kw = Map<String, dynamic>.from(params['kwargs'] as Map);
    calls.add(method);
    switch (method) {
      case 'change_password':
        return passwordChange.future;
      case 'action':
        return {
          'type': 'window',
          'name': 'Nồi nước lèo',
          'model': 'hutieu.broth.batch',
          'views': [
            [false, 'list'],
            [false, 'form'],
          ],
          'domain': [],
          'context': {'search_default_today': 1},
          'help': '',
        };
      case 'view':
        return {
          'type': 'list',
          'model': 'hutieu.broth.batch',
          'columns': [
            {'name': 'name', 'string': 'Mã', 'type': 'char'},
            {'name': 'qty_cooked', 'string': 'Số lít', 'type': 'float'},
            {'name': 'state', 'string': 'Trạng thái', 'type': 'selection'},
          ],
          'filters': [
            {'name': 'today', 'string': 'Hôm nay', 'domain': "[('date','=',today)]"},
          ],
          'can_create': true,
        };
      case 'list':
        expect(kw['filter_groups'], [
          ["[('date','=',today)]"],
        ]);
        return {
          'rows': [
            {
              'id': 7,
              'name': 'NL/0007',
              'title_col': false,
              'values': {'name': 'NL/0007', 'qty_cooked': 48.5, 'state': 'Đã nấu xong'},
            },
          ],
          'total': 1,
          'offset': 0,
        };
      case 'read':
        return {
          'id': 7,
          'name': 'NL/0007',
          'can_write': true,
          'can_unlink': false,
          'values': {
            'name': {'raw': 'NL/0007', 'display': 'NL/0007'},
            'qty_planned': {'raw': 50, 'display': 50},
          },
          'mods': {
            'qty_planned': {'invisible': false, 'readonly': false, 'required': false},
            'btn1': {'invisible': false},
          },
          'view': {
            'form': {
              'title': [
                {'name': 'name', 'string': 'Mã', 'type': 'char'},
              ],
              'statusbar': false,
              'buttons': [
                {'key': 'btn1', 'name': 'action_done', 'type': 'object', 'string': 'Hoàn tất nấu', 'primary': true, 'confirm': '', 'context': ''},
              ],
              'footer': [],
              'sections': [
                {
                  'label': 'Số lít',
                  'items': [
                    {'name': 'qty_planned', 'string': 'Số lít dự kiến', 'type': 'float'},
                  ],
                },
              ],
              'pages': [],
            },
          },
        };
      case 'save':
        saved = Map<String, dynamic>.from(kw['vals'] as Map);
        return rpc(path, {...params, 'method': 'mobile_read'});
    }
    throw 'không giả lập $method';
  }
}

void main() {
  testWidgets('Đổi mật khẩu chờ Odoo xác nhận rồi mới đóng hộp thoại', (
    tester,
  ) async {
    final api = FakeUi();
    var signedOut = false;
    await tester.pumpWidget(MaterialApp(
      home: MePage(api: api, me: const {}, onLogout: () => signedOut = true),
    ));
    await tester.tap(find.text('Đổi mật khẩu'));
    await tester.pumpAndSettle();
    final fields = find.byType(TextField);
    await tester.enterText(fields.at(0), 'test-current');
    await tester.enterText(fields.at(1), 'test-replacement');
    await tester.enterText(fields.at(2), 'test-mismatch');
    await tester.tap(find.text('Đổi'));
    await tester.pump();
    expect(api.calls, isNot(contains('change_password')));

    await tester.enterText(fields.at(2), 'test-replacement');
    await tester.tap(find.text('Đổi'));
    await tester.pumpAndSettle();
    expect(find.text('Đang đổi…'), findsOneWidget);
    expect(signedOut, isFalse);

    api.passwordChange.complete(true);
    await tester.pumpAndSettle();
    expect(api.calls.where((call) => call == 'change_password'), hasLength(1));
    expect(find.byType(AlertDialog), findsNothing);
    expect(tester.takeException(), isNull);
    expect(signedOut, isTrue);
  });

  test('Định dạng số và giá trị', () {
    expect(fmtNum(1384000), '1.384.000');
    expect(fmtNum(2.45), '2,45');
    expect(showValue(false, 'char'), '—');
    expect(showValue(true, 'boolean'), 'Có');
    expect(showValue({'id': 1, 'name': 'Chi nhánh Quận 5'}), 'Chi nhánh Quận 5');
  });

  test('Tô hủ tiếu có topping: tiền và dữ liệu gửi Odoo', () {
    final line = CartLine(
      {'id': 1, 'name': 'Hủ tiếu đặc biệt', 'price': 70000},
      qty: 2,
      note: 'ít hành',
      toppings: [
        {'id': 9, 'name': 'Thêm tôm', 'price': 15000, 'qty': 1},
      ],
    );
    expect(line.total, 170000);
    final topping = (line.toJson()['toppings'] as List).single as Map;
    expect(topping.remove('uuid'), line.toppings.single['uuid']);
    expect([topping], [
      {'id': 9, 'qty': 2, 'price': 15000},
    ]);
  });

  testWidgets('Module: thanh dưới theo menu, danh sách, sửa bản ghi', (tester) async {
    final api = FakeUi();
    final app = {
      'id': 1,
      'name': 'Quán hủ tiếu',
      'children': [
        {'id': 2, 'name': 'Nồi nước lèo', 'action': 5, 'children': []},
        {'id': 3, 'name': 'Báo cáo', 'action': false, 'children': [
          {'id': 4, 'name': 'Doanh số', 'action': 6, 'children': []},
        ]},
      ],
    };
    await tester.pumpWidget(MaterialApp(home: ModulePage(api: api, app: app)));
    await tester.pumpAndSettle();
    // Thanh dưới là các mục menu của module.
    expect(find.widgetWithText(NavigationBar, 'Báo cáo'), findsOneWidget);
    // Bộ lọc mặc định từ search_default_* được bật, có dòng dữ liệu.
    expect(find.text('NL/0007'), findsOneWidget);
    expect(find.textContaining('Số lít: 48,5'), findsOneWidget);

    await tester.tap(find.text('NL/0007'));
    await tester.pumpAndSettle();
    expect(find.text('Hoàn tất nấu'), findsOneWidget);
    // Thanh dưới của module vẫn còn khi mở bản ghi.
    expect(find.byType(NavigationBar), findsOneWidget);

    await tester.tap(find.text('Sửa'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).last, '60');
    await tester.tap(find.text('Lưu'));
    await tester.pumpAndSettle();
    expect(api.saved, {'qty_planned': 60});
  });
}
