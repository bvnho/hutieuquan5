import 'package:flutter_test/flutter_test.dart';
import 'package:hutieu_mobile/app/open_order.dart';
import 'package:hutieu_mobile/odoo.dart';

import 'pos_server.dart';

/// Hai máy cùng giữ một đơn, lưu qua cùng một Odoo.
void main() {
  late PosServer server;
  setUp(() => server = PosServer(products: const [dish, tea, egg]));

  Future<String?> save(OpenOrder o) async {
    final sent = o.changes();
    final r = await server.handle('save_order', {'session_id': 9, 'uuid': o.uuid, 'table_id': o.tableId, 'changes': sent}) as RowData;
    if (r['closed'] != null) return r['closed'] as String;
    o.merge(r['order'] as RowData, sent: sent);
    return null;
  }

  OpenOrder load() => OpenOrder(sessionId: 9, tableId: 11)..merge(server.open.single);
  OpenOrder fresh() => OpenOrder(sessionId: 9, tableId: 11, name: 'Bàn 1');

  test('Lưu xong thì hết thay đổi, gửi lại không nhân đôi', () async {
    final a = fresh();
    expect(a.dirty, isFalse);
    a.lines.add(CartLine(dish, qty: 2, note: 'Ít hành', toppings: [{...egg, 'qty': 1}]));
    a.guests = 3;
    a.note = ' Vội ';
    expect(a.dirty, isTrue);
    await save(a);
    expect(a.dirty, isFalse);
    expect([a.total, a.guests, a.note, a.saved], [122000, 3, 'Vội', true]);
    await save(a);
    expect(server.open.single['total'], 122000);
    final b = load();
    expect([b.dirty, b.total, b.lines.single.toppings.single['qty']], [false, 122000, 1]);
  });

  test('Hai máy cùng thêm món: giữ cả hai', () async {
    final a = fresh()..lines.add(CartLine(dish));
    await save(a);
    final b = load();
    a.lines.add(CartLine(tea));
    b.lines.add(CartLine(tea, qty: 2));
    await save(b);
    a.merge(server.open.single); // tải định kỳ trước khi a kịp lưu
    expect(a.lines.length, 3);
    expect(a.dirty, isTrue);
    await save(a);
    expect(server.open.single['total'], 55000 + 9000);
  });

  test('Sửa ở đây không bị bản cũ ghi đè; món máy khác bỏ thì mất', () async {
    final a = fresh()..lines.addAll([CartLine(dish), CartLine(tea)]);
    await save(a);
    final b = load();
    b.lines.removeAt(1);
    await save(b);
    a.lines.first.qty = 4;
    a.merge(server.open.single);
    expect([a.lines.length, a.lines.single.qty], [1, 4]);
    await save(a);
    expect(server.open.single['total'], 220000);
  });

  test('Bỏ món trong lúc đang gửi: không hiện lại, lần lưu sau mới gửi', () async {
    final a = fresh()..lines.addAll([CartLine(dish), CartLine(tea)]);
    final sent = a.changes();
    final r = await server.handle('save_order', {'uuid': a.uuid, 'table_id': 11, 'changes': sent}) as RowData;
    a.lines.removeAt(1);
    a.merge(r['order'] as RowData, sent: sent);
    expect(a.lines.length, 1);
    expect(a.changes()['removed'], hasLength(1));
    await save(a);
    expect(server.open.single['total'], 55000);
  });

  test('Hai máy mở cùng bàn trống: gộp vào một đơn', () async {
    final a = fresh()..lines.add(CartLine(dish));
    final b = fresh()..lines.add(CartLine(tea));
    await save(a);
    await save(b);
    expect(server.open.length, 1);
    expect([b.uuid == a.uuid, b.total], [true, 58000]);
  });

  test('Món đã gửi bếp không giảm, món giá riêng chỉ xem', () async {
    final a = fresh()..lines.addAll([CartLine(dish, qty: 2), CartLine(tea)]);
    await save(a);
    final lines = (server.orders[a.uuid]!['lines'] as Map).values.toList();
    lines[0]['sent'] = 1;
    lines[1].addAll({'locked': true, 'total': 2700});
    a.merge(server.open.single);
    expect([a.lines[0].canReduce, a.lines[0].canRemove, a.lines[1].canRemove, a.canCancel], [true, false, false, false]);
    a.lines[0].qty = 1;
    expect(a.lines[0].canReduce, isFalse);
    expect(a.total, 55000 + 2700);
    expect((a.changes()['lines'] as List).length, 1);
  });

  test('Odoo từ chối sửa: trả món cũ về như trên Odoo, giữ món mới', () async {
    final a = fresh()..lines.add(CartLine(dish, qty: 2));
    await save(a);
    (server.orders[a.uuid]!['lines'] as Map).values.first['sent'] = 2;
    a.lines.first.qty = 1;
    a.lines.add(CartLine(tea));
    await expectLater(save(a), throwsA(isA<SaleRejected>()));
    a.dropEdits(server.open.single);
    expect([a.lines.first.qty, a.lines.length], [2, 2]);
    expect((a.changes()['lines'] as List).length, 1);
  });

  test('Đơn đã trả ở máy khác: món vừa thêm thành đơn mới', () async {
    final a = fresh()..lines.add(CartLine(dish));
    await save(a);
    server.orders[a.uuid]!['state'] = 'paid';
    a.lines.add(CartLine(tea));
    expect(await save(a), 'paid');
    final old = a.uuid;
    expect(a.detach(), isTrue);
    expect([a.uuid == old, a.saved, a.total, a.tableId], [false, false, 3000, 11]);
    await save(a);
    expect(server.open.single['total'], 3000);
  });

  test('Giữ trên máy rồi mở lại: nhớ cả phần chưa gửi', () async {
    final a = fresh()..lines.addAll([CartLine(dish), CartLine(tea)]);
    await save(a);
    a.lines.removeAt(0);
    a.lines.add(CartLine(dish, qty: 3, toppings: [{...egg, 'qty': 2}]));
    final menu = {for (final p in server.products) p['id'] as int: p};
    final b = OpenOrder.restore(a.store(), menu);
    expect(b.changes(), a.changes());
    expect([b.total, b.uuid, b.saved], [a.total, a.uuid, true]);
    // món đã lưu giữ giá cũ, món chưa lưu theo giá mới
    final c = OpenOrder.restore(a.store(), {...menu, 18: {...tea, 'price': 9000}, 16: {...dish, 'price': 60000}});
    expect(c.total, 3000 + 3 * (60000 + 12000));
  });
}
