import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hutieu_mobile/app/discuss_call_dialog.dart';
import 'package:hutieu_mobile/app/discuss_calls.dart';
import 'package:hutieu_mobile/odoo.dart';

void main() {
  testWidgets('Incoming call actions stay aligned on a narrow phone', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 640);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);

    final api = Odoo(Uri.https('odoo.example'));
    final calls = DiscussCalls.of(api);
    final call = DiscussCall(1, 'Lê Văn Hùng', DiscussCallPhase.incoming);
    addTearDown(calls.dispose);
    addTearDown(api.close);

    await tester.pumpWidget(
      MaterialApp(
        home: DiscussCallDialog(calls: calls, call: call),
      ),
    );

    expect(find.text('Lê Văn Hùng'), findsOneWidget);
    expect(find.text('VH'), findsOneWidget);
    final centers = [
      'Từ chối',
      'Nghe máy',
      'Nhận video',
    ].map((label) => tester.getCenter(find.text(label))).toList();
    expect(centers[0].dx, lessThan(centers[1].dx));
    expect(centers[1].dx, lessThan(centers[2].dx));
    expect(centers[0].dy, closeTo(centers[1].dy, 1));
    expect(centers[1].dy, closeTo(centers[2].dy, 1));
    expect(tester.takeException(), isNull);
  });

  testWidgets('Call progress distinguishes ringing from connecting media', (
    tester,
  ) async {
    final api = Odoo(Uri.https('odoo.example'));
    final calls = DiscussCalls.of(api);
    final call = DiscussCall(1, 'Lê Văn Hùng', DiscussCallPhase.waiting);
    addTearDown(calls.dispose);
    addTearDown(api.close);

    Widget dialog() => MaterialApp(
      home: DiscussCallDialog(calls: calls, call: call),
    );
    await tester.pumpWidget(dialog());
    expect(find.text('Đang chờ trả lời'), findsOneWidget);

    call.peerJoined = true;
    await tester.pumpWidget(dialog());
    expect(find.text('Đang kết nối hai thiết bị'), findsOneWidget);
    expect(find.text('Đang chờ trả lời'), findsNothing);
  });

  testWidgets(
    'Video fills the window and keeps the controls in the safe area',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 844);
      tester.view.padding = const FakeViewPadding(top: 24, bottom: 20);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetPadding);

      final api = Odoo(Uri.https('odoo.example'));
      final calls = DiscussCalls.of(api);
      final call = DiscussCall(1, 'Lê Văn Hùng', DiscussCallPhase.connected)
        ..videoRequested = true;
      addTearDown(calls.dispose);
      addTearDown(api.close);

      Widget screen() => MaterialApp(
        home: DiscussCallDialog(calls: calls, call: call),
      );
      const window = Rect.fromLTWH(0, 0, 390, 844);
      await tester.pumpWidget(screen());
      expect(tester.getRect(find.byType(Dialog)), window);
      expect(
        tester.getRect(find.text('Lê Văn Hùng')).top,
        greaterThanOrEqualTo(24),
      );
      expect(
        tester.getRect(find.widgetWithText(FilledButton, 'Kết thúc')).bottom,
        lessThanOrEqualTo(824),
      );

      call.phase = DiscussCallPhase.waiting;
      call.peerJoined = true;
      await tester.pumpWidget(screen());
      expect(tester.getRect(find.byType(Dialog)), window);
      expect(find.text('Đang kết nối'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
