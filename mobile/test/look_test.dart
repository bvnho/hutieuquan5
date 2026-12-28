import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hutieu_mobile/app/receipt.dart';
import 'package:hutieu_mobile/app/shell.dart';
import 'package:hutieu_mobile/generic/app_catalog.dart';
import 'package:hutieu_mobile/generic/module.dart';
import 'package:hutieu_mobile/generic/ui_api.dart';
import 'package:hutieu_mobile/main.dart';
import 'package:hutieu_mobile/odoo.dart';
import 'package:hutieu_mobile/prefs.dart';
import 'package:hutieu_mobile/style.dart';
import 'package:hutieu_mobile/ui/appearance.dart';
import 'package:hutieu_mobile/ui/ios.dart';

import 'fonts.dart';
import 'no_vault.dart';

const names = ['Thảo luận', 'Quán hủ tiếu', 'Lịch', 'Tồn kho', 'Bảng lương', 'Hóa đơn'];

class _Api extends Odoo {
  _Api() : super(Uri.https('odoo.example')) {
    accountKey = 'acc';
  }
  @override
  Future<dynamic> rpc(String path, RowData params) async => switch (params['method']) {
    'mobile_me' => {
      'user': {'name': 'Lan', 'login': 'quanly'},
      'roles': {'kitchen': false},
    },
    'mobile_today' => {
      'me': {
        'user': {'name': 'Lan'},
      },
      'cards': [
        {'title': 'Nồi nước lèo', 'value': '20 lít', 'lines': ['Đã nấu xong']},
      ],
    },
    'mobile_menus' => [
      for (final n in names) {'id': n.hashCode, 'name': n, 'xmlid': 'x.$n', 'children': []},
    ],
    _ => [],
  };
  @override
  Future<dynamic> pos(String action, [RowData values = const {}]) async => {
    'employee': 'Lan',
    'checked_in': true,
    'since': '2026-12-24 01:00:00',
    'hours_today': 2,
  };
}

const receipt = {
  'number': 'POS/0001',
  'time': '11:00',
  'table': 'Bàn 1',
  'employee': 'Bình',
  'lines': [
    {'name': 'Hủ tiếu Nam Vang', 'qty': 2, 'note': 'ít hành', 'total': 110000},
  ],
  'total': 110000,
  'paid': 150000,
  'change': 40000,
  'methods': 'Tiền mặt',
};

void main() {
  setUpAll(loadAppFonts);
  setUp(() => Prefs.instance = Prefs.memory());
  tearDown(() => darkMode = false);

  void phone(WidgetTester tester, [Size size = const Size(360, 780)]) {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    addTearDown(tester.view.reset);
  }

  for (final mode in ['light', 'dark']) {
    testWidgets('Đủ tương phản chữ ở các màn hình chính ($mode)', (tester) async {
      phone(tester);
      Prefs.instance.appearance = mode;
      Future<void> check(Widget page, [String? tab]) async {
        await tester.pumpWidget(AppRoot(key: UniqueKey(), home: page));
        await tester.pumpAndSettle();
        if (tab != null) {
          await tester.tap(find.text(tab).last);
          await tester.pumpAndSettle();
        }
        expect(tester.takeException(), isNull);
        await expectLater(tester, meetsGuideline(textContrastGuideline));
      }

      await check(const Shop(vault: NoVault()));
      await check(HomeShell(api: _Api(), onLogout: () {}));
      await check(HomeShell(api: _Api(), onLogout: () {}), 'Tôi');
    });
  }

  double ratio(Color a, Color b) {
    final x = a.computeLuminance(), y = b.computeLuminance();
    return ((x > y ? x : y) + .05) / ((x > y ? y : x) + .05);
  }

  test('Từng cặp màu đạt 4,5:1 cho chữ, 3:1 cho viền và biểu tượng', () {
    for (final dark in [false, true]) {
      darkMode = dark;
      for (final bg in [brandSurface, brandCanvas]) {
        for (final (name, fg) in [
          ('chữ', brandText), ('chữ phụ', brandMuted), ('liên kết', odooPrimary), ('tiêu đề', brandNavy),
          ('thành công', successGreen), ('cảnh báo', warnOrange), ('lỗi', errorRed),
        ]) {
          expect(ratio(fg, bg), greaterThanOrEqualTo(4.5), reason: '$name, tối: $dark');
        }
        expect(ratio(controlBorder, bg), greaterThanOrEqualTo(3), reason: 'viền ô nhập, tối: $dark');
      }
      expect(ratio(odooPrimary, brandTint), greaterThanOrEqualTo(4.5));
      expect(ratio(brandText, brandSunken), greaterThanOrEqualTo(4.5));
    }
    for (final fill in [brandFill, successFill, warnFill, errorFill, navyInk]) {
      expect(ratio(Colors.white, fill), greaterThanOrEqualTo(4.5));
    }
    for (final g in AppGroup.values) {
      expect(ratio(Colors.white, g.top), greaterThanOrEqualTo(3), reason: g.label);
    }
  });

  testWidgets('Đổi sang nền tối ngay, vẫn ở đúng màn hình', (tester) async {
    phone(tester);
    await tester.pumpWidget(AppRoot(home: HomeShell(api: _Api(), onLogout: () {})));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Tôi'));
    await tester.pumpAndSettle();
    expect(darkMode, isFalse);
    final before = tester.widget<Text>(find.text('Đổi mật khẩu')).style!.color;
    await tester.tap(find.text('Giao diện'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Tối'));
    await tester.pumpAndSettle();
    expect(darkMode, isTrue);
    expect(Prefs.instance.appearance, 'dark');
    expect(tester.widget<Text>(find.text('Đổi mật khẩu')).style!.color, isNot(before));
    expect(Theme.of(tester.element(find.text('Đổi mật khẩu'))).brightness, Brightness.dark);
    expect(find.text('Đăng xuất'), findsOneWidget);
    // tiêu đề lớn ở đầu trang cũng phải đổi màu theo
    final title = find.descendant(of: find.byType(ProfileBar), matching: find.text('Lan'));
    expect(tester.widget<Text>(title).style!.color, brandNavy);
    await tester.tap(find.text('Hôm nay').last);
    await tester.pumpAndSettle();
    final today = find.descendant(of: find.byType(BarTitle), matching: find.text('Hôm nay'));
    expect(tester.widget<Text>(today).style!.color, brandNavy);
  });

  testWidgets('Theo điện thoại: máy chuyển tối thì app chuyển theo', (tester) async {
    addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.light;
    await tester.pumpWidget(const AppRoot(home: Shop(vault: NoVault())));
    expect(darkMode, isFalse);
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
    await tester.pumpAndSettle();
    expect(darkMode, isTrue);
  });

  testWidgets('Ứng dụng chia nhóm; ghim, bỏ ghim và tìm', (tester) async {
    phone(tester, const Size(360, 1400));
    Widget page() => MaterialApp(
      key: UniqueKey(),
      theme: buildAppTheme(),
      home: AppsPage(api: _Api()),
    );
    await tester.pumpWidget(page());
    await tester.pumpAndSettle();
    expect(find.text('Kho và sản xuất'), findsOneWidget);
    expect(find.text('Hay dùng'), findsNothing);
    await tester.longPress(find.text('Tồn kho'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ghim lên đầu'));
    await tester.pumpAndSettle();
    expect(find.text('Hay dùng'), findsOneWidget);
    expect(find.text('Tồn kho'), findsNWidgets(2));
    await tester.pumpWidget(page()); // mở lại vẫn còn
    await tester.pumpAndSettle();
    expect(find.text('Hay dùng'), findsOneWidget);
    await tester.longPress(find.text('Tồn kho').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Bỏ ghim'));
    await tester.pumpAndSettle();
    expect(find.text('Hay dùng'), findsNothing);
    await tester.enterText(find.byType(TextField), 'lương');
    await tester.pumpAndSettle();
    expect(find.byType(AppIcon), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'zzz');
    await tester.pumpAndSettle();
    expect(find.text('Không tìm thấy ứng dụng.'), findsOneWidget);
  });

  test('Biểu tượng nhận đúng nhóm, mục cụ thể thắng mục chung', () {
    expect(appLook('Quán hủ tiếu').group, AppGroup.sales);
    expect(appLook('POS').icon, Icons.point_of_sale);
    expect(appLook('Mua hàng').group, AppGroup.stock);
    expect(appLook('Lịch hẹn').icon, isNot(appLook('Lịch').icon));
    expect(appLook('Marketing qua SMS').icon, Icons.sms);
    expect(appLook('Module lạ').group, AppGroup.system);
  });

  testWidgets('Mọi chữ dùng phông tiếng Việt', (tester) async {
    phone(tester);
    for (final (page, tab) in <(Widget, String?)>[
      (const Shop(vault: NoVault()), null),
      (HomeShell(api: _Api(), onLogout: () {}), null),
      (HomeShell(api: _Api(), onLogout: () {}), 'Ứng dụng'),
      (HomeShell(api: _Api(), onLogout: () {}), 'Tôi'),
      (const Scaffold(body: ReceiptSheet(receipt: receipt)), null),
    ]) {
      await tester.pumpWidget(AppRoot(key: UniqueKey(), home: page));
      await tester.pumpAndSettle();
      if (tab != null) {
        await tester.tap(find.text(tab).last);
        await tester.pumpAndSettle();
      }
      for (final e in find.byType(RichText).evaluate()) {
        final span = (e.widget as RichText).text;
        final family = span.style?.fontFamily;
        if (family == 'MaterialIcons') continue;
        expect(family, appFont, reason: span.toPlainText());
        // dấu tiếng Việt nằm ở file phông riêng, thiếu là rơi về phông của máy
        expect(span.style?.fontFamilyFallback, containsAll(appFontParts), reason: span.toPlainText());
      }
    }
  });

  test('Inter lên đúng độ đậm, chữ có dấu cũng vậy', () {
    double width(String text, FontWeight weight) {
      final painter = TextPainter(
        text: TextSpan(
          text: text,
          style: TextStyle(fontFamily: appFont, fontFamilyFallback: appFontParts, fontSize: 40, fontWeight: weight),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      return painter.width;
    }

    for (final text in ['Hom nay', 'ếộợửỹạặ']) {
      final widths = [
        for (final w in [FontWeight.w400, FontWeight.w500, FontWeight.w600, FontWeight.w700]) width(text, w),
      ];
      expect(widths, orderedEquals([...widths]..sort()));
      expect(widths.toSet(), hasLength(4), reason: '$text $widths');
    }
  });

  testWidgets('Dùng ảnh gốc của Odoo, thiếu ảnh mới vẽ thay', (tester) async {
    final png = base64Encode(File('android/app/src/main/res/mipmap-mdpi/ic_launcher.png').readAsBytesSync());
    await tester.pumpWidget(
      MaterialApp(
        home: Row(
          children: [
            AppIcon(app: {'id': 1, 'name': 'Tồn kho', 'icon': 'data:image/png;base64,$png'}),
            const AppIcon(app: {'id': 2, 'name': 'Tồn kho', 'icon': false}),
          ],
        ),
      ),
    );
    expect(find.byType(Image), findsOneWidget);
    expect(find.byIcon(Icons.warehouse), findsOneWidget);
  });

  testWidgets('Hóa đơn chia sẻ ra ảnh PNG, tên file theo số đơn', (tester) async {
    phone(tester);
    String? name;
    List<int> bytes = [];
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: Scaffold(
          body: ReceiptSheet(
            receipt: receipt,
            share: (file, fileName, title, origin) async {
              name = fileName;
              bytes = await file.readAsBytes();
              expect(origin, isNotNull);
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      await tester.tap(find.text('Chia sẻ'));
      await Future<void>.delayed(const Duration(seconds: 1));
    });
    await tester.pumpAndSettle();
    expect(bytes.take(4), [0x89, 0x50, 0x4e, 0x47]);
    expect(name, 'hoa-don-POS-0001.png');
    expect(find.text('Chia sẻ'), findsOneWidget);
  });
}
