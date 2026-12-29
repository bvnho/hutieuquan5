import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hutieu_mobile/app/open_order.dart';
import 'package:hutieu_mobile/generic/ui_api.dart';
import 'package:hutieu_mobile/odoo.dart';
import 'package:hutieu_mobile/sale.dart';

// Chỉ chạy khi có máy chủ thử: hai điện thoại thật sự nói chuyện với Odoo.
void main() {
  final base = Platform.environment['TEST_DON_URL'];
  test('Hai điện thoại dùng chung đơn qua Odoo thật', () async {
    Future<Odoo> login() async {
      final api = Odoo(Uri.parse(base!));
      await api.login(Platform.environment['TEST_DON_DB']!, 'thudon', Platform.environment['TEST_DON_PASSWORD']!);
      return api;
    }

    final a = await login(), b = await login();
    final counter = asMap((await a.pos('counters') as List).first);
    final session = counter['id'] as int;
    final table = asMap(asList(asMap((await a.pos('tables', {'session_id': session}) as List).first)['tables']).last);
    RowData dish(String c) => asList(counter['products']).firstWhere((p) => p['category'] == c);
    Future<void> save(Odoo api, OpenOrder o) async {
      final sent = o.changes();
      final r = asMap(await api.pos('save_order', {'session_id': session, 'uuid': o.uuid, 'table_id': o.tableId ?? false, 'changes': sent}));
      o.merge(asMap(r['order']), sent: sent);
    }

    final x = OpenOrder(sessionId: session, tableId: table['id'] as int)
      ..lines.add(CartLine(dish('dish'), qty: 2, note: 'Ít hành', toppings: [{...dish('topping'), 'qty': 1}]))
      ..guests = 3;
    await save(a, x);
    expect(x.dirty, isFalse);
    final y = OpenOrder(sessionId: session, tableId: table['id'] as int)..lines.add(CartLine(dish('drink')));
    await save(b, y);
    expect([y.uuid, y.lines.length, y.guests, y.dirty], [x.uuid, 2, 3, false]);
    await expectLater(
      a.pos('settle', {'session_id': session, 'uuid': x.uuid, 'table_id': x.tableId, 'changes': x.changes(), 'token': saleId(), 'total': x.total, 'method_id': asList(counter['methods']).first['id'], 'received': x.total}),
      throwsA(isA<SaleRejected>()),
    );
    final pay = {'session_id': session, 'uuid': y.uuid, 'table_id': y.tableId, 'changes': y.changes(), 'token': saleId(), 'total': y.total, 'method_id': asList(counter['methods']).firstWhere((m) => m['cash'] == true)['id'], 'received': y.total + 1000};
    final r = asMap(await b.pos('settle', pay));
    expect([r['total'], r['change']], [y.total, 1000]);
    expect(asMap(await b.pos('settle', pay))['id'], r['id']);
    expect(asList(await a.pos('open_orders', {'session_id': session})).any((o) => o['uuid'] == x.uuid), isFalse);
    x.lines.add(CartLine(dish('drink')));
    expect(await a.pos('save_order', {'session_id': session, 'uuid': x.uuid, 'table_id': x.tableId, 'changes': x.changes()}), {'closed': 'paid'});
    await a.close();
    await b.close();
  }, skip: base == null ? 'Cần TEST_DON_URL' : false);
}
