import 'dart:convert';

import 'package:hutieu_mobile/odoo.dart';

const dish = {'id': 16, 'price': 55000, 'name': 'Nam Vang', 'category': 'dish'};
const tea = {'id': 18, 'price': 3000, 'name': 'Trà đá', 'category': 'drink'};
const egg = {'id': 20, 'price': 6000, 'name': 'Trứng', 'category': 'topping'};

/// Odoo giả giữ đơn dùng chung theo đúng cách của mobile_open_order.py, để thử nhiều máy trên cùng một quầy.
class PosServer {
  PosServer({this.products = const [dish, tea], this.session = 9, this.tables = const [(11, 'Bàn 1'), (13, 'Bàn 3')], this.cash = true});
  final bool cash;
  List<RowData> products;
  int session;
  final List<(int, String)> tables;
  final orders = <String, RowData>{}; // state: draft | paid | cancel
  final receipts = <String, RowData>{};
  final calls = <(String, RowData)>[];
  bool offline = false, loseReply = false;
  int cashExpected = 0;

  List<RowData> of(String action) => [for (final c in calls) if (c.$1 == action) c.$2];
  List<RowData> get open => [for (final o in orders.values) if (o['state'] == 'draft') view(o)];

  RowData view(RowData o) {
    final lines = [
      for (final l in (o['lines'] as Map).values.cast<RowData>())
        {
          ...l,
          'toppings': (l['toppings'] as Map).values.toList(),
          'total': l['total'] ??
              (l['price'] as int) * (l['qty'] as int) +
                  (l['toppings'] as Map).values.fold<int>(0, (s, t) => s + (t['price'] as int) * (t['qty'] as int)),
        },
    ];
    return jsonDecode(jsonEncode({
      ...o,
      'lines': lines,
      'time': '12:05',
      'total': lines.fold<int>(0, (s, l) => s + (l['total'] as int)),
    })) as RowData;
  }

  RowData? apply(String uuid, Object? tableId, RowData changes) {
    final rows = (changes['lines'] as List? ?? const []).cast<RowData>();
    var order = orders[uuid];
    order ??= orders.values
        .where((o) => rows.any((r) => (o['lines'] as Map).containsKey(r['uuid']) || (o['paid_lines'] as List).contains(r['uuid'])))
        .firstOrNull;
    if (tableId is int) order ??= orders.values.where((o) => o['state'] == 'draft' && o['table_id'] == tableId).firstOrNull;
    if (order != null && order['state'] != 'draft') return order;
    if (order == null) {
      if (rows.isEmpty) return null;
      orders[uuid] = order = {
        'uuid': uuid, 'state': 'draft', 'session_id': session, 'table_id': tableId is int ? tableId : false,
        'table': tableId is int ? tables.firstWhere((t) => t.$1 == tableId).$2 : 'Mang về 12:05',
        'guests': 1, 'note': '', 'lines': <String, dynamic>{}, 'paid_lines': <String>[],
      };
    }
    final lines = order['lines'] as Map;
    for (final r in (changes['removed'] as List? ?? const [])) {
      if (((lines[r]?['sent'] as int?) ?? 0) > 0) throw SaleRejected('Món đã gửi bếp, hãy bỏ món trên web.');
      lines.remove(r);
    }
    RowData line(RowData r) {
      final p = products.where((p) => p['id'] == r['id']).firstOrNull;
      if (p == null || p['price'] != r['price']) throw SaleRejected('Món hoặc giá đã thay đổi. Hãy tải lại quầy.');
      return {'uuid': r['uuid'], 'id': r['id'], 'name': p['name'], 'category': p['category'], 'price': r['price'], 'sent': 0, 'locked': false, 'qty': r['qty'], 'note': r['note'] ?? ''};
    }

    for (final r in rows) {
      final old = lines[r['uuid']] as RowData?;
      if (old != null && ((old['sent'] as int?) ?? 0) > (r['qty'] as int)) throw SaleRejected('Món đã gửi bếp, hãy giảm món trên web.');
      lines[r['uuid']] = {
        ...(old ?? line(r)), 'qty': r['qty'], 'note': r['note'] ?? '',
        'toppings': {for (final t in (r['toppings'] as List? ?? const []).cast<RowData>()) t['uuid']: line(t)},
      };
    }
    if (changes.containsKey('note')) order['note'] = changes['note'];
    if (changes.containsKey('guests')) order['guests'] = changes['guests'];
    return order;
  }

  Future<dynamic> handle(String action, RowData v) async {
    if (offline) throw 'Không thể kết nối Odoo. Kiểm tra địa chỉ và mạng.';
    calls.add((action, jsonDecode(jsonEncode(v)) as RowData));
    switch (action) {
      case 'counters':
        return [
          {
            'id': session, 'config_id': 6, 'name': 'Quầy Quận 5', 'state': 'opened', 'products': products,
            'methods': [if (cash) {'id': 1, 'name': 'Tiền mặt', 'cash': true}, {'id': 2, 'name': 'Thẻ', 'cash': false}],
          },
        ];
      case 'tables':
        return [
          {'id': 1, 'name': 'Trệt', 'tables': [for (final t in tables) {'id': t.$1, 'name': t.$2}]},
        ];
      case 'open_orders':
        return open;
      case 'orders':
        return {'count': receipts.length, 'total': 0, 'orders': <RowData>[]};
      case 'closing':
        return {'orders': 0, 'amount': 0, 'cash_expected': cashExpected, 'cash_opening': 0, 'cash_sales': 0, 'others': [], 'open': open.length};
      case 'close':
        if (v['counted_cash'] != cashExpected && '${v['note']}'.isEmpty) throw SaleRejected('Hãy ghi chú lý do rồi đóng ca.');
        return {'closed': true};
      case 'save_order':
        final changes = v['changes'] as RowData, reason = '${changes['cancel_reason'] ?? ''}';
        final open = orders[v['uuid']];
        if (reason.isNotEmpty && open?['state'] == 'draft' && (changes['lines'] as List).isEmpty) {
          if ((open!['lines'] as Map).keys.any((k) => !(changes['removed'] as List).contains(k))) {
            throw SaleRejected('Đơn vừa có món thêm từ máy khác. Hãy xem lại rồi hủy.');
          }
          open
            ..['state'] = 'cancel'
            ..['reason'] = reason;
          return {'closed': 'cancel'};
        }
        final o = apply(v['uuid'] as String, v['table_id'], v['changes'] as RowData);
        if (o == null) return {'closed': 'cancel'};
        if (o['state'] != 'draft') return {'closed': o['state']};
        if ((o['lines'] as Map).isEmpty) {
          o['state'] = 'cancel';
          return {'closed': 'cancel'};
        }
        return {'order': view(o)};
      case 'settle':
        final done = receipts[v['token']];
        if (done != null) return done;
        final before = jsonEncode(orders);
        try {
          final o = apply(v['uuid'] as String, v['table_id'], v['changes'] as RowData);
          if (o == null) throw SaleRejected('Đơn chưa có món.');
          if (o['state'] != 'draft') throw SaleRejected('Đơn này đã được thanh toán ở máy khác.');
          final total = view(o)['total'];
          final seen = (v['changes'] as RowData)['seen'] as Map?;
          final real = {
            for (final l in (view(o)['lines'] as List).cast<RowData>())
              for (final r in [l, ...(l['toppings'] as List).cast<RowData>()]) r['uuid']: [r['id'], r['qty'], r['price']],
          };
          final same = seen == null || jsonEncode(seen.entries.map((e) => '$e').toList()..sort()) == jsonEncode(real.entries.map((e) => '$e').toList()..sort());
          if (total != v['total'] || !same) throw SaleRejected('Đơn vừa có thay đổi từ máy khác. Hãy xem lại món và số tiền.');
          o['state'] = 'paid';
          final r = receipts[v['token'] as String] = {
            'number': 'POS/${receipts.length + 1}', 'total': total, 'change': (v['received'] as int) - (total as int),
            'table_id': o['table_id'],
          };
          if (loseReply) {
            loseReply = false;
            throw 'Mất kết nối';
          }
          return r;
        } on SaleRejected {
          final old = jsonDecode(before) as RowData;
          orders
            ..clear()
            ..addAll(old.map((k, o) => MapEntry(k, o as RowData)));
          rethrow;
        }
    }
    throw StateError('Unexpected POS action: $action');
  }
}

class SharedOdoo extends Odoo {
  SharedOdoo(this.shop) : super(Uri.parse('https://test.invalid')) {
    accountKey = 'acc';
  }
  final PosServer shop;
  @override
  Future<dynamic> pos(String action, [RowData values = const {}]) => shop.handle(action, values);
}
