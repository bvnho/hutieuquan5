import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hutieu_mobile/app/shell.dart';
import 'package:hutieu_mobile/odoo.dart';

/// Odoo giả qua HTTP thật để kiểm tra đúng nội dung app gửi lên.
Future<(HttpServer, List<Map>)> fakeOdoo(Map companies) async {
  final server = await HttpServer.bind('127.0.0.1', 0);
  final calls = <Map>[];
  server.listen((request) async {
    final body = jsonDecode(await utf8.decoder.bind(request).join()) as Map;
    final login = request.uri.path.endsWith('authenticate');
    if (!login) calls.add(body['params'] as Map);
    request.response.cookies.add(Cookie('session_id', 'x'));
    request.response.headers.contentType = ContentType.json;
    request.response.write(jsonEncode({
      'jsonrpc': '2.0',
      'result': login
          ? {
              'uid': 7,
              'name': 'Lan',
              'user_context': {'lang': 'vi_VN'},
              'user_companies': {'current_company': 2, 'allowed_companies': companies},
            }
          : true,
    }));
    await request.response.close();
  });
  return (server, calls);
}

void main() {
  // testWidgets chặn HTTP thật; test này cần gọi máy chủ giả trên chính máy.
  setUp(() => HttpOverrides.global = null);
  const both = {
    '1': {'id': 1, 'name': 'Công ty mẹ'},
    '2': {'id': 2, 'name': 'Chi nhánh Quận 5'},
  };
  Future<Object?> company(Odoo api, List<Map> calls, [Map<String, dynamic>? context]) async {
    await api.rpc('dataset/call_kw', {
      'model': 'pos.order',
      'method': 'x',
      'args': [],
      'kwargs': {'context': ?context},
    });
    return (calls.last['kwargs']['context'] as Map?)?['allowed_company_ids'];
  }

  test('gửi chi nhánh đang chọn trong mọi lệnh gọi', () async {
    final (server, calls) = await fakeOdoo(both);
    final api = Odoo(Uri.parse('http://127.0.0.1:${server.port}'));
    await api.login('db', 'quanly', 'x');
    expect(api.companyId, 2);
    expect(await company(api, calls), [2]);
    api.switchCompany(1);
    expect(await company(api, calls, {'lang': 'vi_VN'}), [1]);
    expect(await company(api, calls, {'allowed_company_ids': [1, 2]}), [1, 2]);
    expect(() => api.switchCompany(9), throwsA(isA<String>()));
    await server.close(force: true);
  });

  test('tài khoản một chi nhánh: không đổi nội dung gửi', () async {
    final (server, calls) = await fakeOdoo({'2': both['2']});
    final api = Odoo(Uri.parse('http://127.0.0.1:${server.port}'));
    await api.login('db', 'thungan', 'x');
    expect(await company(api, calls), isNull);
    await server.close(force: true);
  });

  testWidgets('tab Tôi: chọn chi nhánh khác', (tester) async {
    final api = Odoo(Uri.https('odoo.example'))
      ..companies = [
        {'id': 1, 'name': 'Công ty mẹ'},
        {'id': 2, 'name': 'Chi nhánh Quận 5'},
      ]
      ..companyId = 2;
    int? chosen;
    await tester.pumpWidget(MaterialApp(
      home: MePage(
        api: api,
        me: const {'user': {'name': 'Lan'}},
        onLogout: () {},
        onCompany: (id) => chosen = id,
      ),
    ));
    expect(find.text('Chi nhánh đang làm việc'), findsOneWidget);
    expect(find.text('Chi nhánh Quận 5'), findsOneWidget);
    await tester.tap(find.text('Chi nhánh đang làm việc'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Công ty mẹ'));
    await tester.pumpAndSettle();
    expect(chosen, 1);
  });
}
