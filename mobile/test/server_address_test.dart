import 'package:flutter_test/flutter_test.dart';
import 'package:hutieu_mobile/odoo.dart';

void main() {
  test('Máy chủ thử: máy ảo Android/iPhone và máy tính trong mạng nội bộ', () {
    for (final h in ['10.0.2.2', 'localhost', '127.0.0.1', 'macbook-cua-toi.local', '192.168.1.20', '10.20.30.40', '172.20.1.2']) {
      expect(Odoo.isLocalHost(h), isTrue, reason: h);
    }
    for (final h in ['example.org', '8.8.8.8', '172.32.0.1', 'odoo.local.example.com']) {
      expect(Odoo.isLocalHost(h), isFalse, reason: h);
    }
  });
}
