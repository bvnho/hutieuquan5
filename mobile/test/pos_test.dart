import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hutieu_mobile/app/sell.dart';
import 'package:hutieu_mobile/drafts.dart';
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
    if (data != null) throw 'Còn đơn chưa đối soát.';
    data = payload;
  }

  @override
  Future<void> clear() async {
    data = null;
  }
}

class TableOdoo extends Odoo {
  TableOdoo() : super(Uri.parse('https://test.invalid'));

  final checkouts = <RowData>[];

  @override
  Future<dynamic> pos(String action, [RowData values = const {}]) async {
    switch (action) {
      case 'counters':
        return [
          {
            'id': 1,
            'name': 'Quầy Quận 5',
            'state': 'opened',
            'products': [
              dish,
              {
                'id': 17,
                'price': 70000,
                'name': 'Đặc biệt',
                'category': 'dish',
              },
              {'id': 18, 'price': 3000, 'name': 'Trà đá', 'category': 'drink'},
            ],
            'methods': [
              {'id': 2, 'name': 'Thẻ', 'cash': false},
            ],
          },
        ];
      case 'tables':
        return [
          {
            'id': 1,
            'name': 'Quận 5',
            'tables': [
              {'id': 11, 'name': 'Bàn 1'},
              {'id': 13, 'name': 'Bàn 3'},
            ],
          },
        ];
      case 'checkout':
        checkouts.add(values);
        if (checkouts.length == 1) throw 'Mất kết nối';
        return {
          'number': 'POS/${checkouts.length}',
          'total': values['received'],
        };
    }
    throw StateError('Unexpected POS action: $action');
  }
}

void main() {
  for (final platform in [TargetPlatform.android, TargetPlatform.iOS]) {
    testWidgets('Bills follow their own table through checkout on $platform', (
      tester,
    ) async {
      final api = TableOdoo();
      final storage = FakeStorage();
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(platform: platform),
          home: SellPage(api: api, storage: storage, draftStore: DraftStore.memory()),
        ),
      );
      await tester.pumpAndSettle();

      Future<void> tap(Finder finder) async {
        await tester.tap(finder);
        await tester.pumpAndSettle();
      }

      final open = find.text('Xem đơn & thanh toán');
      await tap(find.text('Bàn 1'));
      await tap(find.byIcon(Icons.add_circle_outline));
      await tap(find.text('Đặc biệt'));
      await tap(open);
      expect(find.text('Đơn · Bàn 1 · 2 khách'), findsOneWidget);
      // giỏ là lớp phủ, ô tìm món vẫn nằm ở trang phía sau
      await tester.enterText(find.byType(TextField).last, 'Ghi chú Bàn 1');
      await tap(find.byType(BackButton));

      await tap(find.text('Bàn 3'));
      expect(open, findsNothing);
      await tap(find.text('Nam Vang'));
      await tap(open);
      expect(find.text('Đơn · Bàn 3 · 1 khách'), findsOneWidget);
      expect(find.text('Ghi chú Bàn 1'), findsNothing);
      expect(
        find.descendant(of: find.byType(Dismissible), matching: find.text('Đặc biệt')),
        findsNothing,
      );
      expect(
        find.descendant(of: find.byType(Dismissible), matching: find.text('Nam Vang')),
        findsOneWidget,
      );
      expect(find.text('Thanh toán 55.000 ₫'), findsOneWidget);
      await tap(find.byType(BackButton));

      await tap(find.text('Mang về'));
      expect(open, findsNothing);
      await tap(find.text('Trà đá'));
      await tap(find.text('Bàn 1'));
      await tap(open);
      expect(find.text('Ghi chú Bàn 1'), findsOneWidget);
      expect(find.text('Thanh toán 70.000 ₫'), findsOneWidget);
      await tap(find.text('Thanh toán 70.000 ₫'));
      expect(storage.data, isNotNull);
      await tap(find.byType(BackButton));

      await tap(find.text('Bàn 3'));
      expect(open, findsOneWidget);
      await tap(find.text('Bàn 1'));
      await tap(find.text('Đối soát thanh toán'));
      expect(open, findsNothing);
      expect(storage.data, isNull);
      expect(api.checkouts[1], api.checkouts[0]);
      expect(api.checkouts[1]['table_id'], 11);
      expect(api.checkouts[1]['guests'], 2);
      expect(api.checkouts[1]['note'], 'Ghi chú Bàn 1');
      expect(api.checkouts[1]['received'], 70000);
      expect((api.checkouts[1]['lines'] as List).single['id'], 17);

      await tap(find.text('Bàn 3'));
      await tap(open);
      await tap(find.text('Thanh toán 55.000 ₫'));
      expect(api.checkouts[2]['table_id'], 13);
      expect(api.checkouts[2]['received'], 55000);
      expect((api.checkouts[2]['lines'] as List).single['id'], 16);
      Navigator.of(tester.element(find.textContaining('POS/3'))).pop();
      await tester.pumpAndSettle();
      expect(open, findsNothing);

      await tap(find.text('Mang về'));
      await tap(open);
      expect(find.text('Đơn · Mang về'), findsOneWidget);
      await tap(find.text('Thanh toán 3.000 ₫'));
      expect(api.checkouts[3]['table_id'], false);
      expect((api.checkouts[3]['lines'] as List).single['id'], 18);
    });
  }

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
