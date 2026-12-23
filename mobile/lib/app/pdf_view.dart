import 'package:flutter/material.dart';
import 'package:pdfx/pdfx.dart';

import '../generic/ui_api.dart';
import '../odoo.dart';

/// Xem PDF của Odoo (mẫu in, tệp đính kèm) ngay trong app: phóng to, lật trang.
class PdfViewPage extends StatefulWidget {
  final Odoo api;
  final String path;
  final String title;
  const PdfViewPage({super.key, required this.api, required this.path, required this.title});

  static Future<void> open(BuildContext context, Odoo api, String path, String title) =>
      Navigator.of(context).push(
        MaterialPageRoute(builder: (_) => PdfViewPage(api: api, path: path, title: title)),
      );

  @override
  State<PdfViewPage> createState() => _PdfViewPageState();
}

class _PdfViewPageState extends State<PdfViewPage> {
  PdfControllerPinch? controller;
  String error = '';
  int page = 1, pages = 0;

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    try {
      final bytes = await widget.api.odooPdf(widget.path);
      if (!mounted) return;
      setState(() => controller = PdfControllerPinch(document: PdfDocument.openData(bytes)));
    } catch (e) {
      if (mounted) setState(() => error = '$e');
    }
  }

  @override
  void dispose() {
    controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(widget.title),
      actions: [
        if (pages > 0)
          Center(
            child: Padding(
              padding: const EdgeInsets.only(right: 16),
              child: Text('$page/$pages'),
            ),
          ),
      ],
    ),
    body: controller == null
        ? (error.isEmpty ? const Center(child: CircularProgressIndicator()) : ErrorBox(error, onRetry: load))
        : PdfViewPinch(
            controller: controller!,
            onDocumentLoaded: (doc) => setState(() => pages = doc.pagesCount),
            onPageChanged: (p) => setState(() => page = p),
          ),
  );
}

/// Đường dẫn nội bộ của Odoo có bản app tương ứng: PDF hoặc mở một hành động/bản ghi.
/// Trả về null nếu không nhận ra.
({String? pdf, int? action, int? record})? odooLink(Odoo api, Object? url) {
  if (url is! String) return null;
  final uri = Uri.tryParse(url);
  if (uri == null) return null;
  const local = {'localhost', '127.0.0.1', '10.0.2.2'};
  if (uri.hasAuthority &&
      uri.origin != api.server.origin &&
      !(local.contains(uri.host) && local.contains(api.server.host))) {
    return null;
  }
  final path = uri.path;
  if (path.startsWith('/report/pdf/') || path.startsWith('/web/content/')) {
    return (pdf: uri.hasQuery ? '$path?${uri.query}' : path, action: null, record: null);
  }
  final m = RegExp(r'^/odoo/action-(\d+)(?:/(\d+))?').firstMatch(path);
  if (m != null) {
    return (pdf: null, action: int.parse(m[1]!), record: m[2] == null ? null : int.parse(m[2]!));
  }
  return null;
}
