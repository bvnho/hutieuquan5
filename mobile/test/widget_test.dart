import 'package:hutieu_mobile/style.dart';
import 'package:flutter/material.dart';

import 'package:flutter_test/flutter_test.dart';
import 'package:hutieu_mobile/main.dart';
import 'package:hutieu_mobile/odoo.dart';

import 'no_vault.dart';

void main() {
  test('VND', () => expect(money(-1234567), '-1.234.567 ₫'));
  test(
    'HTTPS',
    () => expect(
      () => Odoo(Uri.parse('http://example.org')),
      throwsA(isA<String>()),
    ),
  );
  testWidgets('Login validation', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: Shop(vault: NoVault())));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Đăng nhập'));
    await tester.pump();
    expect(find.text('Vui lòng nhập đủ thông tin.'), findsOneWidget);
  });
}
