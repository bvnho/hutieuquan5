import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:hutieu_mobile/odoo.dart';

void main() {
  test('Odoo local', () async {
    final client = Odoo(Uri.parse('http://127.0.0.1:8069'));
    try {
      await client.login(
        'hutieu',
        'admin',
        Platform.environment['TEST_ODOO_PASSWORD']!,
      );
      final work = await client.work('ticket', 'mobile_options');
      expect(
        work['tabs'].keys,
        containsAll(['shift', 'ticket', 'appointment']),
      );
      expect(
        work['tabs']['shift']['fields'],
        containsAll([
          'pay_mode',
          'pay_rate',
          'attendance_summary',
          'shift_amount',
        ]),
      );
      for (final model in ['shift', 'ticket', 'appointment']) {
        await client.work(
          model,
          'search_read',
          [[]],
          {'fields': work['tabs'][model]['fields'], 'limit': 1},
        );
      }
      final counters = await client.pos('counters') as List;
      for (final counter in counters) {
        expect(counter['name'], isNotEmpty);
        expect(counter['error'], isNull);
        expect(counter['methods'], isNotEmpty);
        expect(counter['products'], isNotEmpty);
      }
      for (int i = 0; i < 3; i++) {
        await client.read(i, DateTime.now().toIso8601String().substring(0, 10));
      }
    } finally {
      await client.close();
    }
  }, skip: Platform.environment['TEST_ODOO_PASSWORD'] == null);

  test('Kênh tức thời gửi kèm origin và phiên, thiếu thì Odoo từ chối', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final seen = <String, String?>{};
    server.listen((request) async {
      if (request.uri.path != '/websocket') return request.response.close(); // đóng app: gỡ phiên
      seen['origin'] = request.headers.value('origin');
      seen['cookie'] = request.headers.value('cookie');
      await (await WebSocketTransformer.upgrade(request)).close();
    });
    final api = Odoo(Uri.parse('http://localhost:${server.port}'))..cookie = Cookie('session_id', 'abc');
    addTearDown(api.close);
    final socket = await api.connectBus();
    await socket.close();
    expect(seen, {'origin': 'http://localhost:${server.port}', 'cookie': 'session_id=abc'});
  });
}
