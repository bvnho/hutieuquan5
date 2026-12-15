import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:path_provider/path_provider.dart';

import 'odoo.dart';

String saleId() {
  final random = Random.secure();
  final bytes = List.generate(16, (_) => random.nextInt(256));
  bytes[6] = bytes[6] & 15 | 64;
  bytes[8] = bytes[8] & 63 | 128;
  return [
    for (int i = 0; i < 16; i++)
      '${[4, 6, 8, 10].contains(i) ? "-" : ""}${bytes[i].toRadixString(16).padLeft(2, "0")}',
  ].join();
}

// Persist only the frozen checkout, never credentials or a session cookie.
class PendingSale {
  final File file;
  PendingSale(this.file);

  static Future<PendingSale> forUser(Odoo api) async {
    final dir = await getApplicationSupportDirectory();
    return PendingSale(File('${dir.path}/sale-${api.accountKey}.json'));
  }

  Future<RowData?> read() async => await file.exists()
      ? jsonDecode(await file.readAsString()) as RowData
      : null;

  Future<void> save(RowData payload) async {
    if (await file.exists()) {
      throw 'Còn đơn chưa đối soát. Hãy mở lại mục Bán hàng.';
    }
    final temporary = File('${file.path}.tmp');
    await temporary.writeAsString(jsonEncode(payload), flush: true);
    await temporary.rename(file.path);
  }

  Future<void> clear() async {
    if (await file.exists()) await file.delete();
  }
}

class Basket {
  final Map<int, RowData> items = {};
  int get count =>
      items.values.fold<int>(0, (sum, row) => sum + (row['qty'] as int));
  int get total => items.values.fold<int>(
    0,
    (sum, row) => sum + (row['qty'] as int) * (row['price'] as int),
  );
  void change(RowData product, int delta) {
    final id = product['id'] as int;
    final qty = ((items[id]?['qty'] as int?) ?? 0) + delta;
    if (qty <= 0) {
      items.remove(id);
    } else if (qty <= 999) {
      items[id] = {...product, 'qty': qty};
    }
  }

  RowData freeze(RowData counter, RowData method, int received) => {
    'token': saleId(),
    'session_id': counter['id'],
    'method_id': method['id'],
    'received': received,
    'lines': [
      for (final row in items.values)
        {
          for (final key in ['id', 'qty', 'price']) key: row[key],
        },
    ],
  };
}
