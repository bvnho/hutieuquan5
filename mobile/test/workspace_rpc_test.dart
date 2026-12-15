import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hutieu_mobile/odoo.dart';

void main() {
  final db = Platform.environment['TEST_WORKSPACE_DISPOSABLE_DB'];
  test(
    'Flutter reads staff workspaces and saves to the shared Odoo models',
    () async {
      if (db == null ||
          !RegExp(r'^hutieu_workspace_test_[a-z0-9_]+$').hasMatch(db)) {
        fail('Requires a disposable workspace database.');
      }
      final port = int.parse(
        Platform.environment['TEST_WORKSPACE_PORT'] ?? '18071',
      );
      final odoo = Odoo(Uri(scheme: 'http', host: '127.0.0.1', port: port));
      try {
        await odoo.login(
          db,
          'bep',
          Platform.environment['TEST_STAFF_PASSWORD']!,
        );
        final options =
            await odoo.work('document', 'workspace_options') as List;
        expect(options.map((option) => option['key']), [
          'document',
          'article',
          'appraisal',
          'referral',
          'quality',
          'floor.job',
          'field.job',
        ]);
        final knowledge = await odoo.work('article', 'page_data') as RowData;
        expect(knowledge['create'], false);
        final rows = knowledge['rows'] as List;
        expect(rows, isNotEmpty);
        final article = await odoo.work('article', 'item_data', [
          [rows.first['id']],
        ]);
        expect(article['state'], 'Đã công bố');
        final title =
            'Kiểm tra từ Flutter ${DateTime.now().millisecondsSinceEpoch}';
        final id =
            await odoo.work('quality', 'save_item', [
                  false,
                  false,
                  {
                    'name': title,
                    'category': 'kitchen',
                    'day': '2026-12-15',
                    'criteria': 'Kiểm tra vệ sinh trước khi mở ca',
                  },
                ])
                as int;
        final item = await odoo.work('quality', 'item_data', [
          [id],
        ]);
        await odoo.work('quality', 'apply_action', [
          [id],
          'pass',
          item['revision'],
        ]);
        final list = await odoo.work('quality', 'page_data', [title]);
        expect(
          list['rows'],
          contains(equals({'id': id, 'name': title, 'state': 'Đạt'})),
        );
      } finally {
        await odoo.close();
      }
    },
    skip: db == null,
  );
}
