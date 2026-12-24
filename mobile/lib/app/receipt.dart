import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:share_plus/share_plus.dart';

import '../generic/ui_api.dart';
import '../odoo.dart';
import '../style.dart';
import '../ui/motion.dart';

const _ink = Color(0xff1c2430), _faded = Color(0xff5b6675), _tray = Color(0xffe6ecf4);

/// Hóa đơn như phiếu giấy, mép răng cưa. Luôn là giấy trắng chữ đen, kể cả khi app ở nền tối.
class ReceiptSheet extends StatefulWidget {
  final RowData receipt;
  final bool fresh;

  /// Thay được trong test.
  final Future<void> Function(XFile file, String name, String title, Rect? origin)? share;
  const ReceiptSheet({super.key, required this.receipt, this.fresh = false, this.share});
  @override
  State<ReceiptSheet> createState() => _ReceiptSheetState();
}

class _ReceiptSheetState extends State<ReceiptSheet> {
  final paper = GlobalKey(), button = GlobalKey();
  bool sharing = false;
  String error = '';

  Future<void> share() async {
    if (sharing) return;
    setState(() {
      sharing = true;
      error = '';
    });
    // iPad cần biết bảng chia sẻ mở từ đâu
    final at = button.currentContext;
    final origin = at == null ? null : globalRect(at);
    try {
      final boundary = paper.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final image = await boundary.toImage(pixelRatio: 3);
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      final number = '${widget.receipt['number']}'.replaceAll(RegExp(r'[^0-9A-Za-z-]+'), '-');
      final file = XFile.fromData(
        png!.buffer.asUint8List(),
        mimeType: 'image/png',
      );
      if (!mounted) return;
      await (widget.share ?? _system)(
        file,
        'hoa-don-$number.png',
        'Hóa đơn ${widget.receipt['number']}',
        origin,
      );
    } catch (_) {
      if (mounted) setState(() => error = 'Chưa chia sẻ được ảnh. Hãy thử lại.');
    } finally {
      if (mounted) setState(() => sharing = false);
    }
  }

  static Future<void> _system(XFile file, String name, String title, Rect? origin) =>
      SharePlus.instance.share(
    ShareParams(
      files: [file],
      fileNameOverrides: [name],
      subject: title,
      sharePositionOrigin: origin,
    ),
  );

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    padding: EdgeInsets.fromLTRB(16, 0, 16, 16 + MediaQuery.paddingOf(context).bottom),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.fresh) const DrawnCheck(size: 56),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Text(
            widget.fresh ? 'Đã thanh toán' : 'Đơn ${widget.receipt['number']}',
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
          ),
        ),
        ClipRRect(
          borderRadius: BorderRadius.circular(16),
          child: RepaintBoundary(
            key: paper,
            child: ColoredBox(
              color: _tray,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 16, 14, 18),
                child: PaperReceipt(widget.receipt),
              ),
            ),
          ),
        ),
        if (error.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(error, style: TextStyle(color: errorRed)),
          ),
        const SizedBox(height: 14),
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                key: button,
                style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(50)),
                onPressed: sharing ? null : share,
                icon: const Icon(Icons.ios_share, size: 20),
                label: Text(sharing ? 'Đang tạo…' : 'Chia sẻ'),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: FilledButton(
                style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
                onPressed: () => Navigator.pop(context),
                child: Text(widget.fresh ? 'Đơn mới' : 'Đóng'),
              ),
            ),
          ],
        ),
      ],
    ),
  );
}

class PaperReceipt extends StatelessWidget {
  final RowData r;
  const PaperReceipt(this.r, {super.key});

  @override
  Widget build(BuildContext context) => PhysicalShape(
    clipper: const _TornEdge(),
    color: Colors.white,
    elevation: 3,
    shadowColor: const Color(0x660b2345),
    child: Padding(
      padding: const EdgeInsets.fromLTRB(18, 24, 18, 26),
      child: DefaultTextStyle.merge(
        style: const TextStyle(color: _ink, fontSize: 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SteamLogo(height: 44, onPaper: true),
            const SizedBox(height: 6),
            const Text(
              'Hủ tiếu Quận 5',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
            ),
            Text(
              '${r['number']} · ${r['time'] ?? ''} · ${r['table'] ?? ''}'
              '${(r['guests'] ?? 0) > 0 ? ' · ${r['guests']} khách' : ''}',
              textAlign: TextAlign.center,
              style: const TextStyle(color: _faded, fontSize: 13),
            ),
            if (r['employee'] != null)
              Text(
                'Thu ngân: ${r['employee']}',
                textAlign: TextAlign.center,
                style: const TextStyle(color: _faded, fontSize: 13),
              ),
            const _Dashes(),
            for (final l in asList(r['lines']))
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(width: 34, child: Text('${fmtNum(l['qty'])}×')),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('${l['name']}'.trim()),
                          if ('${l['note'] ?? ''}'.isNotEmpty && !'${l['note']}'.startsWith('Thêm cho'))
                            Text(
                              '“${l['note']}”',
                              style: const TextStyle(fontSize: 12, color: _faded),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    Text(money(l['total']), textAlign: TextAlign.end),
                  ],
                ),
              ),
            if ('${r['note'] ?? ''}'.isNotEmpty)
              Text('Ghi chú: ${r['note']}', style: const TextStyle(fontStyle: FontStyle.italic)),
            const _Dashes(),
            _line('Tổng cộng', money(r['total']), bold: true),
            _line(
              r['methods'] == null ? 'Khách trả' : 'Khách trả (${r['methods']})',
              money(r['paid'] ?? r['total']),
            ),
            if ((r['change'] ?? 0) != 0) _line('Tiền thối', money((r['change'] as num).abs())),
            const SizedBox(height: 10),
            const Text(
              'Cảm ơn quý khách, hẹn gặp lại!',
              textAlign: TextAlign.center,
              style: TextStyle(color: _faded, fontSize: 13),
            ),
          ],
        ),
      ),
    ),
  );

  Widget _line(String a, String b, {bool bold = false}) {
    final style = TextStyle(fontWeight: bold ? FontWeight.bold : null, fontSize: bold ? 17 : 14);
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Row(
        children: [
          Expanded(child: Text(a, style: style)),
          const SizedBox(width: 12),
          Text(b, textAlign: TextAlign.end, style: style),
        ],
      ),
    );
  }
}

/// Mép trên và dưới răng cưa như giấy xé từ máy in.
class _TornEdge extends CustomClipper<Path> {
  const _TornEdge();
  @override
  Path getClip(Size size) {
    const depth = 6.0;
    final teeth = (size.width / 12).round();
    final w = size.width / teeth;
    final path = Path()..moveTo(0, depth);
    for (int i = 0; i < teeth; i++) {
      path
        ..lineTo((i + .5) * w, 0)
        ..lineTo((i + 1) * w, depth);
    }
    path.lineTo(size.width, size.height - depth);
    for (int i = teeth; i > 0; i--) {
      path
        ..lineTo((i - .5) * w, size.height)
        ..lineTo((i - 1) * w, size.height - depth);
    }
    return path..close();
  }

  @override
  bool shouldReclip(_TornEdge old) => false;
}

class _Dashes extends StatelessWidget {
  const _Dashes();
  @override
  Widget build(BuildContext context) => const Padding(
    padding: EdgeInsets.symmetric(vertical: 12),
    child: CustomPaint(size: Size(double.infinity, 1), painter: _DashPainter()),
  );
}

class _DashPainter extends CustomPainter {
  const _DashPainter();
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = const Color(0xffb8c1cd)
      ..strokeWidth = 1.2;
    for (double x = 0; x < size.width; x += 8) {
      canvas.drawLine(Offset(x, 0), Offset(x + 4, 0), paint);
    }
  }

  @override
  bool shouldRepaint(_DashPainter old) => false;
}
