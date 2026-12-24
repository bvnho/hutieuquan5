import 'package:flutter/material.dart';
import '../generic/records.dart';
import '../generic/ui_api.dart';
import '../odoo.dart';
import '../style.dart';
import 'scan.dart';
import '../ui/motion.dart';

Future<dynamic> _bc(Odoo api, String op, [List args = const []]) => api.ui('barcode', {'op': op, 'args': args});

/// Ứng dụng mã vạch kho (Odoo Mates Barcode) bản điện thoại.
class BarcodeApp extends StatefulWidget {
  final Odoo api;
  final Widget? leading;
  final String title;
  const BarcodeApp({super.key, required this.api, this.leading, this.title = 'Mã vạch'});
  @override
  State<BarcodeApp> createState() => _BarcodeAppState();
}

class _BarcodeAppState extends State<BarcodeApp> {
  late Future<RowData> future = load();
  Future<RowData> load() async => asMap(await _bc(widget.api, 'get_home'));

  Future<void> openPicking(int id) async {
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => _PickingScreen(api: widget.api, id: id)));
    if (mounted) setState(() => future = load());
  }

  Future<void> openType(RowData t) async {
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => _PickingList(api: widget.api, typeId: t['id'], title: '${t['name']}', onOpen: openPicking),
    ));
    if (mounted) setState(() => future = load());
  }

  Future<void> scanHome(String code) async {
    try {
      final r = asMap(await _bc(widget.api, 'home_scan', [code]));
      if (r['open'] == 'picking') {
        await openPicking(r['id']);
      } else if (r['open'] == 'type') {
        final home = await future;
        final t = asList(home['operation_types']).firstWhere((x) => x['id'] == r['id'], orElse: () => {'id': r['id'], 'name': 'Phiếu'});
        await openType(t);
      } else if (mounted) {
        toast(context, '${r['message'] ?? 'Không nhận ra mã $code'}');
      }
    } catch (e) {
      if (mounted) toast(context, '$e');
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(leading: widget.leading, title: Text(widget.title)),
    body: FutureBuilder<RowData>(
      future: future,
      builder: (context, s) {
        if (s.hasError) return ErrorBox('${s.error}', onRetry: () => setState(() => future = load()));
        if (!s.hasData) return const SkeletonList();
        final types = asList(s.requireData['operation_types']);
        return RefreshIndicator(
          onRefresh: () async {
            setState(() => future = load());
            await future;
          },
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 24),
            children: [
              ScanField(onCode: scanHome, hint: 'Quét mã phiếu hoặc loại hoạt động'),
              const SizedBox(height: 8),
              for (final t in types)
                Panel(
                  onTap: () => openType(t),
                  child: Row(
                    children: [
                      Icon(
                        t['code'] == 'incoming' ? Icons.call_received : t['code'] == 'outgoing' ? Icons.call_made : Icons.sync_alt,
                        color: odooPrimary,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('${t['name']}', style: const TextStyle(fontWeight: FontWeight.w600)),
                            Text('${t['warehouse']}', style: TextStyle(fontSize: 12, color: brandMuted)),
                          ],
                        ),
                      ),
                      if ((t['late'] ?? 0) > 0)
                        Padding(padding: const EdgeInsets.only(right: 6), child: Text('${t['late']} trễ', style: TextStyle(color: errorRed, fontSize: 12))),
                      Chip(label: Text('${t['ready'] ?? 0} sẵn sàng'), visualDensity: VisualDensity.compact),
                    ],
                  ),
                ),
            ],
          ),
        );
      },
    ),
  );
}

class _PickingList extends StatefulWidget {
  final Odoo api;
  final int typeId;
  final String title;
  final Future<void> Function(int) onOpen;
  const _PickingList({required this.api, required this.typeId, required this.title, required this.onOpen});
  @override
  State<_PickingList> createState() => _PickingListState();
}

class _PickingListState extends State<_PickingList> {
  String search = '';
  late Future<RowData> future = load();
  Future<RowData> load() async => asMap(await _bc(widget.api, 'get_pickings', [widget.typeId, search]));

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(widget.title)),
    floatingActionButton: FloatingActionButton(
      heroTag: null,
      backgroundColor: brandFill,
      foregroundColor: Colors.white,
      onPressed: () async {
        try {
          final r = await _bc(widget.api, 'new_picking', [widget.typeId]);
          final id = r is Map ? (r['id'] ?? asMap(r['picking'])['id']) : r;
          if (id is int) await widget.onOpen(id);
          if (mounted) setState(() => future = load());
        } catch (e) {
          if (context.mounted) toast(context, '$e');
        }
      },
      child: const Icon(Icons.add),
    ),
    body: Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
          child: TextField(
            textInputAction: TextInputAction.search,
            onSubmitted: (v) => setState(() {
              search = v;
              future = load();
            }),
            decoration: const InputDecoration(isDense: true, prefixIcon: Icon(Icons.search), hintText: 'Tìm phiếu, đối tác, sản phẩm'),
          ),
        ),
        Expanded(
          child: FutureBuilder<RowData>(
            future: future,
            builder: (context, s) {
              if (s.hasError) return ErrorBox('${s.error}', onRetry: () => setState(() => future = load()));
              if (!s.hasData) return const SkeletonList();
              final list = asList(s.requireData['pickings']);
              return ListView(
                padding: const EdgeInsets.fromLTRB(12, 4, 12, 88),
                children: [
                  for (final p in list)
                    Panel(
                      onTap: () async {
                        await widget.onOpen(p['id']);
                        if (mounted) setState(() => future = load());
                      },
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text('${p['name']}', style: const TextStyle(fontWeight: FontWeight.w600)),
                                Text(
                                  [p['partner'], p['origin'], '${p['products']} sản phẩm'].where((x) => '${x ?? ''}'.isNotEmpty).join(' · '),
                                  style: TextStyle(fontSize: 12, color: brandMuted),
                                ),
                              ],
                            ),
                          ),
                          Text('${p['state_label']}', style: TextStyle(fontSize: 12, color: p['late'] == true ? errorRed : odooPrimary)),
                        ],
                      ),
                    ),
                  if (list.isEmpty) const Padding(padding: EdgeInsets.all(24), child: Text('Không có phiếu cần xử lý.', textAlign: TextAlign.center)),
                ],
              );
            },
          ),
        ),
      ],
    ),
  );
}

class _PickingScreen extends StatefulWidget {
  final Odoo api;
  final int id;
  const _PickingScreen({required this.api, required this.id});
  @override
  State<_PickingScreen> createState() => _PickingScreenState();
}

class _PickingScreenState extends State<_PickingScreen> {
  RowData? picking;
  RowData scanState = {};
  String message = '', kind = 'info';
  bool busy = false;

  @override
  void initState() {
    super.initState();
    _apply(_bc(widget.api, 'get_picking', [widget.id]), raw: true);
  }

  Future<void> _apply(Future<dynamic> call, {bool raw = false}) async {
    setState(() => busy = true);
    try {
      final r = asMap(await call);
      if (!mounted) return;
      if (r['done'] == true) {
        toast(context, '${r['message']}');
        Navigator.of(context).pop(true);
        return;
      }
      setState(() {
        if (raw) {
          picking = r;
        } else {
          picking = asMap(r['picking']);
          scanState = asMap(r['state']);
          message = '${r['message'] ?? ''}';
          kind = '${r['type'] ?? 'info'}';
        }
      });
      final action = r['action'];
      if (action is Map && action['type'] != 'done') {
        await Navigator.of(context).push(MaterialPageRoute(
          fullscreenDialog: true,
          builder: (_) => ActionView(api: widget.api, action: asMap(action)),
        ));
        if (mounted) await _apply(_bc(widget.api, 'get_picking', [widget.id]), raw: true);
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          message = '$e';
          kind = 'error';
        });
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = picking;
    final progress = asMap(p?['progress']);
    return Scaffold(
      appBar: AppBar(title: Text(p == null ? 'Phiếu' : '${p['name']}')),
      body: p == null
          ? (message.isEmpty ? const Center(child: CircularProgressIndicator()) : ErrorBox(message))
          : ListView(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 24),
              children: [
                Text(
                  [p['partner'], p['origin'], p['state_label']].where((x) => '${x ?? ''}'.isNotEmpty).join(' · '),
                  style: TextStyle(color: brandMuted),
                ),
                const SizedBox(height: 6),
                LinearProgressIndicator(
                  value: (progress['demand'] ?? 0) == 0 ? 0 : ((progress['done'] ?? 0) / progress['demand']).clamp(0, 1).toDouble(),
                  minHeight: 6,
                ),
                Text('Đã quét ${fmtNum(progress['done'] ?? 0)} / ${fmtNum(progress['demand'] ?? 0)}', style: const TextStyle(fontSize: 12)),
                const SizedBox(height: 8),
                ScanField(onCode: (code) => _apply(_bc(widget.api, 'picking_scan', [widget.id, code, scanState]))),
                if (message.isNotEmpty)
                  Container(
                    margin: const EdgeInsets.only(top: 8),
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: kind == 'error' ? errorRed.withValues(alpha: .14) : kind == 'success' ? successGreen.withValues(alpha: .14) : brandTint,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(message),
                  ),
                const SizedBox(height: 6),
                for (final l in asList(p['lines']))
                  Panel(
                    padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
                    child: Row(
                      children: [
                        Icon(l['complete'] == true ? Icons.check_circle : Icons.radio_button_unchecked,
                            color: l['complete'] == true ? successGreen : controlBorder),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('${asMap(l['product'])['name']}', style: const TextStyle(fontWeight: FontWeight.w600)),
                              Text(
                                [asMap(l['group'])['name'], l['lot'], l['result_package']].where((x) => '${x ?? ''}'.isNotEmpty).join(' · '),
                                style: TextStyle(fontSize: 12, color: brandMuted),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          onPressed: busy || (l['done'] ?? 0) <= 0
                              ? null
                              : () => _apply(_bc(widget.api, 'picking_set_qty', [widget.id, l['id'], (l['done'] as num) - 1, scanState])),
                          icon: const Icon(Icons.remove_circle_outline),
                        ),
                        Text('${fmtNum(l['done'] ?? 0)}/${fmtNum(l['demand'] ?? 0)} ${l['uom']}'),
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          onPressed: busy ? null : () => _apply(_bc(widget.api, 'picking_set_qty', [widget.id, l['id'], (l['done'] as num) + 1, scanState])),
                          icon: Icon(Icons.add_circle_outline, color: odooPrimary),
                        ),
                      ],
                    ),
                  ),
                for (final m in asList(p['missing']))
                  Panel(
                    child: Text('Chưa giữ hàng: ${asMap(m['product'])['name']} · ${fmtNum(m['demand'] ?? 0)} ${m['uom']}',
                        style: TextStyle(color: warnOrange)),
                  ),
              ],
            ),
      bottomNavigationBar: p == null
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 6, 12, 10),
                child: FilledButton(
                  style: FilledButton.styleFrom(backgroundColor: successFill, minimumSize: const Size.fromHeight(52)),
                  onPressed: busy ? null : () => _apply(_bc(widget.api, 'picking_validate', [widget.id, scanState])),
                  child: const Text('Xác nhận phiếu'),
                ),
              ),
            ),
    );
  }
}
