import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hutieu_mobile/generic/records.dart';
import 'package:hutieu_mobile/odoo.dart';

/// Kanban theo giai đoạn trên web -> hàng nút giai đoạn có số phiếu trên app.
class FakeTickets extends Odoo {
  final sent = <Object?>[];
  FakeTickets() : super(Uri.parse('http://localhost:8069'));

  @override
  Future<dynamic> rpc(String path, RowData params) async {
    final method = '${params['method']}'.replaceFirst('mobile_', '');
    final kw = Map<String, dynamic>.from(params['kwargs'] as Map);
    if (method == 'view') {
      expect(kw['has_kanban'], true);
      return {
        'type': 'list',
        'model': 'hutieu.ticket',
        'columns': [
          {'name': 'name', 'string': 'Tiêu đề', 'type': 'char'},
        ],
        'filters': [],
        'group_by': {'name': 'stage_id', 'string': 'Giai đoạn'},
        'can_create': true,
      };
    }
    sent.add(kw['group_value']);
    final all = kw['group_value'] == '__all__';
    return {
      'rows': [
        {'id': 1, 'name': 'Máy in POS kẹt giấy', 'values': {}, 'group_label': 'Mới', 'title_col': false},
        if (all) {'id': 2, 'name': 'Khách phàn nàn món', 'values': {}, 'group_label': 'Đang xử lý', 'title_col': false},
      ],
      'total': all ? 2 : 1,
      'groups': [
        {'value': 1, 'label': 'Mới', 'count': 1},
        {'value': 2, 'label': 'Đang xử lý', 'count': 1},
        {'value': 3, 'label': 'Đã giải quyết', 'count': 0},
      ],
    };
  }
}

void main() {
  testWidgets('Hàng nút giai đoạn lọc phiếu như cột kanban', (tester) async {
    final api = FakeTickets();
    await tester.pumpWidget(MaterialApp(
      home: RecordList(
        api: api,
        title: 'Tất cả phiếu',
        action: {
          'type': 'window',
          'model': 'hutieu.ticket',
          'views': [
            [false, 'kanban'],
            [false, 'list'],
            [false, 'form'],
          ],
          'domain': [],
          'context': {},
        },
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Tất cả · 2'), findsOneWidget);
    expect(find.text('Đã giải quyết · 0'), findsOneWidget);
    expect(find.text('Khách phàn nàn món'), findsOneWidget);
    // Giai đoạn hiện thành nhãn trên thẻ phiếu.
    expect(find.text('Đang xử lý'), findsOneWidget);

    await tester.tap(find.text('Mới · 1'));
    await tester.pumpAndSettle();
    expect(api.sent.last, 1);
    expect(find.text('Khách phàn nàn món'), findsNothing);
    expect(find.text('Máy in POS kẹt giấy'), findsOneWidget);
  });
}
