import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';

typedef RowData = Map<String, dynamic>;

class Odoo {
  final Uri server;
  final _client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
  Cookie? cookie;
  String user = '', accountKey = '';
  /// Ngữ cảnh người dùng (ngôn ngữ, múi giờ) Odoo trả về khi đăng nhập.
  Map<String, dynamic> userContext = {};
  Odoo(this.server) {
    if (server.host.isEmpty ||
        server.userInfo.isNotEmpty ||
        (server.scheme != 'https' &&
            !(kDebugMode &&
                server.scheme == 'http' &&
                [
                  '10.0.2.2',
                  'localhost',
                  '127.0.0.1',
                ].contains(server.host)))) {
      throw 'Nhập địa chỉ HTTPS của Odoo.';
    }
  }
  Future<dynamic> rpc(String path, RowData params) async {
    try {
      final request = await _client.postUrl(server.resolve('/web/$path'));
      request.followRedirects = false;
      request.headers.contentType = ContentType.json;
      if (cookie != null) request.cookies.add(cookie!);
      request.write(
        jsonEncode({
          'jsonrpc': '2.0',
          'method': 'call',
          'id': 1,
          'params': params,
        }),
      );
      final response = await request.close().timeout(
        const Duration(seconds: 20),
      );
      for (final c in response.cookies) {
        if (c.name == 'session_id') cookie = c;
      }
      final data = jsonDecode(
        await utf8.decoder
            .bind(response)
            .join()
            .timeout(const Duration(seconds: 20)),
      );
      if (data['error'] != null) {
        final name = data['error']['data']?['name'];
        // API giao diện native: báo đúng thông báo Odoo (thiếu quyền, dữ liệu sai…).
        final message = data['error']['data']?['message'];
        if (params['model'] == 'hutieu.mobile.ui' &&
            data['error']['code'] != 100 &&
            message is String &&
            message.isNotEmpty) {
          throw message;
        }
        if (params['model']?.toString().startsWith('hutieu.') == true &&
            [
              'odoo.exceptions.UserError',
              'odoo.exceptions.ValidationError',
            ].contains(name)) {
          throw data['error']['data']['message'] ?? 'Kiểm tra lại dữ liệu.';
        }
        if (path == 'dataset/call_kw' &&
            params['model'] == 'pos.order' &&
            [
              'odoo.exceptions.UserError',
              'odoo.exceptions.ValidationError',
              'odoo.exceptions.AccessError',
            ].contains(name)) {
          throw SaleRejected(
            data['error']['data']['message'] ?? 'Odoo từ chối giao dịch.',
          );
        }
        if (name == 'odoo.exceptions.AccessError') {
          throw 'Tài khoản không có quyền xem dữ liệu này.';
        }
        if (name == 'odoo.exceptions.AccessDenied') {
          throw 'Kiểm tra tài khoản và mật khẩu.';
        }
        if (data['error']['code'] == 100) {
          throw 'Phiên đã hết hạn. Hãy đăng nhập lại.';
        }
        throw 'Odoo báo lỗi. Kiểm tra cơ sở dữ liệu và module hutieu_shop.';
      }
      return data['result'];
    } on SaleRejected {
      rethrow;
    } on Exception {
      throw 'Không thể kết nối Odoo. Kiểm tra địa chỉ và mạng.';
    }
  }

  Future<void> login(String db, String login, String password) async {
    final info = await rpc('session/authenticate', {
      'db': db,
      'login': login,
      'password': password,
    });
    if (info?['uid'] is! int || cookie == null) throw 'Đăng nhập thất bại.';
    accountKey = base64Url.encode(
      utf8.encode(jsonEncode([server.origin, db, info['uid']])),
    );
    user = info['name'] ?? login;
    if (info['user_context'] is Map) {
      userContext = Map<String, dynamic>.from(info['user_context']);
    }
  }

  Future<List<RowData>> read(int tab, String date) async {
    final (model, domain, fields) = switch (tab) {
      0 => (
        'hutieu.broth.batch',
        [
          ['date', '=', date],
        ],
        [
          'name',
          'warehouse_id',
          'state',
          'qty_planned',
          'qty_cooked',
          'user_id',
          'note',
        ],
      ),
      1 => (
        'product.template',
        [
          [
            'hutieu_type',
            'in',
            ['dish', 'topping', 'drink'],
          ],
          ['sale_ok', '=', true],
        ],
        ['name', 'hutieu_type', 'list_price'],
      ),
      _ => (
        'hutieu.sale.report',
        [
          ['date', '=', date],
        ],
        [
          'product_id',
          'pos_config_id',
          'qty',
          'amount',
          'margin',
          'employee_id',
        ],
      ),
    };
    final result = await rpc('dataset/call_kw', {
      'model': model,
      'method': 'search_read',
      'args': [domain],
      'kwargs': {'fields': fields},
    });
    return (result as List).cast<RowData>();
  }

  Future<dynamic> work(
    String model,
    String method, [
    List args = const [],
    RowData kwargs = const {},
  ]) => rpc('dataset/call_kw', {
    'model': 'hutieu.$model',
    'method': method,
    'args': args,
    'kwargs': kwargs,
  });

  Future<dynamic> pos(String action, [RowData values = const {}]) =>
      rpc('dataset/call_kw', {
        'model': 'pos.order',
        'method': 'hutieu_mobile_$action',
        'args': [],
        'kwargs': values,
      });

  Future<void> close() async {
    try {
      if (cookie != null) await rpc('session/destroy', {});
    } catch (_) {
    } finally {
      cookie = null;
      _client.close(force: true);
    }
  }
}

class SaleRejected implements Exception {
  final String message;
  SaleRejected(this.message);
  @override
  String toString() => message;
}
