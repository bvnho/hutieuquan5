import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hutieu_mobile/app/sell.dart';
import 'package:hutieu_mobile/app/shell.dart';
import 'package:hutieu_mobile/generic/module.dart';
import 'package:hutieu_mobile/odoo.dart';
import 'package:hutieu_mobile/sale.dart';
import 'package:hutieu_mobile/style.dart';
import 'package:hutieu_mobile/ui/ios.dart';

class _HeaderApi extends Odoo {
  _HeaderApi() : super(Uri.https('odoo.example'));

  @override
  Future<dynamic> rpc(String path, RowData params) async =>
      switch (params['method']) {
        'mobile_today' => {
          'me': {
            'user': {'name': 'Administrator'},
          },
          'cards': [],
        },
        'mobile_menus' => [],
        _ => throw UnsupportedError('${params['method']}'),
      };

  @override
  Future<dynamic> pos(String action, [RowData values = const {}]) async =>
      switch (action) {
        'attendance' => <String, dynamic>{},
        'counters' => [
          {'id': 1, 'name': 'Quầy chính', 'state': 'opened'},
        ],
        'tables' => [],
        'orders' => {
          'count': 1,
          'total': 125000,
          'orders': [
            {
              'number': 'POS/0001',
              'time': '11:00',
              'table': 'Bàn 1',
              'employee': 'Lê Văn Hùng',
              'lines': [
                {
                  'name': 'Hủ tiếu sườn hầm, thêm trứng cút',
                  'qty': 1,
                  'note': 'Không hành',
                  'total': 125000,
                },
              ],
              'note': '',
              'total': 125000,
              'paid': 150000,
              'change': 25000,
              'methods': 'Tiền mặt',
            },
          ],
        },
        _ => throw UnsupportedError(action),
      };
}

class _EmptySale extends PendingSale {
  _EmptySale() : super(File('unused-tab-header-test.json'));

  @override
  Future<RowData?> read() async => null;
}

void main() {
  testWidgets(
    'POS receipt keeps Vietnamese text and amounts in the receipt font',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 640);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final api = _HeaderApi();
      addTearDown(api.close);
      await tester.pumpWidget(
        MaterialApp(
          home: SellPage(api: api, storage: _EmptySale()),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Đơn hôm nay'));
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('Hủ tiếu sườn hầm'));
      await tester.pumpAndSettle();

      final sheet = find.byType(BottomSheet);
      final item = find.descendant(
        of: sheet,
        matching: find.text('Hủ tiếu sườn hầm, thêm trứng cút'),
      );
      final total = find
          .descendant(of: sheet, matching: find.text(money(125000)))
          .last;
      expect(
        DefaultTextStyle.of(tester.element(item)).style.fontFamily,
        'ReceiptRoboto',
      );
      expect(
        tester.getTopLeft(total).dx,
        greaterThan(tester.getTopLeft(item).dx),
      );
      expect(
        find.descendant(of: sheet, matching: find.text('Tiền thối')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('Main tabs align their large title under the status bar', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPadding);

    final api = _HeaderApi();
    addTearDown(api.close);
    final pages = [
      ('Chào Administrator', TodayPage(api: api, onOpenTab: (_) {})),
      ('Bán hàng', SellPage(api: api, storage: _EmptySale())),
      ('Bếp', KitchenPage(api: api, me: const {})),
      ('Ứng dụng', AppsPage(api: api)),
      ('Tôi', MePage(api: api, me: const {}, onLogout: () {})),
    ];

    for (final top in [24.0, 47.0]) {
      tester.view.padding = FakeViewPadding(top: top);
      for (final (title, page) in pages) {
        await tester.pumpWidget(
          MaterialApp(key: ValueKey(title), theme: buildAppTheme(), home: page),
        );
        await tester.pumpAndSettle();
        final text = find.text(title);
        expect(tester.getCenter(text).dy, closeTo(top + MainTabAppBar.barHeight / 2, .6), reason: title);
        expect(tester.getTopLeft(text).dx, 16, reason: title);
        expect(tester.widget<Text>(text).style!.fontSize, 28, reason: title);
        if (page is SellPage) {
          expect(
            tester.getTopLeft(find.text('Gọi món')).dy,
            greaterThan(top + MainTabAppBar.barHeight),
          );
        }
      }
    }
  });
}
