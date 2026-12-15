import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:hutieu_mobile/odoo.dart';

void main() {
  final db = Platform.environment['TEST_SHIFT_DISPOSABLE_DB'];
  test('Shift, attendance and payslip across web and Flutter', () async {
    if (db == null || !RegExp(r'^hutieu_shift_test_[a-z0-9_]+$').hasMatch(db)) {
      fail('Requires a disposable database.');
    }
    final server = Uri.parse('http://127.0.0.1:18069');
    final web = Odoo(server), manager = Odoo(server), employee = Odoo(server);
    try {
      await web.login(db, 'admin', Platform.environment['TEST_ODOO_PASSWORD']!);
      await manager.login(
        db,
        'quanly',
        Platform.environment['TEST_STAFF_PASSWORD']!,
      );
      await employee.login(
        db,
        'bep',
        Platform.environment['TEST_STAFF_PASSWORD']!,
      );
      final opts = await manager.work('ticket', 'mobile_options');
      expect(opts['pay_manager'], true);
      final identity = await employee.pos('attendance');
      expect(identity['shifts'], isA<List>());
      final emp = opts['employees'].firstWhere(
        (e) => e['name'] == identity['employee'],
      )['id'];
      final shifts = await web.work(
        'shift',
        'web_save',
        [
          [],
          {
            'name': 'Ca thử trên web',
            'employee_id': emp,
            'state': 'ready',
            'start_at': '2026-08-06 01:00:00',
            'end_at': '2026-08-06 05:00:00',
            'pay_mode': 'hourly',
            'pay_rate': 30000,
          },
        ],
        {
          'specification': {'id': {}, 'revision': {}},
        },
      );
      final ids = [shifts.first['id']];
      await web.rpc('dataset/call_kw', {
        'model': 'hr.attendance',
        'method': 'create',
        'args': [
          {
            'employee_id': emp,
            'check_in': '2026-08-06 01:30:00',
            'check_out': '2026-08-06 05:15:00',
          },
        ],
        'kwargs': {},
      });
      await manager.work('shift', 'write', [
        ids,
        {'state': 'done', 'revision': shifts.first['revision']},
      ]);
      final read = await employee.work('shift', 'read', [
        ids,
        opts['tabs']['shift']['fields'],
      ]);
      expect(read.first['shift_amount'], 105000);
      final data = await employee.work('shift', 'payroll_preview', [ids]);
      expect(data['ready'], true);
      final args = [ids, data['revision']];
      await expectLater(
        employee.work('shift', 'prepare_shift_slip', args),
        throwsA(isA<String>()),
      );
      final slip = await manager.work('shift', 'prepare_shift_slip', args);
      expect(slip['amount'], 105000);
      expect(slip['state'], 'verify');
      expect(await manager.work('shift', 'prepare_shift_slip', args), slip);
      final payslips = await web.rpc('dataset/call_kw', {
        'model': 'hr.payslip',
        'method': 'search_read',
        'args': [
          [
            ['number', '=', slip['number']],
          ],
        ],
        'kwargs': {
          'fields': ['shift_basic', 'move_id', 'state', 'shift_report'],
        },
      });
      expect(payslips.length, 1);
      expect(payslips.first['move_id'], false);
      expect(payslips.first['shift_report'], contains('08:30–12:00'));
    } finally {
      await web.close();
      await manager.close();
      await employee.close();
    }
  }, skip: db == null);
}
