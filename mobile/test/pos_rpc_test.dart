import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hutieu_mobile/odoo.dart';
import 'package:hutieu_mobile/sale.dart';

// Opt in only on the disposable server. This test commits a sale.
void main() {
  final db = Platform.environment['TEST_POS_DISPOSABLE_DB'];
  test(
    'POS RPC creates one paid order, payment and picking on duplicate delivery',
    () async {
      if (db == null ||
          !RegExp(r'^hutieu_mobile_test_[a-z0-9_]+$').hasMatch(db)) {
        fail('Expected a disposable test database');
      }
      final client = Odoo(Uri.parse('http://127.0.0.1:18069'));
      try {
        await client.login(
          db,
          'admin',
          Platform.environment['TEST_ODOO_PASSWORD']!,
        );
        final counter = (await client.pos('counters') as List).first as RowData;
        if (counter['state'] == 'opening_control') {
          await client.pos('open', {'session_id': counter['id'], 'cash': 0});
        }
        final cart = Basket();
        for (final type in ['dish', 'drink', 'topping']) {
          cart.change(
            counter['products'].firstWhere((p) => p['category'] == type),
            1,
          );
        }
        final data = cart.freeze(
          counter,
          counter['methods'].firstWhere((m) => m['cash'] == true),
          cart.total + 5000,
        );
        final result = await client.pos('pay', data);
        expect(result['total'], cart.total);
        expect(result['change'], 5000);
        expect(result['pickings'], isNotEmpty);
        expect(await client.pos('pay', data), result);
        expect(
          await client.rpc('dataset/call_kw', {
            'model': 'pos.order',
            'method': 'search_count',
            'args': [
              [
                ['uuid', '=', data['token']],
                ['state', '=', 'paid'],
              ],
            ],
            'kwargs': {},
          }),
          1,
        );
      } finally {
        await client.close();
      }
    },
    skip: db == null,
  );
}
