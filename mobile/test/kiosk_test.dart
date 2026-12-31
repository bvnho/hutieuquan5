import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hutieu_mobile/app/kiosk.dart';
import 'package:hutieu_mobile/generic/ui_api.dart';
import 'package:hutieu_mobile/odoo.dart';
import 'package:hutieu_mobile/ui/ios.dart';

import 'fonts.dart';

class _Kiosk extends Odoo {
  _Kiosk() : super(Uri.parse('https://test.invalid'));
  final checks = <RowData>[];
  @override
  Future<dynamic> rpc(String path, Map<String, dynamic> params) async {
    if (params['method'] == 'mobile_kiosk_check') {
      checks.add(params);
      return {'in': true, 'name': 'Lan', 'hours_today': 0};
    }
    return {
      'use_pin': true,
      'employees': [
        {'id': 1, 'name': 'Nguyễn Phan Thiên Phát', 'in': true, 'has_pin': false},
        {'id': 2, 'name': 'Lan', 'in': false, 'has_pin': true},
      ],
    };
  }
}

void main() {
  setUpAll(loadAppFonts);

  test('Số lẻ giữ dấu trừ và làm tròn đúng', () {
    expect(
      [-0.5, -0.25, -0.01, 0.5, -1.5, -1234.5, 1234.56, 0.999, -0.999, 0.004, -0.004, 0, -12, 1000000, 9.5].map(fmtNum),
      ['-0,5', '-0,25', '-0,01', '0,5', '-1,5', '-1.234,5', '1.234,56', '1', '-1', '0', '0', '0', '-12', '1.000.000', '9,5'],
    );
  });

  testWidgets('Bật PIN: người chưa có PIN được báo ngay, không chấm', (tester) async {
    final api = _Kiosk();
    await tester.pumpWidget(MaterialApp(theme: buildAppTheme(), home: KioskPage(api: api)));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Nguyễn Phan Thiên Phát'));
    await tester.pumpAndSettle();
    expect(find.textContaining('chưa có mã PIN'), findsOneWidget);
    expect(api.checks, isEmpty);
  });

  for (final (width, scale) in [(360.0, 1.0), (412.0, 1.0), (412.0, 1.3), (360.0, 2.0)]) {
    testWidgets('Ô nhân viên không tràn, không cắt chữ, màn hình $width, cỡ chữ $scale', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(width, 780);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: buildAppTheme(),
          home: MediaQuery(
            data: MediaQueryData(size: Size(width, 780), textScaler: TextScaler.linear(scale)),
            child: KioskPage(api: _Kiosk()),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('● Trong ca'), findsOneWidget);
      for (final chu in ['Nguyễn Phan Thiên Phát', '● Trong ca', 'Ngoài ca']) {
        final o = tester.renderObject<RenderParagraph>(find.descendant(of: find.text(chu), matching: find.byType(RichText)));
        expect(o.didExceedMaxLines, isFalse, reason: '"$chu" bị cắt');
      }
    });
  }
}
