import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hutieu_mobile/app/sell.dart';
import 'package:hutieu_mobile/drafts.dart';
import 'package:hutieu_mobile/odoo.dart';
import 'package:hutieu_mobile/sale.dart';

import 'pos_server.dart';

class _Sale extends PendingSale {
  _Sale() : super(File('unused'));
  RowData? data;
  @override
  Future<RowData?> read() async => data;
  @override
  Future<void> save(RowData payload) async => data = payload;
  @override
  Future<void> clear() async => data = null;
}

void main() {
  late PosServer shop;
  setUp(() => shop = PosServer());

  Finder chip(String name) => find.descendant(of: find.byType(ChoiceChip), matching: find.textContaining(name));
  final bar = find.text('Xem đơn & thanh toán');

  Future<void> show(WidgetTester tester, {DraftStore? store}) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(420, 900);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        key: UniqueKey(),
        home: SellPage(api: SharedOdoo(shop), storage: _Sale(), draftStore: store ?? DraftStore.memory()),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, Finder f) async {
    await tester.tap(f);
    await tester.pumpAndSettle();
  }

  /// Web hoặc máy khác thêm món vào bàn.
  Future<String> other(RowData mon, {Object? table = 11, String uuid = 'may-khac', String line = 'dong-khac', int qty = 1}) async {
    final r = await shop.handle('save_order', {
      'uuid': uuid, 'table_id': table,
      'changes': {'lines': [{'uuid': line, 'id': mon['id'], 'qty': qty, 'price': mon['price'], 'note': '', 'toppings': []}]},
    }) as RowData;
    return (r['order'] as RowData)['uuid'] as String;
  }

  testWidgets('Thấy đơn đang chọn món trên web: ở nút bàn và mục Đơn, bấm vào tính tiền được', (tester) async {
    await other(dish);
    await other(tea, table: false, uuid: 'mang-ve', line: 'l2');
    await show(tester);
    expect(chip('Bàn 1  55.000 ₫'), findsOneWidget);
    await tester.dragUntilVisible(chip('Mang về 12:05  3.000 ₫'), find.byType(ListView).first, const Offset(-60, 0));
    await tester.pumpAndSettle();
    await tap(tester, find.text('Đơn (2)'));
    expect(find.text('Chưa thanh toán · 2 đơn · 58.000 ₫'), findsOneWidget);
    await tap(tester, find.text('1 Nam Vang'));
    expect(find.text('Đơn · Bàn 1 · 1 khách'), findsOneWidget);
    await tap(tester, find.text('Thẻ'));
    await tap(tester, find.text('Thanh toán 55.000 ₫'));
    expect(shop.orders['may-khac']!['state'], 'paid');
    expect(find.text('Đã thanh toán'), findsOneWidget);
  });

  testWidgets('Ngừng tay vài giây thì đơn lên Odoo; web thêm món thì app thấy', (tester) async {
    await show(tester);
    await tap(tester, chip('Bàn 1'));
    await tap(tester, find.text('Trà đá'));
    expect(shop.of('save_order'), isEmpty);
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(shop.open.single['total'], 3000);
    await other(dish);
    await tester.pump(const Duration(seconds: 9));
    await tester.pumpAndSettle();
    expect(chip('Bàn 1  58.000 ₫'), findsOneWidget);
    expect(shop.of('save_order').length, 2); // không gửi lặp khi không đổi gì
  });

  testWidgets('Lưu đơn: giỏ đóng lại, về Mang về, đơn nằm trên Odoo', (tester) async {
    await show(tester);
    await tap(tester, chip('Bàn 3'));
    await tap(tester, find.text('Nam Vang'));
    await tap(tester, bar);
    await tap(tester, find.text('Lưu đơn'));
    expect(find.textContaining('Đơn · '), findsNothing);
    expect(bar, findsNothing);
    expect(shop.open.single['table_id'], 13);
  });

  testWidgets('Mất mạng: đơn giữ trên máy, có mạng thì tự gửi, không trùng', (tester) async {
    final store = DraftStore.memory();
    await show(tester, store: store);
    shop.offline = true;
    await tap(tester, chip('Bàn 1'));
    await tap(tester, find.text('Trà đá'));
    await tap(tester, bar);
    await tap(tester, find.text('Lưu đơn'));
    expect(find.textContaining('Chưa lưu được lên Odoo'), findsOneWidget);
    await tester.pumpWidget(const SizedBox()); // app bị tắt
    shop.offline = false;
    await show(tester, store: store);
    expect(shop.open.single['total'], 3000);
    await tester.pump(const Duration(seconds: 9));
    await tester.pumpAndSettle();
    expect(shop.open.length, 1);
  });

  testWidgets('Đang xem giỏ mà máy khác đổi đơn: không thu sai tiền', (tester) async {
    await show(tester);
    await tap(tester, chip('Bàn 1'));
    await tap(tester, find.text('Trà đá'));
    await tap(tester, bar);
    await tap(tester, find.text('Thẻ'));
    await tester.pump(const Duration(seconds: 3));
    await other(dish);
    await tap(tester, find.textContaining('Thanh toán 3.000'));
    expect(shop.receipts, isEmpty);
    expect(find.textContaining('thay đổi từ máy khác'), findsOneWidget);
    expect(find.text('Thanh toán 58.000 ₫'), findsOneWidget);
    await tap(tester, find.text('Thanh toán 58.000 ₫'));
    expect(shop.receipts.length, 1);
  });

  testWidgets('Đơn đã trả ở máy khác: báo và khép lại', (tester) async {
    final uuid = await other(dish);
    await show(tester);
    await tap(tester, chip('Bàn 1'));
    shop.orders[uuid]!['state'] = 'paid';
    await tester.pump(const Duration(seconds: 9));
    await tester.pumpAndSettle();
    expect(find.textContaining('Bàn 1 đã thanh toán hoặc hủy ở máy khác'), findsOneWidget);
    expect(bar, findsNothing);
  });

  testWidgets('Hủy đơn trong giỏ, có hỏi lại', (tester) async {
    await other(dish);
    await show(tester);
    await tap(tester, chip('Bàn 1'));
    await tap(tester, bar);
    await tap(tester, find.byTooltip('Hủy đơn'));
    await tap(tester, find.text('Giữ đơn'));
    expect(shop.open.length, 1);
    await tap(tester, find.byTooltip('Hủy đơn'));
    await tap(tester, find.text('Khách đổi ý'));
    await tap(tester, find.text('Hủy đơn').last);
    expect(shop.open, isEmpty);
    expect(shop.orders.values.single['reason'], 'Khách đổi ý');
    expect((shop.orders.values.single['lines'] as Map).length, 1);
    expect(find.textContaining('máy khác'), findsNothing);
    expect(chip('Bàn 1  '), findsNothing);
  });

  testWidgets('Chưa chọn lý do thì chưa hủy được; lý do khác phải gõ', (tester) async {
    await other(dish);
    await show(tester);
    await tap(tester, chip('Bàn 1'));
    await tap(tester, bar);
    await tap(tester, find.byTooltip('Hủy đơn'));
    final button = find.ancestor(of: find.text('Hủy đơn'), matching: find.byType(FilledButton));
    expect(tester.widget<FilledButton>(button).onPressed, isNull);
    await tap(tester, find.text('Khác'));
    expect(tester.widget<FilledButton>(button).onPressed, isNull);
    await tester.enterText(find.widgetWithText(TextField, 'Lý do khác'), 'Trời mưa');
    await tester.pumpAndSettle();
    await tap(tester, button);
    expect(shop.orders.values.single['reason'], 'Trời mưa');
  });

  testWidgets('Xóa món cuối của đơn đã lưu là hủy đơn: hỏi lý do, không báo "ở máy khác"', (tester) async {
    await other(dish);
    await show(tester);
    await tap(tester, chip('Bàn 1'));
    await tap(tester, bar);
    await tap(tester, find.byIcon(Icons.delete_outline).last);
    expect(find.text('Khách đổi ý'), findsOneWidget);
    await tap(tester, find.text('Giữ đơn'));
    expect(find.text('Nam Vang'), findsWidgets);
    await tester.drag(find.text('Nam Vang').last, const Offset(-380, 0));
    await tester.pumpAndSettle();
    await tap(tester, find.text('Ghi nhầm'));
    await tap(tester, find.text('Hủy đơn').last);
    await tester.pump(const Duration(seconds: 9));
    await tester.pumpAndSettle();
    expect(shop.orders.values.single['reason'], 'Ghi nhầm');
    expect(find.textContaining('máy khác'), findsNothing);
  });

  testWidgets('Mất mạng lúc hủy: có mạng thì gửi kèm lý do, mở lại app vẫn nhớ', (tester) async {
    final store = DraftStore.memory();
    await other(dish);
    await show(tester, store: store);
    await tap(tester, chip('Bàn 1'));
    await tap(tester, bar);
    shop.offline = true;
    await tap(tester, find.byTooltip('Hủy đơn'));
    await tap(tester, find.text('Khách về'));
    await tap(tester, find.text('Hủy đơn').last);
    expect(shop.open.length, 1);
    await tester.pumpWidget(const SizedBox());
    shop.offline = false;
    await show(tester, store: store);
    expect(shop.orders.values.single['reason'], 'Khách về');
    expect(find.textContaining('máy khác'), findsNothing);
  });

  testWidgets('Máy khác vừa thêm món thì chưa hủy, món hiện lại đủ', (tester) async {
    await other(dish);
    await show(tester);
    await tap(tester, chip('Bàn 1'));
    await tap(tester, bar);
    await other(tea, line: 'dong-moi');
    await tap(tester, find.byTooltip('Hủy đơn'));
    await tap(tester, find.text('Khách đổi ý'));
    await tap(tester, find.text('Hủy đơn').last);
    expect(shop.open.single['total'], 58000);
    expect(find.textContaining('món thêm từ máy khác'), findsOneWidget);
    expect(chip('Bàn 1  58.000 ₫'), findsOneWidget);
  });

  testWidgets('Máy khác đổi sang món cùng giá: không thu tiền theo món cũ', (tester) async {
    const same = {'id': 21, 'price': 3000, 'name': 'Sâm lạnh', 'category': 'drink'};
    shop.products = [dish, tea, same];
    final uuid = await other(tea);
    await show(tester);
    await tap(tester, chip('Bàn 1'));
    await tap(tester, bar);
    await tap(tester, find.text('Thẻ'));
    (shop.orders[uuid]!['lines'] as Map).clear();
    await other(same, line: 'dong-moi');
    await tap(tester, find.text('Thanh toán 3.000 ₫'));
    expect(shop.receipts, isEmpty);
    expect(find.textContaining('thay đổi từ máy khác'), findsOneWidget);
    expect(find.text('Sâm lạnh'), findsWidgets);
    await tap(tester, find.text('Thanh toán 3.000 ₫'));
    expect(shop.receipts.length, 1);
  });

  testWidgets('Đơn đã tự lưu xong thì dòng "Chưa lưu được" mất đi', (tester) async {
    await show(tester);
    shop.offline = true;
    await tap(tester, chip('Bàn 1'));
    await tap(tester, find.text('Trà đá'));
    await tap(tester, bar);
    await tap(tester, find.text('Lưu đơn'));
    expect(find.textContaining('Chưa lưu được lên Odoo'), findsOneWidget);
    shop.offline = false;
    await tester.pump(const Duration(seconds: 9));
    await tester.pumpAndSettle();
    expect(shop.open.length, 1);
    expect(find.textContaining('Chưa lưu được lên Odoo'), findsNothing);
  });

  testWidgets('Két lệch thì phải ghi chú mới đóng ca được', (tester) async {
    shop.cashExpected = 100000;
    await show(tester);
    await tap(tester, find.text('Ca'));
    await tester.enterText(find.widgetWithText(TextField, 'Tiền mặt đếm được trong két'), '85000');
    await tester.pumpAndSettle();
    expect(find.widgetWithText(TextField, 'Ghi chú lý do lệch (bắt buộc)'), findsOneWidget);
    await tap(tester, find.text('Đóng ca'));
    expect(find.text('Két thiếu 15.000 ₫. Hãy ghi chú lý do rồi đóng ca.'), findsOneWidget);
    expect(shop.of('close'), isEmpty);
    await tester.enterText(find.widgetWithText(TextField, 'Ghi chú lý do lệch (bắt buộc)'), 'Thối nhầm');
    await tap(tester, find.text('Đóng ca'));
    await tap(tester, find.text('Đóng ca').last);
    expect(shop.of('close').single['note'], 'Thối nhầm');
  });

  testWidgets('Món đã gửi bếp từ web thì app khóa nút giảm', (tester) async {
    final uuid = await other(dish);
    (shop.orders[uuid]!['lines'] as Map).values.first['sent'] = 1;
    await show(tester);
    await tap(tester, chip('Bàn 1'));
    await tap(tester, bar);
    expect(find.text('Đã gửi bếp 1'), findsOneWidget);
    final minus = find.ancestor(of: find.byIcon(Icons.delete_outline), matching: find.byType(IconButton));
    expect(tester.widget<IconButton>(minus.first).onPressed, isNull);
    expect(find.byTooltip('Hủy đơn'), findsNothing);
  });

  testWidgets('Còn đơn chưa trả thì chưa đóng ca được, bấm vào đơn để xử lý', (tester) async {
    await other(dish);
    await show(tester);
    await tap(tester, find.text('Ca'));
    expect(find.text('Chưa thanh toán · 1 đơn · 55.000 ₫'), findsOneWidget);
    final close = find.ancestor(of: find.text('Đóng ca'), matching: find.bySubtype<FilledButton>());
    expect(tester.widget<FilledButton>(close).onPressed, isNull);
    await tap(tester, find.text('1 Nam Vang'));
    expect(find.text('Đơn · Bàn 1 · 1 khách'), findsOneWidget);
  });
}
