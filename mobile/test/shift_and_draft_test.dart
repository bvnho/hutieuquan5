import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hutieu_mobile/app/sell.dart';
import 'package:hutieu_mobile/drafts.dart';
import 'package:hutieu_mobile/odoo.dart';
import 'package:hutieu_mobile/sale.dart';

const pho = {'id': 16, 'price': 55000, 'name': 'Nam Vang', 'category': 'dish'};
const tea = {'id': 18, 'price': 3000, 'name': 'Trà đá', 'category': 'drink'};

class _Api extends Odoo {
  _Api({this.opened = true, this.session = 9, this.products = const [pho, tea]})
    : super(Uri.parse('https://test.invalid')) {
    accountKey = 'acc';
  }
  bool opened;
  final int session;
  final List<RowData> products;
  final calls = <(String, RowData)>[];

  @override
  Future<dynamic> pos(String action, [RowData values = const {}]) async {
    calls.add((action, values));
    switch (action) {
      case 'counters':
        return [
          opened
              ? {
                  'id': session,
                  'config_id': 6,
                  'name': 'Quầy Quận 8',
                  'state': 'opened',
                  'products': products,
                  'methods': [
                    {'id': 1, 'name': 'Tiền mặt', 'cash': true},
                  ],
                }
              : {
                  'id': false,
                  'config_id': 6,
                  'name': 'Quầy Quận 8',
                  'state': 'closed',
                  'can_open': true,
                },
        ];
      case 'open':
        opened = true;
        return true;
      case 'tables':
        return [
          {
            'id': 1,
            'name': 'Trệt',
            'tables': [
              {'id': 11, 'name': 'Bàn 1'},
            ],
          },
        ];
      case 'open_orders':
        return const <RowData>[];
      case 'save_order':
        throw 'Mất mạng'; // đơn dở phải còn trên máy cả khi chưa gửi được
      case 'settle':
        return {'number': 'POS/1', 'total': values['received']};
    }
    throw StateError(action);
  }
}

class _NoSale extends PendingSale {
  _NoSale() : super(File('unused'));
  @override
  Future<RowData?> read() async => null;
  @override
  Future<void> save(RowData payload) async {}
  @override
  Future<void> clear() async {}
}

void main() {
  Future<void> show(WidgetTester tester, _Api api, DraftStore drafts) async {
    await tester.pumpWidget(
      MaterialApp(
        key: UniqueKey(),
        home: SellPage(api: api, storage: _NoSale(), draftStore: drafts),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('Quầy đã đóng ca: mở được ca mới ngay trên app', (tester) async {
    final api = _Api(opened: false);
    await show(tester, api, DraftStore.memory());
    await tester.enterText(find.byType(TextField), '500000');
    await tester.tap(find.widgetWithText(FilledButton, 'Mở ca'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Mở ca').last); // hộp xác nhận
    await tester.pumpAndSettle();
    final open = api.calls.firstWhere((c) => c.$1 == 'open').$2;
    expect(open, {'session_id': false, 'config_id': 6, 'cash': 500000});
    expect(find.text('Trà đá'), findsOneWidget);
  });

  testWidgets('App bị tắt: đơn gọi dở còn nguyên khi mở lại', (tester) async {
    final store = DraftStore.memory();
    await show(tester, _Api(), store);
    await tester.tap(find.text('Bàn 1'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Trà đá'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Trà đá'));
    await tester.pumpAndSettle();
    await tester.pumpWidget(const SizedBox());

    await show(tester, _Api(), store);
    expect(find.text('6.000 ₫'), findsOneWidget); // về đúng đơn đang gọi dở
    expect(find.textContaining('Bàn 1  6.000 ₫'), findsOneWidget);
  });

  testWidgets('Đơn dở của ca cũ không lẫn sang ca mới', (tester) async {
    final store = DraftStore.memory();
    await show(tester, _Api(), store);
    await tester.tap(find.text('Trà đá'));
    await tester.pumpAndSettle();
    await tester.pumpWidget(const SizedBox());
    await show(tester, _Api(session: 10), store);
    expect(find.text('Xem đơn & thanh toán'), findsNothing);
  });

  testWidgets('Đơn dở tính theo giá mới và bỏ món đã ngừng bán', (tester) async {
    final store = DraftStore.memory();
    await show(tester, _Api(products: const [tea, {'id': 19, 'price': 9000, 'name': 'Sâm', 'category': 'drink'}]), store);
    await tester.tap(find.text('Trà đá'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sâm'));
    await tester.pumpAndSettle();
    await tester.pumpWidget(const SizedBox());
    await show(tester, _Api(products: [{...tea, 'price': 5000}]), store);
    expect(find.text('Xem đơn & thanh toán'), findsOneWidget);
    expect(find.text('5.000 ₫'), findsNWidgets(2)); // ô món và tổng đơn
  });

  testWidgets('Thanh toán xong thì không còn đơn dở', (tester) async {
    final store = DraftStore.memory();
    await show(tester, _Api(), store);
    await tester.tap(find.text('Trà đá'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Xem đơn & thanh toán'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, '3000');
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('Thanh toán 3.000'));
    await tester.pumpAndSettle();
    expect(await store.read(), isNull);
  });

  test('File đơn dở hỏng thì bỏ qua, không chặn bán hàng', () async {
    final dir = await Directory.systemTemp.createTemp('hutieu');
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/d.json')..writeAsStringSync('{hỏng');
    expect(await DraftStore(file).read(), isNull);
  });
}
