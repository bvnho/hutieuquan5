import 'dart:convert';
import 'dart:io';
import 'dart:typed_data' show BytesBuilder, Uint8List;
import 'package:flutter/foundation.dart';

typedef RowData = Map<String, dynamic>;

class Odoo {
  final Uri server;
  final _client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
  Cookie? cookie;

  /// Gọi khi mã phiên hoặc chi nhánh đổi, để bản nhớ đăng nhập trên máy luôn đúng.
  void Function()? onSession;

  /// Odoo tự đổi mã phiên vài giờ một lần, mã cũ hết dùng sau đó.
  void setSession(Cookie c) {
    final changed = cookie?.value != c.value;
    cookie = c;
    if (changed) onSession?.call();
  }

  String user = '', accountKey = '', db = '';
  String? _busVersion;

  /// Ngữ cảnh người dùng (ngôn ngữ, múi giờ) Odoo trả về khi đăng nhập.
  Map<String, dynamic> userContext = {};

  /// Các công ty/chi nhánh tài khoản được phép làm việc (giống nút chọn công ty trên web).
  List<RowData> companies = [];
  int? companyId;

  /// Dữ liệu xem lần trước, hiện ngay khi mở lại màn hình trong lúc tải bản mới.
  /// Chỉ giữ trong bộ nhớ, tách theo chi nhánh, mất khi đăng xuất.
  final _seen = <String, dynamic>{};
  dynamic seen(String key) => _seen['$companyId|$key'];
  void remember(String key, dynamic value) {
    if (_seen.length > 60) _seen.remove(_seen.keys.first);
    _seen['$companyId|$key'] = value;
  }

  /// Chọn chi nhánh: mọi lệnh gọi sau đó chạy với dữ liệu của chi nhánh này.
  void switchCompany(int id) {
    if (!companies.any((c) => c['id'] == id)) throw 'Bạn không có quyền ở chi nhánh này.';
    companyId = id;
    onSession?.call();
  }

  RowData _withCompany(String path, RowData params) {
    if (companies.length < 2 || companyId == null || !path.startsWith('dataset/')) return params;
    final kwargs = params['kwargs'] is Map ? params['kwargs'] as Map : const {};
    final context = kwargs['context'] is Map ? kwargs['context'] as Map : const {};
    return {
      ...params,
      'kwargs': {
        ...kwargs,
        'context': {
          'allowed_company_ids': [companyId],
          ...context,
        },
      },
    };
  }

  Odoo(this.server) {
    if (server.host.isEmpty ||
        server.userInfo.isNotEmpty ||
        (server.scheme != 'https' &&
            !(kDebugMode && server.scheme == 'http' && isLocalHost(server.host)))) {
      throw 'Nhập địa chỉ HTTPS của Odoo.';
    }
  }
  /// Bản chạy thử (debug) cho phép HTTP tới máy trong mạng nội bộ: máy ảo Android (10.0.2.2),
  /// máy ảo iPhone (localhost), iPhone/điện thoại thật vào Odoo qua máy tính (`tên-máy.local`, 192.168.x.x…).
  /// Bản phát hành luôn bắt buộc HTTPS.
  static bool isLocalHost(String host) {
    if (const ['10.0.2.2', 'localhost', '127.0.0.1'].contains(host)) return true;
    if (host.endsWith('.local')) return true;
    final p = host.split('.').map(int.tryParse).toList();
    if (p.length != 4 || p.any((x) => x == null || x < 0 || x > 255)) return false;
    return p[0] == 10 ||
        (p[0] == 192 && p[1] == 168) ||
        (p[0] == 172 && p[1]! >= 16 && p[1]! <= 31);
  }

  Future<dynamic> rpc(String path, RowData params) async {
    return _rpc(server.resolve('/web/$path'), _withCompany(path, params));
  }

  Future<dynamic> callRpc(String path, RowData params) {
    const paths = {
      '/discuss/channel/ping',
      '/mail/rtc/channel/join_call',
      '/mail/rtc/channel/leave_call',
      '/mail/rtc/session/notify_call_members',
      '/mail/rtc/session/update_and_broadcast',
      '/websocket/peek_notifications',
    };
    if (!paths.contains(path)) throw ArgumentError.value(path);
    return _rpc(server.resolve(path), params);
  }

  Future<WebSocket> connectBus() async {
    final session = cookie;
    if (session == null) throw StateError('Phiên Odoo chưa đăng nhập.');
    final uri = server.resolve('/websocket').replace(
      scheme: server.scheme == 'https' ? 'wss' : 'ws',
      queryParameters: {'version': _busVersion},
    );
    return WebSocket.connect(
      uri.toString(),
      headers: {
        HttpHeaders.cookieHeader: '${session.name}=${session.value}',
        'origin': server.origin, // Odoo từ chối kết nối thiếu dòng này
      },
      customClient: _client,
    );
  }

  Future<dynamic> signRpc(String path, RowData params) {
    if (!RegExp(
      r'^/sign/[0-9]+/[A-Za-z0-9_-]+/(fields|fields/submit|accept)$',
    ).hasMatch(path)) {
      throw 'Đường dẫn ký không hợp lệ.';
    }
    return _rpc(server.resolve(path), params);
  }

  /// PDF mẫu in của Odoo (`/report/pdf/<mẫu>/<id>`) hoặc tệp đính kèm PDF (`/web/content/...`),
  /// tải bằng phiên đăng nhập để xem ngay trong app.
  Future<Uint8List> odooPdf(String path) {
    if (!RegExp(r'^/report/pdf/[A-Za-z0-9_.]+/[0-9,]+$').hasMatch(path) &&
        !RegExp(r'^/web/content/[A-Za-z0-9_./?=&%-]+$').hasMatch(path)) {
      throw 'Đường dẫn PDF không hợp lệ.';
    }
    return _pdf(path);
  }

  Future<Uint8List> signPdf(String path) {
    if (!RegExp(r'^/sign/[0-9]+/[A-Za-z0-9_-]+/document$').hasMatch(path)) {
      throw 'Đường dẫn PDF không hợp lệ.';
    }
    return _pdf(path);
  }

  Future<Uint8List> _pdf(String path) async {
    final request = await _client.getUrl(server.resolve(path));
    request.followRedirects = false;
    if (cookie != null) request.cookies.add(cookie!);
    final response = await request.close().timeout(const Duration(seconds: 30));
    if (response.statusCode != 200 ||
        response.headers.contentType?.mimeType != 'application/pdf') {
      await response.drain<void>();
      throw 'Không tải được PDF. Kiểm tra quyền truy cập tài liệu.';
    }
    final bytes = BytesBuilder(copy: false);
    await for (final chunk in response.timeout(const Duration(seconds: 30))) {
      if (bytes.length + chunk.length > 30 * 1024 * 1024) {
        throw 'PDF vượt quá 30 MB, không mở được trên điện thoại.';
      }
      bytes.add(chunk);
    }
    return bytes.takeBytes();
  }

  Future<dynamic> _rpc(Uri uri, RowData params) async {
    try {
      final request = await _client.postUrl(uri);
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
        if (c.name == 'session_id') setSession(c);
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
        if (['hutieu.mobile.ui', 'om.pen.studio'].contains(params['model']) &&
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
        if (uri.path == '/web/dataset/call_kw' &&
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
          throw const SessionExpired();
        }
        throw 'Odoo báo lỗi. Kiểm tra cơ sở dữ liệu và module hutieu_shop.';
      }
      return data['result'];
    } on SaleRejected {
      rethrow;
    } on SessionExpired {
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
    _welcome(info, db, login);
  }

  /// Vào lại bằng phiên đã nhớ trên máy, không cần mật khẩu.
  Future<void> resume(String db, String login, String session, {Object? company}) async {
    cookie = Cookie('session_id', session);
    final info = await rpc('session/get_session_info', {});
    if (info?['uid'] is! int) throw const SessionExpired();
    _welcome(info, db, login);
    if (companies.any((c) => c['id'] == company)) companyId = company as int;
  }

  void _welcome(dynamic info, String db, String login) {
    _busVersion = info['websocket_worker_version']?.toString();
    accountKey = base64Url.encode(
      utf8.encode(jsonEncode([server.origin, db, info['uid']])),
    );
    this.db = db;
    user = info['name'] ?? login;
    if (info['user_context'] is Map) {
      userContext = Map<String, dynamic>.from(info['user_context']);
    }
    final own = info['user_companies'];
    if (own is Map && own['allowed_companies'] is Map) {
      companies = [
        for (final c in (own['allowed_companies'] as Map).values)
          if (c is Map) {'id': c['id'], 'name': c['name']},
      ];
      companyId = own['current_company'] is int ? own['current_company'] as int : null;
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

class SessionExpired implements Exception {
  const SessionExpired();
  @override
  String toString() => 'Phiên đã hết hạn. Hãy đăng nhập lại.';
}

class SaleRejected implements Exception {
  final String message;
  SaleRejected(this.message);
  @override
  String toString() => message;
}
