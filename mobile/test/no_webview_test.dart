import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hutieu_mobile/app/pdf_view.dart';
import 'package:hutieu_mobile/generic/records.dart';
import 'package:hutieu_mobile/odoo.dart';

/// Chủ dự án không cho dùng WebView: mọi kiểu hành động phải ra màn hình app.
class FakeAny extends Odoo {
  FakeAny() : super(Uri.parse('http://localhost:8069'));
  @override
  Future<dynamic> rpc(String path, RowData params) async {
    final method = '${params['method']}'.replaceFirst('mobile_', '');
    if (method == 'view') {
      return {
        'type': 'list',
        'model': 'project.task',
        'columns': [
          {'name': 'name', 'string': 'Tên', 'type': 'char'},
        ],
        'filters': [],
        'group_by': false,
        'can_create': false,
      };
    }
    return {
      'rows': [
        {'id': 1, 'name': 'Việc trên gantt', 'values': {}, 'title_col': false},
      ],
      'total': 1,
      'groups': [],
    };
  }
}

void main() {
  test('Không còn WebView trong app và cấu hình', () {
    final files = [
      File('pubspec.yaml'),
      ...Directory('lib').listSync(recursive: true).whereType<File>(),
    ];
    for (final f in files) {
      expect(
        f.readAsStringSync().toLowerCase().contains('inappwebview'),
        isFalse,
        reason: f.path,
      );
    }
  });

  testWidgets('Kiểu xem chỉ có trên web (gantt) -> danh sách native', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: ActionView(
        api: FakeAny(),
        title: 'Kế hoạch dự án',
        action: const {
          'type': 'window',
          'name': 'Kế hoạch dự án',
          'model': 'project.task',
          'views': [
            [false, 'gantt'],
          ],
          'domain': [],
          'context': {},
        },
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Việc trên gantt'), findsOneWidget);
    expect(find.textContaining('Mở trong Odoo'), findsNothing);
  });

  test('Liên kết nội bộ Odoo -> PDF hoặc hành động trong app', () {
    final api = Odoo(Uri.parse('http://localhost:8069'));
    expect(odooLink(api, '/report/pdf/account.report_invoice/7')?.pdf, '/report/pdf/account.report_invoice/7');
    expect(odooLink(api, '/odoo/action-42/5')?.action, 42);
    expect(odooLink(api, 'https://apps.odoo.com/apps'), isNull);
  });

  testWidgets('Mẫu in -> xem PDF trong app', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: ActionView(
        api: FakeAny(),
        title: 'Hóa đơn',
        action: const {
          'type': 'report',
          'name': 'Hóa đơn',
          'report_name': 'account.report_invoice',
          'ids': [7],
        },
      ),
    ));
    await tester.pump();
    expect(find.byType(PdfViewPage), findsOneWidget);
  });
}
