import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:pdfx/pdfx.dart';

import '../generic/ui_api.dart';
import '../odoo.dart';
import '../style.dart';

String? signPath(Odoo api, Object? url) {
  if (url is! String) return null;
  final uri = Uri.tryParse(url);
  if (uri == null || uri.userInfo.isNotEmpty) return null;
  if (uri.hasScheme && uri.scheme != 'http' && uri.scheme != 'https') {
    return null;
  }
  const local = {'localhost', '127.0.0.1', '10.0.2.2'};
  if (uri.hasAuthority &&
      uri.origin != api.server.origin &&
      !(local.contains(uri.host) && local.contains(api.server.host))) {
    return null;
  }
  return RegExp(r'^/sign/[0-9]+/[A-Za-z0-9_-]+$').hasMatch(uri.path)
      ? uri.path
      : null;
}

class SignPdfPage extends StatefulWidget {
  const SignPdfPage({super.key, required this.api, required this.path});
  final Odoo api;
  final String path;

  @override
  State<SignPdfPage> createState() => _SignPdfPageState();
}

class _SignPdfPageState extends State<SignPdfPage> {
  RowData info = {};
  final values = <String, dynamic>{};
  PdfDocument? document;
  Future<PdfPageImage?>? image;
  int page = 1;
  bool busy = true;
  String error = '';
  String? signature;

  List<RowData> get fields => asList(info['fields']);
  bool get canSign => info['can_sign'] == true && info['needs_code'] != true;

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    try {
      final data = asMap(await widget.api.signRpc('${widget.path}/fields', {}));
      final bytes = await widget.api.signPdf('${widget.path}/document');
      final doc = await PdfDocument.openData(bytes);
      if (!mounted) {
        await doc.close();
        return;
      }
      document = doc;
      setState(() {
        info = data;
        for (final field in fields) {
          final v = field['default'];
          if (v != null && v != false && v != '') values['${field['id']}'] = v;
        }
        image = render(doc, page);
        busy = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          error = '$e';
          busy = false;
        });
      }
    }
  }

  Future<PdfPageImage?> render(PdfDocument doc, int number) async {
    final pdfPage = await doc.getPage(number);
    try {
      final size = math.min(
        2.0,
        1700 / math.max(pdfPage.width, pdfPage.height),
      );
      return await pdfPage.render(
        width: pdfPage.width * size,
        height: pdfPage.height * size,
      );
    } finally {
      await pdfPage.close();
    }
  }

  @override
  void dispose() {
    final doc = document;
    if (doc != null) {
      (image ?? Future<PdfPageImage?>.value()).then<void>(
        (_) => doc.close(),
        onError: (Object _) => doc.close(),
      );
    }
    super.dispose();
  }

  String fieldName(RowData field) =>
      field['label']?.toString().trim().isNotEmpty == true
      ? '${field['label']}'
      : switch (field['type']) {
          'signature' => 'Chữ ký',
          'initials' => 'Ký tắt',
          'checkbox' => 'Đánh dấu',
          'date' => 'Ngày',
          _ => 'Nhập nội dung',
        };

  Future<void> enter(RowData field) async {
    final id = '${field['id']}';
    final type = field['type'];
    dynamic result;
    if (type == 'signature' || type == 'initials') {
      result = await showDialog<String>(
        context: context,
        builder: (_) => _SignatureDialog(title: fieldName(field)),
      );
    } else if (type == 'checkbox') {
      result = values[id] != true;
    } else if (type == 'date') {
      final date = await showDatePicker(
        context: context,
        firstDate: DateTime(1900),
        lastDate: DateTime(2200),
        initialDate: DateTime.tryParse('${values[id]}') ?? DateTime.now(),
      );
      result = date?.toIso8601String().substring(0, 10);
    } else {
      var draft = values[id]?.toString() ?? '';
      result = await showDialog<String>(
        context: context,
        builder: (c) => AlertDialog(
          title: Text(fieldName(field)),
          content: TextFormField(
            initialValue: draft,
            autofocus: true,
            maxLines: type == 'multiline' ? 4 : 1,
            onChanged: (s) => draft = s,
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c),
              child: const Text('Hủy'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(c, draft.trim()),
              child: const Text('Lưu'),
            ),
          ],
        ),
      );
    }
    if (mounted && result != null) setState(() => values[id] = result);
  }

  bool filled(RowData field) {
    final v = values['${field['id']}'];
    return v != null && v != false && v.toString().trim().isNotEmpty;
  }

  /// Tài liệu yêu cầu mã xác minh: gửi mã qua email rồi nhập mã ngay trong app.
  Future<void> verifyCode() async {
    final parts = widget.path.split('/');
    final signer = int.parse(parts[2]), token = parts[3];
    try {
      final sent = asMap(await widget.api.ui('sign_code', {'signer_id': signer, 'token': token}));
      if (!mounted) return;
      final ctl = TextEditingController();
      final code = await showDialog<String>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('Nhập mã xác minh'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(sent['sent'] == true
                  ? 'Odoo đã gửi mã 6 số tới ${sent['email'] ?? 'email của bạn'}.'
                  : 'Mã vừa được gửi gần đây, hãy kiểm tra email.'),
              const SizedBox(height: 8),
              TextField(
                controller: ctl,
                autofocus: true,
                keyboardType: TextInputType.number,
                maxLength: 6,
                decoration: const InputDecoration(labelText: 'Mã 6 số'),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c), child: const Text('Hủy')),
            FilledButton(onPressed: () => Navigator.pop(c, ctl.text.trim()), child: const Text('Xác minh')),
          ],
        ),
      );
      ctl.dispose();
      if (code == null || code.isEmpty || !mounted) return;
      final ok = asMap(await widget.api.ui('sign_code', {'signer_id': signer, 'token': token, 'code': code}));
      if (!mounted) return;
      if (ok['ok'] == true) {
        toast(context, 'Đã xác minh. Bạn có thể ký tài liệu.');
        setState(() => info = {...info, 'needs_code': false});
      } else {
        toast(context, 'Mã không đúng hoặc đã hết hạn.');
      }
    } catch (e) {
      if (mounted) toast(context, '$e');
    }
  }

  Future<void> submit() async {
    if (fields.isEmpty && signature == null) {
      signature = await showDialog<String>(
        context: context,
        builder: (_) => const _SignatureDialog(title: 'Chữ ký'),
      );
      if (!mounted || signature == null) return;
    }
    if (fields.any((f) => f['required'] == true && !filled(f))) {
      toast(context, 'Hãy điền tất cả ô bắt buộc trước khi ký.');
      return;
    }
    if (!await confirmBox(
          context,
          'Xác nhận ký PDF?',
          'Odoo sẽ lưu chữ ký vào yêu cầu ký này.',
          'Ký tài liệu',
        ) ||
        !mounted) {
      return;
    }
    setState(() => busy = true);
    try {
      final res = asMap(
        await widget.api.signRpc(
          '${widget.path}/${fields.isEmpty ? 'accept' : 'fields/submit'}',
          {
            'name': info['name'],
            if (fields.isEmpty) 'signature': signature else 'values': values,
          },
        ),
      );
      if (res['error'] != null) throw res['error'].toString();
      if (res['force_refresh'] != true) throw 'Odoo chưa xác nhận đã ký.';
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        setState(() => busy = false);
        toast(context, '$e');
      }
    }
  }

  Widget overlay(RowData field, Size size, {required bool mine}) {
    double n(String key) => (field[key] as num?)?.toDouble() ?? 0;
    final value = values['${field['id']}'];
    final type = field['type'];
    final data = mine ? value : field['image'];
    final signature =
        (type == 'signature' || type == 'initials') &&
        data is String &&
        data.contains(',');
    final display = type == 'checkbox'
        ? (mine
                  ? value == true
                  : field['ticked'] == true || field['value'] == true)
              ? '✓'
              : '□'
        : (mine ? value : field['text'] ?? field['value'])?.toString() ?? '';
    return Positioned(
      left: n('pos_x') * size.width,
      top: n('pos_y') * size.height,
      width: math.max(1, n('width') * size.width),
      height: math.max(1, n('height') * size.height),
      child: Tooltip(
        message: mine ? fieldName(field) : 'Đã điền',
        child: GestureDetector(
          onTap: mine && canSign && !busy ? () => enter(field) : null,
          child: ColoredBox(
            color: mine
                ? odooPrimary.withValues(alpha: .22)
                : Colors.transparent,
            child: signature
                ? Image.memory(
                    base64Decode(data.substring(data.indexOf(',') + 1)),
                  )
                : FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      display.isEmpty && mine ? fieldName(field) : display,
                    ),
                  ),
          ),
        ),
      ),
    );
  }

  Widget pdf() => FutureBuilder<PdfPageImage?>(
    future: image,
    builder: (context, s) {
      if (s.hasError) {
        return const Center(child: Text('Không hiển thị được trang PDF.'));
      }
      if (s.connectionState != ConnectionState.done || s.data == null) {
        return const Center(child: CircularProgressIndicator());
      }
      final img = s.data!;
      return LayoutBuilder(
        builder: (context, c) {
          final size = Size(c.maxWidth, c.maxWidth * img.height! / img.width!);
          return InteractiveViewer(
            constrained: false,
            maxScale: 4,
            child: SizedBox.fromSize(
              size: size,
              child: Stack(
                children: [
                  Positioned.fill(
                    child: Image.memory(img.bytes, fit: BoxFit.fill),
                  ),
                  for (final f in asList(
                    info['status'] == 'completed'
                        ? const []
                        : info['others'] ?? info['shown'],
                  ).where((f) => f['page'] == page))
                    overlay(f, size, mine: false),
                  for (final f in fields.where((f) => f['page'] == page))
                    overlay(f, size, mine: true),
                ],
              ),
            ),
          );
        },
      );
    },
  );

  void step(int next) {
    if (next < 1 || next > document!.pagesCount) return;
    setState(() {
      page = next;
      final doc = document!;
      image = image!.then(
        (_) => render(doc, next),
        onError: (Object _) => render(doc, next),
      );
    });
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Ký PDF')),
    body: SafeArea(
      child: document == null
          ? Center(
              child: error.isEmpty
                  ? const CircularProgressIndicator()
                  : Text(error),
            )
          : Column(
              children: [
                Expanded(child: pdf()),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    IconButton(
                      tooltip: 'Trang trước',
                      onPressed: page > 1 ? () => step(page - 1) : null,
                      icon: const Icon(Icons.chevron_left),
                    ),
                    Text('$page / ${document!.pagesCount}'),
                    IconButton(
                      tooltip: 'Trang sau',
                      onPressed: page < document!.pagesCount
                          ? () => step(page + 1)
                          : null,
                      icon: const Icon(Icons.chevron_right),
                    ),
                  ],
                ),
                if (canSign)
                  FilledButton(
                    onPressed: busy ? null : submit,
                    child: const Text('Ký tài liệu'),
                  )
                else if (info['needs_code'] == true)
                  FilledButton.tonal(
                    onPressed: busy ? null : verifyCode,
                    child: const Text('Nhận mã qua email để ký'),
                  )
                else
                  const Padding(
                    padding: EdgeInsets.all(10),
                    child: Text('Tài liệu đang ở chế độ xem.'),
                  ),
              ],
            ),
    ),
  );
}

class _SignatureDialog extends StatefulWidget {
  const _SignatureDialog({required this.title});
  final String title;
  @override
  State<_SignatureDialog> createState() => __SignatureDialogState();
}

class __SignatureDialogState extends State<_SignatureDialog> {
  final points = <Offset?>[];
  Size canvasSize = Size.zero;

  Future<void> accept() async {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    final copy = List<Offset?>.of(points);
    _Ink(copy).paint(canvas, canvasSize);
    final picture = recorder.endRecording();
    final image = await picture.toImage(
      canvasSize.width.ceil(),
      canvasSize.height.ceil(),
    );
    picture.dispose();
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    if (mounted && bytes != null) {
      Navigator.pop(
        context,
        'data:image/png;base64,${base64Encode(bytes.buffer.asUint8List())}',
      );
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.title),
    content: SizedBox(
      width: 320,
      height: 160,
      child: LayoutBuilder(
        builder: (context, c) {
          canvasSize = c.biggest;
          return ColoredBox(
            color: Colors.white,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onPanStart: (d) => setState(() => points.add(d.localPosition)),
              onPanUpdate: (d) => setState(() => points.add(d.localPosition)),
              onPanEnd: (_) => points.add(null),
              child: CustomPaint(
                painter: _Ink(List.of(points)),
                size: Size.infinite,
              ),
            ),
          );
        },
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Hủy'),
      ),
      TextButton(
        onPressed: () => setState(points.clear),
        child: const Text('Xóa nét'),
      ),
      FilledButton(
        onPressed: points.length > 1 ? accept : null,
        child: const Text('Dùng chữ ký'),
      ),
    ],
  );
}

class _Ink extends CustomPainter {
  const _Ink(this.points);
  final List<Offset?> points;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.clipRect(Offset.zero & size);
    final paint = Paint()
      ..color = Colors.black
      ..strokeWidth = 2.8
      ..strokeCap = StrokeCap.round;
    for (var i = 1; i < points.length; i++) {
      final a = points[i - 1], b = points[i];
      if (a != null && b != null) canvas.drawLine(a, b, paint);
    }
  }

  @override
  bool shouldRepaint(_Ink oldDelegate) => true;
}
