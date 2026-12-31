import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../generic/ui_api.dart';
import '../odoo.dart';
import '../sale.dart';

/// Một món trong đơn. [uuid] do app sinh, giữ nguyên trên Odoo nên gửi lại không tạo trùng.
class CartLine {
  final String uuid;
  RowData product; // {id, name, price, category}
  int qty;
  String note;
  final List<RowData> toppings; // {uuid, id, name, price, qty}; qty tính cho một tô
  num sent; // số đã gửi bếp từ web, không giảm dưới mức này
  final bool locked; // giá riêng, combo…: chỉ xem, sửa trên web
  final int? _total;
  final num? _shownQty;

  CartLine(this.product, {String? uuid, this.qty = 1, this.note = '', List<RowData>? toppings})
    : uuid = uuid ?? saleId(),
      toppings = [
        for (final t in toppings ?? const <RowData>[]) {...t, 'uuid': t['uuid'] ?? saleId()},
      ],
      sent = 0,
      locked = false,
      _total = null,
      _shownQty = null;

  CartLine.server(RowData row)
    : uuid = '${row['uuid']}',
      product = {for (final k in ['id', 'name', 'price', 'category']) k: row[k]},
      qty = (row['qty'] as num).toInt(),
      note = '${row['note'] ?? ''}',
      toppings = [
        for (final t in asList(row['toppings']))
          {
            for (final k in ['uuid', 'id', 'name', 'price']) k: t[k],
            'qty': row['locked'] == true ? t['qty'] : (t['qty'] as num) ~/ (row['qty'] as num),
          },
      ],
      sent = (row['sent'] as num?) ?? 0,
      locked = row['locked'] == true,
      _total = (row['total'] as num?)?.toInt(),
      _shownQty = row['qty'] as num;

  num get shownQty => locked ? _shownQty! : qty;
  int get unit =>
      (product['price'] as int) +
      toppings.fold<int>(0, (s, t) => s + (t['price'] as int) * (t['qty'] as num).toInt());
  int get total => locked ? _total! : unit * qty;

  bool get canRemove => !locked && sent <= 0;
  bool get canReduce => !locked && qty > sent;

  RowData toJson() => {
    'uuid': uuid,
    'id': product['id'],
    'qty': qty,
    'price': product['price'],
    'note': note,
    'toppings': [
      for (final t in toppings)
        {
          'uuid': t['uuid'],
          'id': t['id'],
          'qty': locked ? t['qty'] : (t['qty'] as int) * qty,
          'price': t['price'],
        },
    ],
  };

  /// Để biết dòng có khác bản trên Odoo không, không phụ thuộc thứ tự topping.
  String get mark => jsonEncode({
    ...toJson(),
    'toppings': asList(toJson()['toppings'])..sort((a, b) => '${a['uuid']}'.compareTo('${b['uuid']}')),
  });

  /// Bản đầy đủ để giữ trên máy, cùng dạng với dữ liệu Odoo trả về.
  RowData store() => {
    ...toJson(),
    'name': product['name'],
    'category': product['category'],
    'qty': shownQty,
    'sent': sent,
    'locked': locked,
    'total': total,
    'toppings': [
      for (final (i, t) in asList(toJson()['toppings']).indexed) {...t, 'name': toppings[i]['name']},
    ],
  };
}

/// Đơn chưa thanh toán, dùng chung với web và các máy khác.
///
/// Máy này chỉ gửi phần vừa đổi so với bản Odoo đã nhận ([_base]). Nhận bản mới từ Odoo thì món máy khác thêm được
/// ghép vào, còn món đang sửa dở ở đây vẫn giữ.
class OpenOrder extends ChangeNotifier {
  String uuid;
  final int sessionId;
  int? tableId;
  String name;
  String time = '';
  bool saved = false; // đã có trên Odoo
  bool refund = false; // đơn trả hàng, chỉ xử lý trên web
  final lines = <CartLine>[];
  int guests = 1;
  String note = '';

  final _base = <String, String>{};
  int _baseGuests = 1;
  String _baseNote = '';

  Future<void>? saving;
  bool settling = false; // đang thu tiền, không ghép thay đổi từ máy khác
  String? cancelReason; // vừa hủy ở máy này, chờ Odoo nhận; không báo "máy khác đã hủy"
  String? rejected; // thay đổi Odoo vừa từ chối, không gửi lại y hệt

  OpenOrder({required this.sessionId, this.tableId, this.name = 'Mang về', String? uuid})
    : uuid = uuid ?? saleId();

  int get total => lines.fold(0, (sum, line) => sum + line.total);
  int get count => lines.fold(0, (sum, line) => sum + line.qty);
  bool get blank => !saved && lines.isEmpty;
  bool get canCancel => saved && lines.every((l) => l.canRemove);

  /// Những gì đang thấy trong giỏ, gửi kèm khi thu tiền để Odoo dừng lại nếu đơn thật đã khác, kể cả khi bằng tiền.
  RowData get seen => {
    for (final l in lines) ...{
      l.uuid: [l.product['id'], l.shownQty, l.product['price']],
      for (final t in asList(l.toJson()['toppings'])) '${t['uuid']}': [t['id'], t['qty'], t['price']],
    },
  };

  RowData changes() => {
    'lines': [
      for (final l in lines)
        if (!l.locked && _base[l.uuid] != l.mark) l.toJson(),
    ],
    'removed': [
      for (final uuid in _base.keys)
        if (!lines.any((l) => l.uuid == uuid)) uuid,
    ],
    if (cancelReason != null && lines.isEmpty) 'cancel_reason': cancelReason,
    if (note.trim() != _baseNote) 'note': note.trim(),
    if (tableId != null && guests != _baseGuests) 'guests': guests,
  };

  bool get dirty {
    if (blank) return false;
    final c = changes();
    return c.length > 2 || (c['lines'] as List).isNotEmpty || (c['removed'] as List).isNotEmpty;
  }

  void changed() => notifyListeners();

  /// Ghép bản mới nhất từ Odoo. [sent] là phần vừa gửi thành công: dòng chưa đổi thêm thì lấy theo Odoo.
  void merge(RowData server, {RowData? sent}) {
    final sentMarks = {
      for (final row in asList(sent?['lines'])) '${row['uuid']}': _markOf(row),
    };
    final mine = {for (final l in lines) l.uuid: l};
    final rows = asList(server['lines']);
    final result = <CartLine>[];
    final base = <String, String>{};
    for (final row in rows) {
      final fresh = CartLine.server(row);
      final local = mine.remove(fresh.uuid);
      base[fresh.uuid] = fresh.mark;
      if (local == null) {
        // Vừa bỏ ở máy này mà Odoo chưa biết: vẫn bỏ, lần lưu tới sẽ gửi.
        if (_base.containsKey(fresh.uuid) || sentMarks.containsKey(fresh.uuid)) continue;
        result.add(fresh);
      } else if (fresh.locked || local.mark == _base[fresh.uuid] || local.mark == sentMarks[fresh.uuid]) {
        result.add(fresh);
      } else {
        result.add(local..sent = fresh.sent);
      }
    }
    // Còn lại: món mới ở máy này thì giữ; món từng có trên Odoo mà giờ không còn là máy khác đã bỏ.
    result.addAll(mine.values.where((l) => !_base.containsKey(l.uuid) && !sentMarks.containsKey(l.uuid)));
    lines
      ..clear()
      ..addAll(result);
    final serverNote = '${server['note'] ?? ''}', serverGuests = server['guests'] as int? ?? 1;
    if (note.trim() == _baseNote || note.trim() == sent?['note']) note = serverNote;
    if (guests == _baseGuests || guests == sent?['guests']) guests = serverGuests;
    _base
      ..clear()
      ..addAll(base);
    _baseNote = serverNote;
    _baseGuests = serverGuests;
    uuid = '${server['uuid']}';
    tableId = server['table_id'] is int ? server['table_id'] as int : null;
    name = '${server['table'] ?? name}';
    time = '${server['time'] ?? ''}';
    refund = server['refund'] == true;
    saved = true;
    notifyListeners();
  }

  static String _markOf(RowData row) => jsonEncode({
    ...row,
    'toppings': asList(row['toppings'])..sort((a, b) => '${a['uuid']}'.compareTo('${b['uuid']}')),
  });

  /// Odoo từ chối sửa món đã có (vd. bếp vừa nhận): bỏ phần sửa đó, vẫn giữ món mới thêm.
  void dropEdits(RowData server) {
    lines.removeWhere((l) => _base.containsKey(l.uuid));
    _base.clear();
    cancelReason = null;
    note = _baseNote;
    guests = _baseGuests;
    merge(server);
  }

  /// Đơn đã trả hoặc hủy ở máy khác. Món vừa thêm mà Odoo chưa nhận thì thành đơn mới; trả về false nếu không còn gì.
  bool detach() {
    lines.removeWhere((l) => _base.containsKey(l.uuid));
    _base.clear();
    cancelReason = null;
    _baseNote = '';
    _baseGuests = 1;
    note = '';
    guests = 1;
    uuid = saleId();
    saved = false;
    refund = false;
    if (tableId == null) name = 'Mang về';
    notifyListeners();
    return lines.isNotEmpty;
  }

  /// Món chưa lưu lên Odoo lấy theo thực đơn hiện tại; món đã ngừng bán thì bỏ. Món đã lưu giữ giá cũ như web.
  void reprice(Map<int, RowData> menu) {
    for (final l in List.of(lines)) {
      if (_base.containsKey(l.uuid)) continue;
      final product = menu[l.product['id']];
      if (product == null) {
        lines.remove(l);
        continue;
      }
      l.product = product;
      l.toppings.removeWhere((t) => menu[t['id']] == null);
      for (final t in l.toppings) {
        t['price'] = menu[t['id']]!['price'];
        t['name'] = menu[t['id']]!['name'];
      }
    }
    rejected = null;
  }

  RowData store({bool current = false}) => {
    'uuid': uuid,
    'session_id': sessionId,
    'table_id': tableId,
    'name': name,
    'time': time,
    'saved': saved,
    'current': current,
    'guests': guests,
    'note': note,
    'cancel_reason': ?cancelReason,
    'base': _base,
    'base_guests': _baseGuests,
    'base_note': _baseNote,
    'lines': [for (final l in lines) l.store()],
  };

  /// Dựng lại đơn giữ trên máy. Bản app cũ chưa có uuid thì coi là đơn mới, tên và giá lấy từ [menu].
  static OpenOrder restore(RowData saved, Map<int, RowData> menu) {
    final table = saved['table_id'];
    final order = OpenOrder(
      sessionId: saved['session_id'] as int,
      tableId: table is int ? table : null,
      name: '${saved['name'] ?? 'Mang về'}',
      uuid: saved['uuid'] as String?,
    );
    order.time = '${saved['time'] ?? ''}';
    order.saved = saved['saved'] == true;
    order.guests = saved['guests'] is int ? saved['guests'] as int : 1;
    order.note = saved['note'] is String ? saved['note'] as String : '';
    order.cancelReason = saved['cancel_reason'] as String?;
    if (saved['base'] is Map) {
      order._base.addAll(Map<String, String>.from(saved['base'] as Map));
      order._baseGuests = saved['base_guests'] as int? ?? 1;
      order._baseNote = '${saved['base_note'] ?? ''}';
    }
    for (final row in asList(saved['lines'])) {
      if (row['uuid'] is String) {
        order.lines.add(CartLine.server(row));
      } else if (menu[row['id']] != null && row['qty'] is int) {
        order.lines.add(
          CartLine(
            menu[row['id']]!,
            qty: row['qty'] as int,
            note: '${row['note'] ?? ''}',
            toppings: [
              for (final t in asList(row['toppings']))
                if (menu[t['id']] != null && t['qty'] is int) {...menu[t['id']]!, 'qty': t['qty']},
            ],
          ),
        );
      }
    }
    return order..reprice(menu);
  }
}
