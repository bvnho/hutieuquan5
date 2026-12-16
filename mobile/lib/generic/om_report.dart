import 'package:flutter/material.dart';
import '../odoo.dart';
import '../style.dart';
import 'records.dart';
import 'ui_api.dart';

/// Báo cáo động kế toán (Odoo Mates: lãi lỗ, cân đối, sổ cái, tuổi nợ, B01/B02…) bản điện thoại:
/// chọn kỳ, dòng gập/mở theo cấp, bấm dòng chi tiết để xem bút toán.
class OmReportView extends StatefulWidget {
  final Odoo api;
  final String model;
  final dynamic variant;
  final String title;
  final Widget? leading;
  const OmReportView({
    super.key,
    required this.api,
    required this.model,
    this.variant,
    this.title = '',
    this.leading,
  });
  @override
  State<OmReportView> createState() => _OmReportViewState();
}

class _OmReportViewState extends State<OmReportView> {
  RowData? report;
  RowData options = {};
  final children = <String, List<RowData>>{};
  final open = <String>{};
  String error = '';
  bool loading = true;

  @override
  void initState() {
    super.initState();
    if (widget.variant != null && widget.variant != false) options['variant'] = widget.variant;
    load();
  }

  Future<dynamic> call(String op, List args, [RowData kwargs = const {}]) =>
      widget.api.ui('om_report', {'model': widget.model, 'op': op, 'args': args, 'kwargs': kwargs});

  Future<void> load() async {
    setState(() {
      loading = true;
      error = '';
    });
    try {
      final r = asMap(await call('om_get_report', [options], {'expanded': [], 'auto_unfold': true}));
      children.clear();
      open.clear();
      asMap(r['children']).forEach((k, v) {
        children[k] = asList(asMap(v)['lines']);
        open.add(k);
      });
      if (mounted) {
        setState(() {
          report = r;
          options = asMap(r['options']);
        });
      }
    } catch (e) {
      if (mounted) setState(() => error = '$e');
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> toggle(RowData line) async {
    final id = '${line['id']}';
    if (open.contains(id)) {
      setState(() => open.remove(id));
      return;
    }
    if (!children.containsKey(id)) {
      try {
        final r = asMap(await call('om_get_children', [options, id]));
        children[id] = asList(r['lines']);
      } catch (e) {
        if (mounted) toast(context, '$e');
        return;
      }
    }
    if (mounted) setState(() => open.add(id));
  }

  Future<void> drill(RowData line) async {
    try {
      final a = asMap(await call('om_open_line', [options, line['id']]));
      if (!mounted || a['type'] == 'done') return;
      await ActionView.open(context, widget.api, action: a, title: '${line['name']}');
    } catch (e) {
      if (mounted) toast(context, '$e');
    }
  }

  List<RowData> get columns =>
      asList(report?['columns']).where((c) => c['visible'] != false && c['detail_only'] != true).toList();

  String cell(RowData col, dynamic v) {
    if (v == null || v == false) return '';
    if (v is! num) return '$v';
    if (col['blank_zero'] == true && v == 0) return '';
    return col['type'] == 'monetary' ? money(v) : fmtNum(v);
  }

  Iterable<Widget> rows(List<RowData> lines) sync* {
    for (final l in lines) {
      final id = '${l['id']}';
      final level = (l['level'] ?? 0) as int;
      final group = l['has_children'] == true;
      final cols = columns;
      yield InkWell(
        onTap: group ? () => toggle(l) : (l['drill'] == true ? () => drill(l) : null),
        child: Container(
          padding: EdgeInsets.fromLTRB(8.0 + level * 14, 9, 10, 9),
          decoration: BoxDecoration(
            color: level == 0 ? const Color(0xfff1f0f7) : Colors.white,
            border: const Border(bottom: BorderSide(color: Color(0xffeeeef2))),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: 20,
                child: group
                    ? Icon(open.contains(id) ? Icons.expand_more : Icons.chevron_right, size: 18, color: Colors.black54)
                    : null,
              ),
              Expanded(
                child: Text(
                  '${l['name']}',
                  style: TextStyle(fontSize: 13.5, fontWeight: group ? FontWeight.w600 : FontWeight.normal,
                      color: l['drill'] == true && !group ? odooPrimary : null),
                ),
              ),
              const SizedBox(width: 8),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  for (final c in cols.take(3))
                    Text(
                      cols.length > 1 ? '${c['label']}: ${cell(c, asMap(l['values'])[c['key']])}' : cell(c, asMap(l['values'])[c['key']]),
                      style: TextStyle(fontSize: 13, fontWeight: group ? FontWeight.w600 : FontWeight.normal),
                    ),
                ],
              ),
            ],
          ),
        ),
      );
      if (group && open.contains(id)) yield* rows(children[id] ?? const []);
    }
  }

  @override
  Widget build(BuildContext context) {
    final r = report;
    final presets = asList(r?['date_presets']);
    return Scaffold(
      appBar: AppBar(
        leading: widget.leading,
        title: Text(r?['name'] is String ? '${r!['name']}' : widget.title),
        actions: [IconButton(onPressed: load, icon: const Icon(Icons.refresh))],
      ),
      body: r == null
          ? (loading ? const Center(child: CircularProgressIndicator()) : ErrorBox(error, onRetry: load))
          : Column(
              children: [
                if (presets.isNotEmpty)
                  SizedBox(
                    height: 50,
                    child: ListView(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.fromLTRB(10, 8, 10, 4),
                      children: [
                        for (final p in presets)
                          Padding(
                            padding: const EdgeInsets.only(right: 6),
                            child: ChoiceChip(
                              label: Text('${p['label']}'),
                              selected: options['date_preset'] == p['key'],
                              onSelected: (_) {
                                options = {...options, 'date_preset': p['key'], 'date_from': false, 'date_to': false};
                                load();
                              },
                            ),
                          ),
                      ],
                    ),
                  ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 2, 14, 6),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          [if (options['date_from'] is String) '${options['date_from']}', if (options['date_to'] is String) '${options['date_to']}'].join(' → '),
                          style: const TextStyle(color: Colors.black54, fontSize: 12),
                        ),
                      ),
                      if (loading) const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2)),
                    ],
                  ),
                ),
                if (error.isNotEmpty) Text(error, style: const TextStyle(color: Colors.red)),
                Expanded(
                  child: RefreshIndicator(
                    onRefresh: load,
                    child: ListView(
                      physics: const AlwaysScrollableScrollPhysics(),
                      children: [
                        ...rows(asList(r['lines'])),
                        if (asList(r['lines']).isEmpty)
                          const Padding(padding: EdgeInsets.all(24), child: Text('Không có số liệu trong kỳ này.', textAlign: TextAlign.center)),
                        if ('${r['notice'] ?? ''}'.isNotEmpty && r['notice'] != false)
                          Padding(padding: const EdgeInsets.all(12), child: Text('${r['notice']}', style: const TextStyle(color: Colors.black54))),
                      ],
                    ),
                  ),
                ),
              ],
            ),
    );
  }
}
