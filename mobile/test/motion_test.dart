import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hutieu_mobile/app/sell.dart';
import 'package:hutieu_mobile/generic/module.dart';
import 'package:hutieu_mobile/drafts.dart';
import 'package:hutieu_mobile/odoo.dart';
import 'package:hutieu_mobile/sale.dart';
import 'package:hutieu_mobile/ui/ios.dart';
import 'package:hutieu_mobile/ui/motion.dart';

class _Store extends PendingSale {
  _Store() : super(File('unused-motion-test.json'));
  RowData? data;
  @override
  Future<RowData?> read() async => data;
  @override
  Future<void> save(RowData value) async => data = value;
  @override
  Future<void> clear() async => data = null;
}

class _Api extends Odoo {
  _Api() : super(Uri.https('odoo.example'));
  final checkouts = <RowData>[];
  Completer<void>? hold;
  @override
  Future<dynamic> pos(String action, [RowData values = const {}]) async {
    switch (action) {
      case 'counters':
        return [
          {
            'id': 1,
            'name': 'Quầy',
            'state': 'opened',
            'products': [
              {'id': 1, 'name': 'Trà đá', 'price': 3000, 'category': 'drink'},
              {'id': 2, 'name': 'Nước sâm', 'price': 12000, 'category': 'drink'},
            ],
            'methods': [
              {'id': 2, 'name': 'Thẻ', 'cash': false},
            ],
          },
        ];
      case 'save_order':
        throw 'Mất mạng'; // màn hình này chỉ thử chuyển động
      case 'settle':
        checkouts.add(values);
        await hold?.future;
        return {'number': 'POS/1', 'total': values['received'], 'lines': []};
    }
    return [];
  }
}

Widget app(Widget home, {bool still = false}) => MaterialApp(
  theme: buildAppTheme(),
  scrollBehavior: const AppScroll(),
  navigatorObservers: [DepthObserver()],
  builder: (context, child) => MediaQuery(
    data: MediaQuery.of(context).copyWith(disableAnimations: still),
    child: child!,
  ),
  home: home,
);

void main() {
  void phone(WidgetTester tester) {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 800);
    addTearDown(tester.view.reset);
  }

  final bar = find.text('Xem đơn & thanh toán');
  final header = find.text('Đơn · Mang về');

  Future<_Api> sell(WidgetTester tester, {bool still = false}) async {
    phone(tester);
    final api = _Api();
    await tester.pumpWidget(app(SellPage(api: api, storage: _Store(), draftStore: DraftStore.memory()), still: still));
    await tester.pumpAndSettle();
    return api;
  }

  testWidgets('Bấm món liên tục khi hiệu ứng đang chạy vẫn nhận đủ', (tester) async {
    await sell(tester);
    for (int i = 0; i < 6; i++) {
      await tester.tap(find.text('Trà đá'));
      await tester.pump(const Duration(milliseconds: 40));
    }
    await tester.pumpAndSettle();
    expect(find.text('18.000 ₫'), findsOneWidget);
    await tester.tap(bar);
    await tester.pumpAndSettle();
    expect(find.text('Thanh toán 18.000 ₫'), findsOneWidget);
  });

  testWidgets('Giỏ dính theo ngón tay, kéo ngược thì trả về, hất lên thì mở', (tester) async {
    await sell(tester);
    await tester.tap(find.text('Trà đá'));
    await tester.pumpAndSettle();
    final finger = await tester.startGesture(tester.getCenter(bar));
    await finger.moveBy(const Offset(0, -40));
    await finger.moveBy(const Offset(0, -200));
    await tester.pump();
    final high = tester.getTopLeft(header).dy;
    await finger.moveBy(const Offset(0, 100));
    await tester.pump();
    expect(tester.getTopLeft(header).dy, closeTo(high + 100, 1));
    await tester.pump(const Duration(milliseconds: 300)); // giữ yên rồi thả ở mức thấp
    await finger.up();
    await tester.pumpAndSettle();
    expect(header, findsNothing);

    await tester.fling(bar, const Offset(0, -160), 1800);
    await tester.pumpAndSettle();
    expect(header, findsOneWidget);
    expect(tester.getTopLeft(header).dy, lessThan(60));
    // trang phía sau lùi lại
    expect(tester.getSize(find.byType(SellPage)).width, 390);

    // kéo đầu giỏ xuống rồi đổi ý, sau đó kéo hẳn
    final close = await tester.startGesture(tester.getCenter(header));
    await close.moveBy(const Offset(0, 30));
    await close.moveBy(const Offset(0, 260));
    await tester.pump();
    await close.moveBy(const Offset(0, -240));
    await tester.pump(const Duration(milliseconds: 300));
    await close.up();
    await tester.pumpAndSettle();
    expect(header, findsOneWidget);
    await tester.fling(header, const Offset(0, 200), 1800);
    await tester.pumpAndSettle();
    expect(header, findsNothing);
    expect(bar, findsOneWidget);
  });

  testWidgets('Đang gửi thanh toán thì không kéo đóng được giỏ; xong thì rung một lần', (tester) async {
    final buzz = <Object?>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (c) async {
      if (c.method == 'HapticFeedback.vibrate') buzz.add(c.arguments);
      return null;
    });
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    final api = await sell(tester);
    api.hold = Completer();
    await tester.tap(find.text('Nước sâm'));
    await tester.pumpAndSettle();
    await tester.tap(bar);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Thanh toán 12.000 ₫'));
    await tester.pump();
    await tester.fling(header, const Offset(0, 300), 2000);
    await tester.pumpAndSettle();
    expect(header, findsOneWidget);
    expect(buzz, isEmpty);
    api.hold!.complete();
    await tester.pumpAndSettle();
    expect(find.text('Đã thanh toán'), findsOneWidget);
    expect(api.checkouts, hasLength(1));
    expect(buzz, hasLength(1));
  });

  testWidgets('Vuốt xóa món, hoàn tác về đúng chỗ', (tester) async {
    final api = await sell(tester);
    await tester.tap(find.text('Trà đá'));
    await tester.tap(find.text('Nước sâm'));
    await tester.pumpAndSettle();
    await tester.tap(bar);
    await tester.pumpAndSettle();
    final first = find.descendant(of: find.byType(Dismissible), matching: find.text('Trà đá'));
    await tester.drag(first, const Offset(-350, 0));
    await tester.pumpAndSettle();
    expect(find.text('Thanh toán 12.000 ₫'), findsOneWidget);
    await tester.tap(find.text('Hoàn tác'));
    await tester.pumpAndSettle();
    expect(find.text('Thanh toán 15.000 ₫'), findsOneWidget);
    await tester.tap(find.text('Thanh toán 15.000 ₫'));
    await tester.pumpAndSettle();
    expect([for (final l in (api.checkouts.single['changes'] as Map)['lines'] as List) l['id']], [1, 2]);
  });

  testWidgets('Giảm chuyển động: không chấm bay, giỏ vẫn mở và thanh toán được', (tester) async {
    await sell(tester, still: true);
    await tester.tap(find.text('Trà đá'));
    await tester.pump();
    expect(find.text('3.000 ₫'), findsNWidgets(2)); // giá món + tổng, không lăn số
    await tester.tap(bar);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Thanh toán 3.000 ₫'));
    await tester.pumpAndSettle();
    expect(find.text('Đã thanh toán'), findsOneWidget);
  });

  testWidgets('Trong trang sâu, vuốt mép chỉ lùi một trang; ở đầu module thì thoát', (tester) async {
    phone(tester);
    final nested = GlobalKey();
    await tester.pumpWidget(
      app(
        Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => ModulePage.open(context, _Api(), const {
                'name': 'Kho',
                'children': [
                  {'name': 'Mục A', 'children': []},
                  {'name': 'Mục B', 'children': []},
                ],
              }, from: const Rect.fromLTWH(40, 200, 52, 52)),
              child: const Text('Mở'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Mở'));
    await tester.pumpAndSettle();
    final inside = tester.element(find.text('Mục này chưa có nội dung.'));
    Navigator.of(inside).push(
      MaterialPageRoute(builder: (_) => Scaffold(key: nested, body: const Text('Trang sâu'))),
    );
    await tester.pumpAndSettle();
    await tester.dragFrom(const Offset(4, 400), const Offset(320, 0));
    await tester.pumpAndSettle();
    expect(find.text('Trang sâu'), findsNothing);
    expect(find.text('Mục này chưa có nội dung.'), findsOneWidget);
    await tester.dragFrom(const Offset(4, 400), const Offset(320, 0));
    await tester.pumpAndSettle();
    expect(find.text('Mục này chưa có nội dung.'), findsNothing);
    expect(find.text('Mở'), findsOneWidget);
  });
}
