import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hutieu_mobile/odoo.dart';
import 'package:hutieu_mobile/pos.dart';
import 'package:hutieu_mobile/sale.dart';

const dish = {'id': 16, 'price': 55000, 'name': 'Nam Vang', 'category': 'dish'};

class FakeOdoo extends Odoo {
  FakeOdoo() : super(Uri.parse('https://test.invalid'));
  final requests = <RowData>[];
  @override
  Future<dynamic> pos(String action, [RowData values = const {}]) async {
    if (action == 'counters') {
      return [
        {
          'id': 1,
          'name': 'Quầy A',
          'state': 'opened',
          'products': [dish],
          'methods': [
            {'id': 1, 'name': 'Tiền mặt', 'cash': true},
            {'id': 2, 'name': 'Thẻ', 'cash': false},
          ],
        },
      ];
    }
    requests.add(values);
    if (requests.length == 1) throw 'Mất kết nối';
    return {
      'number': 'POS42',
      'total': 55000,
      'change': 0,
      'pickings': ['WH/42'],
    };
  }
}

class FakeStorage extends PendingSale {
  FakeStorage() : super(File('unused'));
  RowData? data;
  @override
  Future<RowData?> read() async => data;
  @override
  Future<void> save(RowData payload) async {
    data = payload;
  }

  @override
  Future<void> clear() async {
    data = null;
  }
}

void main() {
  test('Persist one immutable checkout and restore after restart', () async {
    final dir = await Directory.systemTemp.createTemp('hutieu_sale');
    final store = PendingSale(File('${dir.path}/pending.json'));
    final cart = Basket()
      ..change(dish, 1)
      ..change(dish, 1);
    expect(cart.total, 110000);
    final data = cart.freeze({'id': 3}, {'id': 1}, 120000);
    cart.change(dish, -2);
    expect(cart.count, 0);
    expect(data['lines'].first['qty'], 2);
    await store.save(data);
    expect(await PendingSale(store.file).read(), data);
    await expectLater(store.save(data), throwsA(isA<String>()));
    await store.clear();
    expect(await store.read(), isNull);
    await dir.delete();
  });
  testWidgets(
    'Cash validation, external payment and recovery without duplicate submission',
    (tester) async {
      final api = FakeOdoo();
      final storage = FakeStorage();
      Widget page() => MaterialApp(
        home: PosPage(api: api, storage: storage),
      );
      await tester.pumpWidget(page());
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Thêm món'));
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('Xem đơn'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), '40000');
      await tester.pumpAndSettle();
      expect(find.text('Còn thiếu 15.000 ₫'), findsOneWidget);
      final finish = find.widgetWithText(
        FilledButton,
        'Đã nhận tiền · Hoàn tất đơn',
      );
      expect(tester.widget<FilledButton>(finish).onPressed, isNull);
      await tester.tap(find.text('Thẻ'));
      await tester.pumpAndSettle();
      expect(tester.widget<FilledButton>(finish).onPressed, isNull);
      await tester.tap(find.byType(Checkbox));
      await tester.pumpAndSettle();
      await tester.tap(finish);
      await tester.pumpAndSettle();
      expect(storage.data, isNotNull);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(page());
      await tester.pumpAndSettle();
      await tester.tap(find.text('Đồng bộ lại'));
      await tester.pumpAndSettle();
      expect(api.requests.length, 2);
      expect(api.requests.first, api.requests.last);
      expect(api.requests.last['received'], 55000);
      expect(storage.data, isNull);
      expect(find.textContaining('POS42'), findsOneWidget);
      expect(find.text('WH/42'), findsOneWidget);
    },
  );
}
