import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hutieu_mobile/app/sell.dart';
import 'package:hutieu_mobile/app/shell.dart';
import 'package:hutieu_mobile/drafts.dart';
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
        'tables' || 'open_orders' => [],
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
          home: SellPage(api: api, storage: _EmptySale(), draftStore: DraftStore.memory()),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Đơn'));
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
      ('Hôm nay', TodayPage(api: api, onOpenTab: (_) {})),
      ('Bán hàng', SellPage(api: api, storage: _EmptySale(), draftStore: DraftStore.memory())),
      ('Bếp', KitchenPage(api: api, me: const {})),
    ];

    for (final top in [24.0, 47.0]) {
      tester.view.padding = FakeViewPadding(top: top);
      for (final (title, page) in pages) {
        await tester.pumpWidget(
          MaterialApp(key: ValueKey(title), theme: buildAppTheme(), home: page),
        );
        await tester.pumpAndSettle();
        final text = find.text(title);
        // hàng trên: chi nhánh và nút; tiêu đề nằm ngay dưới
        expect(
          tester.getCenter(text).dy,
          closeTo(top + MainTabAppBar.rowHeight + MainTabAppBar.titleHeight / 2, .6),
          reason: title,
        );
        expect(tester.getTopLeft(text).dx, 16, reason: title);
        expect(tester.widget<Text>(text).style!.fontSize, 24, reason: title);
        if (page is SellPage) {
          expect(
            tester.getTopLeft(find.text('Gọi món')).dy,
            greaterThan(top + MainTabAppBar.barHeight),
          );
        }
      }
    }
  });

  group('Hàng chi nhánh', () {
    final page = MaterialApp(
      theme: buildAppTheme(),
      home: const SizedBox(),
    );
    Future<void> show(WidgetTester tester, HomeBar Function(Widget) bar) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(360, 700);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: page.theme,
          home: bar(
            LargeTitlePage(
              title: 'Hôm nay',
              actions: [IconButton(tooltip: 'Tải lại', onPressed: () {}, icon: const Icon(Icons.refresh))],
              slivers: [SliverList.list(children: [for (int i = 0; i < 40; i++) Text('Dòng $i')])],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('Bấm tên chi nhánh để đổi, bấm ảnh chữ để vào Tôi', (tester) async {
      final taps = <String>[];
      await show(
        tester,
        (child) => HomeBar(
          branch: 'Chi nhánh Quận 8',
          user: 'Quản lý',
          onBranch: () => taps.add('branch'),
          onProfile: () => taps.add('me'),
          child: child,
        ),
      );
      await tester.tap(find.text('Quận 8'));
      await tester.tap(find.text('Q'));
      expect(taps, ['branch', 'me']);
      expect(find.byIcon(Icons.expand_more), findsOneWidget);
      // hàng chi nhánh nằm trên tiêu đề
      expect(tester.getCenter(find.text('Quận 8')).dy, lessThan(tester.getCenter(find.text('Hôm nay')).dy));
    });

    testWidgets('Chỉ có một chi nhánh thì không mời bấm đổi', (tester) async {
      await show(tester, (child) => HomeBar(branch: 'Chi nhánh Quận 8', user: 'Lan', child: child));
      expect(find.text('Quận 8'), findsOneWidget);
      expect(find.byIcon(Icons.expand_more), findsNothing);
    });

    testWidgets('Cuộn xuống: tiêu đề vào giữa thanh, ô chi nhánh nhường chỗ', (tester) async {
      await show(tester, (child) => HomeBar(branch: 'Chi nhánh Quận 8', user: 'Lan', onBranch: () {}, child: child));
      await tester.drag(find.byType(CustomScrollView), const Offset(0, -300));
      await tester.pumpAndSettle();
      expect(tester.getCenter(find.text('Hôm nay')).dx, closeTo(180, 1));
      expect(tester.getCenter(find.text('Hôm nay')).dy, closeTo(MainTabAppBar.rowHeight / 2, 1));
      expect(find.text('Quận 8').hitTestable(), findsNothing);
    });

    testWidgets('Chữ hệ thống to gấp đôi vẫn không tràn', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await show(
        tester,
        (child) => HomeBar(
          branch: 'Chi nhánh Phú Mỹ Hưng Quận 7 nối dài',
          user: 'Lan',
          onBranch: () {},
          onProfile: () {},
          child: child,
        ),
      );
      expect(tester.takeException(), isNull);
    });
  });
}
