import 'package:flutter/cupertino.dart' show CupertinoSlidingSegmentedControl;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hutieu_mobile/app/shell.dart';
import 'package:hutieu_mobile/generic/module.dart';
import 'package:hutieu_mobile/generic/ui_api.dart';
import 'package:hutieu_mobile/main.dart';
import 'package:hutieu_mobile/odoo.dart';
import 'package:hutieu_mobile/ui/ios.dart';

import 'no_vault.dart';

class _Api extends Odoo {
  _Api() : super(Uri.https('odoo.example'));
  @override
  Future<dynamic> rpc(String path, RowData params) async => switch (params['method']) {
    'mobile_me' => {
      'user': {'name': 'Phạm Thị Lan', 'login': 'quanly'},
      'roles': {'kitchen': false},
    },
    'mobile_today' => {
      'me': {
        'user': {'name': 'Phạm Thị Lan'},
      },
      'cards': [
        for (int i = 0; i < 12; i++) {'title': 'Việc $i', 'value': 'Giá trị $i', 'lines': []},
      ],
    },
    _ => [],
  };
  @override
  Future<dynamic> pos(String action, [RowData values = const {}]) async => <String, dynamic>{};
}

Widget app(Widget home, {double scale = 1, bool still = false}) => MaterialApp(
  theme: buildAppTheme(),
  builder: (context, child) => MediaQuery(
    data: MediaQuery.of(context).copyWith(
      textScaler: TextScaler.linear(scale),
      disableAnimations: still,
    ),
    child: child!,
  ),
  home: home,
);

void main() {
  void phone(WidgetTester tester, [Size size = const Size(360, 760)]) {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    addTearDown(tester.view.reset);
  }

  testWidgets('Tiêu đề lớn thu nhỏ theo ngón tay và trở lại khi kéo về', (tester) async {
    phone(tester);
    await tester.pumpWidget(app(HomeShell(api: _Api(), onLogout: () {})));
    await tester.pumpAndSettle();
    final title = find.text('Hôm nay').first;
    double size() => tester.widget<Text>(title).style!.fontSize!;
    expect(size(), 24);
    final finger = await tester.startGesture(const Offset(180, 500));
    await finger.moveBy(const Offset(0, -30));
    await finger.moveBy(const Offset(0, -200));
    await tester.pump();
    expect(size(), 17);
    expect(tester.getCenter(title).dx, closeTo(180, 1)); // về giữa
    await finger.moveBy(const Offset(0, 230)); // chưa nhả tay, đảo chiều
    await tester.pump();
    expect(size(), 24);
    await finger.up();
    await tester.pumpAndSettle();
  });

  testWidgets('Dòng cuối không bị thanh tab che', (tester) async {
    phone(tester);
    await tester.pumpWidget(app(HomeShell(api: _Api(), onLogout: () {})));
    await tester.pumpAndSettle();
    await tester.drag(find.byType(CustomScrollView).first, const Offset(0, -4000));
    await tester.pumpAndSettle();
    expect(
      tester.getBottomLeft(find.text('Giá trị 11')).dy,
      lessThan(tester.getTopLeft(find.byType(NavigationBar)).dy),
    );
  });

  for (final platform in [TargetPlatform.android, TargetPlatform.iOS]) {
    testWidgets('Vuốt mép trái thoát module (${platform.name})', (tester) async {
      phone(tester);
      final api = _Api();
      await tester.pumpWidget(
        app(
          Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => ModulePage.open(context, api, const {
                  'name': 'Kho',
                  'children': [
                    {
                      'name': 'Sản phẩm',
                      'children': [
                        {'name': 'Nguyên liệu', 'action': 5},
                      ],
                    },
                    {'name': 'Báo cáo', 'children': []},
                  ],
                }),
                child: const Text('Mở'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Mở'));
      await tester.pumpAndSettle();
      expect(find.text('Nguyên liệu'), findsOneWidget);
      // kéo nửa chừng rồi đảo lại: vẫn ở module
      final finger = await tester.startGesture(const Offset(4, 400));
      await finger.moveBy(const Offset(120, 0));
      await tester.pump();
      await finger.moveBy(const Offset(-118, 0));
      await finger.up();
      await tester.pumpAndSettle();
      expect(find.text('Nguyên liệu'), findsOneWidget);
      await tester.dragFrom(const Offset(4, 400), const Offset(300, 0));
      await tester.pumpAndSettle();
      expect(find.text('Nguyên liệu'), findsNothing);
      expect(find.text('Mở'), findsOneWidget);
    }, variant: TargetPlatformVariant.only(platform));
  }

  for (final scale in [1.0, 1.6, 2.0]) {
    testWidgets('Cỡ chữ hệ thống x$scale không tràn', (tester) async {
      phone(tester, const Size(340, 640));
      await tester.pumpWidget(app(const Shop(vault: NoVault()), scale: scale));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(app(HomeShell(api: _Api(), onLogout: () {}), scale: scale));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.tap(find.text('Tôi'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('Đăng xuất'),
        120,
        scrollable: find.byType(Scrollable).hitTestable().first,
      );
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('Đăng nhập: phần máy chủ đóng mở được', (tester) async {
    phone(tester);
    await tester.pumpWidget(app(const Shop(vault: NoVault())));
    await tester.pumpAndSettle(); // xem máy có nhớ đăng nhập không
    expect(find.byType(TextField), findsNWidgets(2));
    await tester.tap(find.text('Máy chủ'));
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsNWidgets(4));
  });

  testWidgets('Chạm là thu nhẹ, cuộn đi thì trả lại; giảm chuyển động thì đứng yên', (tester) async {
    Widget panel(bool still) => app(Scaffold(body: Panel(onTap: () {}, child: const Text('Thẻ'))), still: still);
    await tester.pumpWidget(panel(false));
    double scale() => tester.widget<AnimatedScale>(find.byType(AnimatedScale)).scale;
    final finger = await tester.startGesture(tester.getCenter(find.text('Thẻ')));
    await tester.pump();
    expect(scale(), .97);
    await finger.moveBy(const Offset(0, 30));
    await tester.pump();
    expect(scale(), 1);
    await finger.up();
    await tester.pumpWidget(panel(true));
    expect(find.byType(AnimatedScale), findsNothing);
  });

  testWidgets('Thanh chọn: chạm được và báo đúng mục', (tester) async {
    int value = 0;
    await tester.pumpWidget(
      app(
        Scaffold(
          body: StatefulBuilder(
            builder: (_, set) => SlidingSegments(
              labels: const ['Gọi món', 'Đơn hôm nay', 'Ca'],
              selected: value,
              onChanged: (v) => set(() => value = v),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Ca'));
    await tester.pumpAndSettle();
    expect(value, 2);
    expect(tester.getSize(find.byType(CupertinoSlidingSegmentedControl<int>)).height, greaterThanOrEqualTo(40));
  });
}
