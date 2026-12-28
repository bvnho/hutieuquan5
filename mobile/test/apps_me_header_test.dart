import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hutieu_mobile/app/shell.dart';
import 'package:hutieu_mobile/generic/module.dart';
import 'package:hutieu_mobile/odoo.dart';
import 'package:hutieu_mobile/ui/ios.dart';

import 'fonts.dart';

class _Api extends Odoo {
  _Api({int branches = 2}) : super(Uri.https('odoo.example')) {
    companies = [
      for (int i = 0; i < branches; i++) {'id': 6 + i, 'name': 'Chi nhánh Quận ${i == 0 ? 8 : 5}'},
    ];
    companyId = branches == 0 ? null : 6;
  }
  @override
  Future<dynamic> rpc(String path, RowData params) async => switch (params['method']) {
    'mobile_menus' => [
      for (int i = 0; i < 40; i++) {'id': i, 'name': 'Mục $i', 'xmlid': 'x.$i', 'children': []},
    ],
    _ => false,
  };
}

const me = {
  'user': {'name': 'Nguyễn Thị Lan', 'login': 'lan'},
  'roles': {'manager': true, 'cashier': true},
  'employee': {'job': 'Trưởng ca', 'department': ''},
  'hours_week': 12,
};

void main() {
  setUpAll(loadAppFonts);
  late List<String> taps;

  Future<void> show(WidgetTester tester, Widget page, {double scale = 1, Size size = const Size(360, 640)}) async {
    taps = [];
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    tester.view.padding = const FakeViewPadding(top: 24);
    tester.platformDispatcher.textScaleFactorTestValue = scale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: HomeBar(
          branch: 'Chi nhánh Quận 8',
          user: 'Nguyễn Thị Lan',
          onBranch: () => taps.add('branch'),
          child: page,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('Ứng dụng: ô tìm và chi nhánh cùng một hàng trên thanh, không có tiêu đề lớn', (tester) async {
    await show(tester, AppsPage(api: _Api()));
    final field = tester.getRect(find.byType(TextField)), branch = tester.getRect(find.text('Quận 8'));
    expect(field.center.dy, closeTo(branch.center.dy, 1));
    expect(field.right, lessThan(branch.left));
    expect(field.bottom, lessThan(24 + 60));
    expect(find.text('Ứng dụng'), findsNothing);
    await tester.tap(find.text('Quận 8'));
    expect(taps, ['branch']);
  });

  testWidgets('Ứng dụng: cuộn xuống vẫn tìm được ngay', (tester) async {
    await show(tester, AppsPage(api: _Api()));
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -400));
    await tester.pumpAndSettle();
    expect(find.byType(TextField).hitTestable(), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'Mục 39');
    await tester.pumpAndSettle();
    expect(find.text('Mục 39').hitTestable(), findsWidgets);
    expect(find.text('Mục 1'), findsNothing);
  });

  testWidgets('Ứng dụng: đang gõ mà cuộn thì chữ đã gõ còn nguyên', (tester) async {
    await show(tester, AppsPage(api: _Api()));
    await tester.enterText(find.byType(TextField), 'Mục');
    await tester.pumpAndSettle();
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -300));
    await tester.pumpAndSettle();
    expect(tester.widget<EditableText>(find.byType(EditableText)).controller.text, 'Mục');
  });

  testWidgets('Tôi: tên và vai trò nằm trên thanh, chi nhánh là dòng đầu bấm để đổi', (tester) async {
    await show(tester, MePage(api: _Api(), me: me, onLogout: () {}));
    expect(find.text('Tôi'), findsNothing);
    expect(tester.getTopLeft(find.text('Nguyễn Thị Lan')).dy, lessThan(24 + 40));
    expect(find.text('Trưởng ca · Quản lý, Thu ngân'), findsOneWidget);
    final branch = tester.getTopLeft(find.text('Chi nhánh')).dy;
    expect(branch, lessThan(tester.getTopLeft(find.text('Giờ làm tuần này')).dy));
    expect(find.text('Quận 8'), findsOneWidget); // không lặp chi nhánh ở nơi khác
    await tester.tap(find.text('Chi nhánh'));
    await tester.pumpAndSettle();
    expect(find.text('Chi nhánh Quận 5'), findsOneWidget); // bảng chọn chi nhánh
  });

  testWidgets('Tôi: chỉ một chi nhánh thì hiện tên, không mời đổi', (tester) async {
    await show(tester, MePage(api: _Api(branches: 1), me: me, onLogout: () {}));
    expect(find.text('Quận 8'), findsOneWidget);
    await tester.tap(find.text('Chi nhánh'));
    await tester.pumpAndSettle();
    expect(find.byType(BottomSheet), findsNothing);
  });

  testWidgets('Tôi: cuộn xuống vẫn thấy tên trên thanh thu gọn', (tester) async {
    await show(tester, MePage(api: _Api(), me: me, onLogout: () {}), size: const Size(360, 400));
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -200));
    await tester.pumpAndSettle();
    expect(tester.getCenter(find.text('Nguyễn Thị Lan')).dy, closeTo(24 + MainTabAppBar.rowHeight / 2, 2));
  });

  for (final scale in [1.6, 2.0]) {
    testWidgets('Chữ hệ thống x$scale không tràn, tên không đè vai trò', (tester) async {
      await show(tester, AppsPage(api: _Api()), scale: scale, size: const Size(320, 640));
      expect(tester.takeException(), isNull);
      expect(tester.getSize(find.byType(TextField)).width, greaterThan(120));
      await show(tester, MePage(api: _Api(), me: me, onLogout: () {}), scale: scale, size: const Size(320, 640));
      expect(tester.takeException(), isNull);
      expect(
        tester.getRect(find.text('Nguyễn Thị Lan')).bottom,
        lessThanOrEqualTo(tester.getRect(find.text('Trưởng ca · Quản lý, Thu ngân')).top + 1),
      );
    });
  }
}
