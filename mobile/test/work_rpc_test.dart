import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:hutieu_mobile/odoo.dart';
import 'package:hutieu_mobile/work.dart';

void main() {
  final db = Platform.environment['TEST_OPS_DISPOSABLE_DB'];
  test(
    'Odoo web_save ↔ mobile, concurrency, overlapping slots, staff access',
    () async {
      if (db == null || !RegExp(r'^hutieu_ops_test_[a-z0-9_]+$').hasMatch(db)) {
        fail('Expected disposable database');
      }
      final uri = Uri.parse('http://127.0.0.1:18069');
      final web = Odoo(uri), mobile = Odoo(uri), kitchen = Odoo(uri);
      try {
        await web.login(
          db,
          'admin',
          Platform.environment['TEST_ODOO_PASSWORD']!,
        );
        await mobile.login(
          db,
          'quanly',
          Platform.environment['TEST_STAFF_PASSWORD']!,
        );
        await kitchen.login(
          db,
          'bep',
          Platform.environment['TEST_STAFF_PASSWORD']!,
        );
        final options = await mobile.work('ticket', 'mobile_options');
        expect(options['plan'], true);
        final staff = await kitchen.work('ticket', 'mobile_options');
        expect(staff['booking'], false);
        expect(staff['plan'], false);
        final emp = options['employees'].firstWhere(
          (e) => e['name'] == 'Lê Văn Hùng',
        )['id'];
        final table = options['tables'].first['id'];
        final date = DateTime.utc(2034, 1, 1).add(
          Duration(minutes: DateTime.now().millisecondsSinceEpoch % 500000),
        );
        for (final model in ['ticket', 'shift', 'appointment']) {
          final vals = {
            'name': 'Kiểm thử $model',
            'employee_id': emp,
            if (model != 'ticket') ...{
              'start_at': serverTime(date),
              'end_at': serverTime(date.add(const Duration(hours: 1))),
            },
            if (model == 'appointment') 'table_id': table,
          };
          final created = await web.work(
            model,
            'web_save',
            [[], vals],
            {
              'specification': {'revision': {}, 'name': {}, 'state': {}},
            },
          );
          final id = created.first['id'];
          final rev = created.first['revision'];
          final data = await mobile.work(
            model,
            'search_read',
            [
              [
                ['id', '=', id],
              ],
            ],
            {
              'fields': ['name', 'revision', 'employee_id'],
            },
          );
          expect(data.first['revision'], rev);
          await mobile.work(model, 'write', [
            [id],
            {'notes': 'Đã đồng bộ', 'revision': rev},
          ]);
          final current = await web.work(
            model,
            'web_read',
            [
              [id],
            ],
            {
              'specification': {'notes': {}, 'revision': {}},
            },
          );
          expect(current.first['notes'], 'Đã đồng bộ');
          await expectLater(
            web.work(
              model,
              'web_save',
              [
                [id],
                {'notes': 'stale', 'revision': rev},
              ],
              {'specification': {}},
            ),
            throwsA(contains('thiết bị khác')),
          );
          if (model != 'ticket') {
            await expectLater(
              mobile.work(model, 'create', [vals]),
              throwsA(contains('đã')),
            );
          }
          if (model == 'shift') {
            expect(
              await kitchen.work('shift', 'search_count', [
                [
                  ['id', '=', id],
                ],
              ]),
              1,
            );
            await expectLater(
              kitchen.work('shift', 'write', [
                [id],
                {'name': 'x'},
              ]),
              throwsA(isA<String>()),
            );
          }
          if (model == 'appointment') {
            await expectLater(
              kitchen.work(model, 'search_count', [[]]),
              throwsA(isA<String>()),
            );
          }
          if (model == 'ticket') {
            await kitchen.work(model, 'write', [
              [id],
              {'state': 'doing'},
            ]);
            await kitchen.work('ticket', 'create', [
              {'name': 'Hỗ trợ'},
            ]);
          }
          await mobile.work(model, 'write', [
            [id],
            {'state': 'cancel'},
          ]);
          if (model != 'ticket') await mobile.work(model, 'create', [vals]);
          final views = await web.work(model, 'get_views', [
            [
              [false, 'form'],
              [false, 'list'],
              [false, model == 'ticket' ? 'kanban' : 'calendar'],
              [false, 'search'],
            ],
          ]);
          expect(views['views']['form']['arch'], contains('hutieu_form'));
        }
      } finally {
        await web.close();
        await mobile.close();
        await kitchen.close();
      }
    },
    skip: db == null,
  );
}
