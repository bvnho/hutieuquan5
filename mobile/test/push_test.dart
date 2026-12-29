import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hutieu_mobile/app/discuss.dart';
import 'package:hutieu_mobile/app/discuss_calls.dart';
import 'package:hutieu_mobile/app/push.dart';
import 'package:hutieu_mobile/app/shell.dart';
import 'package:hutieu_mobile/odoo.dart';

const native = MethodChannel('hutieu/push');

class FakeApi extends Odoo {
  FakeApi() : super(Uri.parse('https://odoo.example')) {
    cookie = Cookie('session_id', 'x');
    db = 'hutieu';
  }
  RowData config = {
    'ios': true,
    'android': {'project': 'p', 'sender': '1', 'app': 'a', 'key': 'k'},
  };
  RowData chat = {
    'id': 7, 'name': 'Trần Thị Bình', 'type': 'chat', 'unread': 1, 'last': 'Hết rau rồi',
    'last_author': 'Trần Thị Bình', 'last_id': 9, 'mine': false, 'muted': false,
  };
  List<RowData> invites = [];
  List<RowData> bus = [];
  final calls = <String, RowData>{};
  final rtc = <String>[];

  @override
  Future<WebSocket> connectBus() => throw const SocketException('không có mạng');

  @override
  Future<dynamic> callRpc(String path, RowData params) async {
    if (path == '/websocket/peek_notifications') {
      final now = bus;
      bus = [];
      return {'notifications': now, 'has_more': false};
    }
    rtc.add(path);
    return {};
  }

  @override
  Future<dynamic> rpc(String path, RowData params) async {
    if (params['model'] == 'discuss.channel.member') return invites;
    final method = '${params['method']}'.replaceFirst('mobile_', '');
    calls[method] = asRow(params['kwargs']);
    return switch (method) {
      'push_config' => config,
      'channels' => [chat],
      'messages' => {'messages': <RowData>[], 'more': false},
      'push_register' || 'push_unregister' => true,
      _ => throw 'chưa hỗ trợ trong bản thử',
    };
  }

  RowData asRow(dynamic v) => Map<String, dynamic>.from(v as Map);
}

void main() {
  late FakeApi api;
  late List<MethodCall> sent;

  setUp(() {
    api = FakeApi();
    sent = [];
    TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger.setMockMethodCallHandler(native, (call) async {
      sent.add(call);
      return call.method == 'start' ? {'platform': 'android', 'token': 'ma-may'} : null;
    });
  });

  Future<void> fire(WidgetTester tester, RowData event) async {
    await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
      native.name,
      native.codec.encodeMethodCall(MethodCall('event', event)),
      (_) {},
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
  }

  Future<void> open(WidgetTester tester) async {
    await tester.pumpWidget(MaterialApp(home: HomeShell(api: api, onLogout: () {})));
    await tester.pump();
  }

  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 6));
    api.close();
  }

  RowData message(int id) => {
    'id': id,
    'message': {
      'type': 'discuss.channel/new_message',
      'payload': {'id': 7, 'data': <String, dynamic>{}},
    },
  };

  testWidgets('Đăng nhập thì đăng ký máy, đăng xuất thì gỡ', (tester) async {
    await open(tester);
    expect(sent.map((c) => c.method), containsAllInOrder(['listen', 'start']));
    final start = sent.firstWhere((c) => c.method == 'start').arguments as Map;
    expect(start['server'], 'https://odoo.example');
    expect(start['db'], 'hutieu');
    expect(api.calls['push_register'], containsPair('token', 'ma-may'));
    await tester.runAsync(() => Push.stop(api));
    expect(sent.last.method, 'stop');
    expect(api.calls['push_unregister'], containsPair('token', 'ma-may'));
    await close(tester);
    expect(sent.last.method, 'pause');
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('Máy chủ chưa có khóa thì không hỏi quyền thông báo', (tester) async {
    api.config = {'ios': false, 'android': false};
    await open(tester);
    expect(sent.map((c) => c.method), isNot(contains('start')));
    expect(api.calls, isNot(contains('push_register')));
    await close(tester);
  }, variant: TargetPlatformVariant.mobile());

  testWidgets('Bấm thông báo mở đúng cuộc trò chuyện, bấm lần nữa không mở chồng', (tester) async {
    await open(tester);
    await fire(tester, {'action': 'open', 'channel': 7, 'title': 'Trần Thị Bình'});
    expect(find.byType(ChatPage), findsOneWidget);
    expect(find.byTooltip('Gọi thoại'), findsOneWidget);
    expect(sent.any((c) => c.method == 'clear' && c.arguments == 7), isTrue);
    await fire(tester, {'action': 'open', 'channel': 7, 'title': 'Trần Thị Bình'});
    expect(find.byType(ChatPage, skipOffstage: false), findsOneWidget);
    await close(tester);
  });

  testWidgets('Tin mới khi ở màn hình khác thì báo phía trên, bấm để mở', (tester) async {
    await open(tester);
    api.bus = [message(1)];
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Hết rau rồi'), findsOneWidget);
    await tester.tap(find.text('Hết rau rồi'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Hết rau rồi'), findsNothing);
    expect(find.byType(ChatPage), findsOneWidget);
    // đang xem đúng cuộc trò chuyện thì không báo nữa
    api.bus = [message(2)];
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Hết rau rồi'), findsNothing);
    await close(tester);
  });

  testWidgets('Tin của mình hoặc kênh tắt tiếng thì không báo; thông báo tự ẩn', (tester) async {
    await open(tester);
    var id = 1;
    Future<void> arrive() async {
      api.bus = [message(id++)];
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(milliseconds: 400));
    }

    api.chat['muted'] = true;
    await arrive();
    expect(find.text('Hết rau rồi'), findsNothing);
    api.chat
      ..['muted'] = false
      ..['mine'] = true;
    await arrive();
    expect(find.text('Hết rau rồi'), findsNothing);
    api.chat['mine'] = false;
    await arrive();
    expect(find.text('Hết rau rồi'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    expect(find.text('Hết rau rồi'), findsNothing);
    await close(tester);
  });

  testWidgets('Bấm Nghe khi người gọi đã cúp thì không gọi ngược lại', (tester) async {
    await open(tester);
    await fire(tester, {'action': 'answer', 'channel': 7, 'title': 'Trần Thị Bình'});
    expect(find.text('Người gọi đã kết thúc cuộc gọi.'), findsOneWidget);
    expect(api.rtc, isEmpty);
    expect(sent.any((c) => c.method == 'callEnded' && c.arguments == 7), isTrue);
    await close(tester);
  });

  testWidgets('iPhone đang đổ chuông thì app không hiện thêm cuộc gọi', (tester) async {
    api.invites = [
      {'channel_id': 7, 'rtc_inviting_session_id': 3},
    ];
    await open(tester);
    await tester.pump(const Duration(milliseconds: 300));
    final calls = DiscussCalls.of(api);
    expect(calls.call?.phase, DiscussCallPhase.incoming);
    await fire(tester, {'action': 'system_ring', 'channel': 7});
    expect(calls.call, isNull);
    await tester.pump(const Duration(seconds: 6));
    expect(calls.call, isNull);
    expect(api.rtc, isEmpty, reason: 'không được từ chối giúp người dùng');
    // từ chối trên màn hình của máy: không đổ chuông lại
    api.invites = [];
    await fire(tester, {'action': 'system_done', 'channel': 7});
    await tester.pump(const Duration(seconds: 6));
    expect(calls.call, isNull);
    await close(tester);
  });
}
