import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hutieu_mobile/main.dart';
import 'package:hutieu_mobile/odoo.dart';
import 'package:hutieu_mobile/ui/ios.dart';
import 'package:hutieu_mobile/vault.dart';

class _Vault implements LoginVault {
  _Vault({this.saved, this.available = true, this.opens = true});
  String? saved;
  final bool available;
  bool opens;
  int asked = 0;
  @override
  Future<bool> canLock() async => available;
  @override
  Future<String?> read() async => saved;
  @override
  Future<void> write(String value) async => saved = value;
  @override
  Future<void> clear() async => saved = null;
  @override
  Future<bool> unlock() async {
    asked++;
    return opens;
  }
}

/// Odoo giả: chỉ trả lời đăng nhập và đọc lại phiên.
class _Server extends Odoo {
  _Server(super.server, {this.expired = false, this.offline = false});
  final bool expired, offline;
  final paths = <String>[];

  static const info = {
    'uid': 7,
    'name': 'Lan',
    'user_context': {'lang': 'vi_VN', 'uid': 7},
    'user_companies': {
      'current_company': 6,
      'allowed_companies': {
        '6': {'id': 6, 'name': 'Chi nhánh Quận 5'},
        '7': {'id': 7, 'name': 'Chi nhánh Quận 8'},
      },
    },
  };

  @override
  Future<WebSocket> connectBus() => throw const SocketException('Bản thử không có mạng');

  @override
  Future<dynamic> rpc(String path, RowData params) async {
    paths.add(path);
    if (offline) throw 'Không thể kết nối Odoo. Kiểm tra địa chỉ và mạng.';
    if (path == 'session/get_session_info') {
      if (expired) throw const SessionExpired();
      return info;
    }
    if (path == 'session/authenticate') {
      setSession(Cookie('session_id', 'phien-moi'));
      return info;
    }
    // các lệnh gọi sau đăng nhập không thuộc bài kiểm tra này
    throw 'Chưa hỗ trợ trong bản thử';
  }
}

String saved({int company = 7}) => jsonEncode({
  'server': 'https://odoo.example',
  'db': 'hutieu',
  'login': 'quanly',
  'session': 'phien-cu',
  'company': company,
});

void main() {
  late List<_Server> servers;
  Future<void> show(WidgetTester tester, _Vault vault, {bool expired = false, bool offline = false}) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.reset);
    servers = [];
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: Shop(
          vault: vault,
          connect: (uri) {
            final s = _Server(uri, expired: expired, offline: offline);
            servers.add(s);
            return s;
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Finder field(String label) => find.widgetWithText(TextField, label);
  Future<void> signIn(WidgetTester tester) async {
    if (field('Địa chỉ Odoo').evaluate().isEmpty) {
      await tester.tap(find.text('Máy chủ'));
      await tester.pumpAndSettle();
    }
    await tester.enterText(field('Địa chỉ Odoo'), 'https://odoo.example');
    await tester.enterText(field('Cơ sở dữ liệu'), 'hutieu');
    await tester.enterText(field('Tài khoản'), 'quanly');
    await tester.enterText(field('Mật khẩu'), 'bi-mat-123');
    await tester.ensureVisible(find.widgetWithText(FilledButton, 'Đăng nhập'));
    await tester.tap(find.widgetWithText(FilledButton, 'Đăng nhập'));
    await tester.pumpAndSettle();
  }

  testWidgets('Đăng nhập xong thì nhớ phiên, không lưu mật khẩu', (tester) async {
    final vault = _Vault();
    await show(tester, vault);
    expect(vault.asked, 0);
    await signIn(tester);
    final data = jsonDecode(vault.saved!) as Map;
    expect(data['session'], 'phien-moi');
    expect(data['login'], 'quanly');
    expect(vault.saved, isNot(contains('bi-mat-123')));
  });

  testWidgets('Tắt "Nhớ đăng nhập" thì không lưu gì', (tester) async {
    final vault = _Vault();
    await show(tester, vault);
    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    await signIn(tester);
    expect(vault.saved, isNull);
  });

  testWidgets('Máy không đặt khóa màn hình thì không mời nhớ đăng nhập', (tester) async {
    final vault = _Vault(available: false);
    await show(tester, vault);
    expect(find.byType(Switch), findsNothing);
    await signIn(tester);
    expect(vault.saved, isNull);
  });

  testWidgets('Mở lại app: mở khóa là vào thẳng, đúng chi nhánh đang dùng', (tester) async {
    final vault = _Vault(saved: saved());
    await show(tester, vault);
    expect(vault.asked, 1);
    expect(find.text('Mật khẩu'), findsNothing);
    expect(servers.single.paths.first, 'session/get_session_info');
    expect(servers.single.companyId, 7);
    expect(servers.single.cookie!.value, 'phien-cu');
  });

  testWidgets('Không mở khóa được thì không vào, vẫn thử lại được', (tester) async {
    final vault = _Vault(saved: saved(), opens: false);
    await show(tester, vault);
    expect(servers, isEmpty);
    expect(field('Mật khẩu'), findsOneWidget);
    vault.opens = true;
    await tester.tap(find.text('Mở khóa để vào'));
    await tester.pumpAndSettle();
    expect(field('Mật khẩu'), findsNothing);
  });

  testWidgets('Phiên hết hạn: báo rõ, điền sẵn tài khoản, bỏ phiên cũ', (tester) async {
    final vault = _Vault(saved: saved());
    await show(tester, vault, expired: true);
    expect(find.textContaining('hết hạn'), findsOneWidget);
    expect(tester.widget<TextField>(field('Tài khoản')).controller!.text, 'quanly');
    expect(vault.saved, isNull);
  });

  testWidgets('Mất mạng lúc mở app: giữ phiên để thử lại', (tester) async {
    final vault = _Vault(saved: saved());
    await show(tester, vault, offline: true);
    expect(find.textContaining('Không thể kết nối'), findsOneWidget);
    expect(vault.saved, isNotNull);
    expect(find.text('Mở khóa để vào'), findsOneWidget);
  });

  testWidgets('Odoo đổi mã phiên thì lưu mã mới', (tester) async {
    final vault = _Vault(saved: saved());
    await show(tester, vault);
    servers.single.setSession(Cookie('session_id', 'phien-xoay'));
    await tester.pumpAndSettle();
    expect(jsonDecode(vault.saved!)['session'], 'phien-xoay');
    servers.single.switchCompany(6);
    await tester.pumpAndSettle();
    expect(jsonDecode(vault.saved!)['company'], 6);
  });
}
