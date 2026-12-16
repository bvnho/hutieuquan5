import 'package:flutter/material.dart';
import '../odoo.dart';
import '../style.dart';
import 'ui_api.dart';

/// Thanh ngang tỉ lệ: biểu đồ gọn cho điện thoại.
class BarList extends StatelessWidget {
  final List<RowData> groups; // {label, value}
  final bool money;
  final void Function(RowData)? onTap;
  const BarList({super.key, required this.groups, this.money = false, this.onTap});

  @override
  Widget build(BuildContext context) {
    if (groups.isEmpty) {
      return const Padding(
        padding: EdgeInsets.all(16),
        child: Text('Chưa có dữ liệu.', style: TextStyle(color: Colors.black54)),
      );
    }
    final maxV = groups
        .map((g) => ((g['value'] ?? 0) as num).abs())
        .fold<num>(0, (a, b) => a > b ? a : b);
    return Column(
      children: [
        for (final g in groups)
          InkWell(
            onTap: onTap == null ? null : () => onTap!(g),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          '${g['label']}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 13),
                        ),
                      ),
                      Text(
                        money ? money_(g['value']) : fmtNum(g['value'] ?? 0),
                        style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
                      ),
                    ],
                  ),
                  const SizedBox(height: 3),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: LinearProgressIndicator(
                      minHeight: 8,
                      value: maxV == 0 ? 0 : ((g['value'] ?? 0) as num).abs() / maxV,
                      backgroundColor: const Color(0xffeeeef4),
                      color: ((g['value'] ?? 0) as num) < 0 ? Colors.redAccent : odooPrimary,
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

String money_(dynamic v) => money(((v ?? 0) as num));

/// Báo cáo dạng biểu đồ/pivot của web -> chọn "Nhóm theo" và "Số liệu", xem thanh tỉ lệ.
class ReportView extends StatefulWidget {
  final Odoo api;
  final RowData action;
  final String title;
  final bool embedded;
  final Widget? leading;
  const ReportView({
    super.key,
    required this.api,
    required this.action,
    this.title = '',
    this.embedded = false,
    this.leading,
  });
  @override
  State<ReportView> createState() => _ReportViewState();
}

class _ReportViewState extends State<ReportView> {
  RowData? data;
  String error = '';
  String? groupby, measure;

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    setState(() => error = '');
    try {
      int? graphId;
      for (final v in widget.action['views'] as List) {
        if (v[1] == 'graph' && v[0] is int) graphId = v[0];
      }
      final d = await widget.api.uiMap('report', {
        'model': widget.action['model'],
        'domain': widget.action['domain'] ?? [],
        'groupby': groupby ?? false,
        'measure': measure ?? false,
        'view_id': graphId ?? false,
        'context': asMap(widget.action['context']),
      });
      if (mounted) {
        setState(() {
          data = d;
          groupby = d['groupby'];
          measure = d['measure'];
        });
      }
    } catch (e) {
      if (mounted) setState(() => error = '$e');
    }
  }

  Widget picker(String label, List<RowData> options, String? value, ValueChanged<String> onPick) =>
      Expanded(
        child: DropdownButtonFormField<String>(
          initialValue: options.any((o) => o['name'] == value) ? value : null,
          isExpanded: true,
          decoration: InputDecoration(labelText: label, isDense: true),
          items: [
            for (final o in options)
              DropdownMenuItem(value: '${o['name']}', child: Text('${o['string']}', overflow: TextOverflow.ellipsis)),
          ],
          onChanged: (v) {
            if (v != null) onPick(v);
          },
        ),
      );

  @override
  Widget build(BuildContext context) {
    final d = data;
    final body = d == null
        ? (error.isEmpty ? const Center(child: CircularProgressIndicator()) : ErrorBox(error, onRetry: load))
        : RefreshIndicator(
            onRefresh: load,
            child: ListView(
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 24),
              children: [
                Row(
                  children: [
                    picker('Nhóm theo', asList(d['groupbys']), groupby, (v) {
                      groupby = v;
                      load();
                    }),
                    const SizedBox(width: 8),
                    picker('Số liệu', asList(d['measures']), measure, (v) {
                      measure = v;
                      load();
                    }),
                  ],
                ),
                const SizedBox(height: 10),
                Panel(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Expanded(child: Text('Tổng', style: TextStyle(color: Colors.black54))),
                          Text(
                            d['money'] == true ? money_(d['total']) : fmtNum(d['total'] ?? 0),
                            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: odooPrimary),
                          ),
                        ],
                      ),
                      const Divider(),
                      BarList(groups: asList(d['groups']), money: d['money'] == true),
                    ],
                  ),
                ),
              ],
            ),
          );
    return Scaffold(
      appBar: widget.embedded ? null : AppBar(leading: widget.leading, title: Text(widget.title)),
      body: body,
    );
  }
}

/// Báo cáo tổng quan (spreadsheet dashboard của web) -> danh sách dashboard theo nhóm.
class DashboardsPage extends StatefulWidget {
  final Odoo api;
  final Widget? leading;
  final String title;
  const DashboardsPage({super.key, required this.api, this.leading, this.title = 'Báo cáo tổng quan'});
  @override
  State<DashboardsPage> createState() => _DashboardsPageState();
}

class _DashboardsPageState extends State<DashboardsPage> {
  late Future<List<RowData>> future = load();
  Future<List<RowData>> load() async => asList(await widget.api.ui('dashboards'));

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(leading: widget.leading, title: Text(widget.title)),
    body: FutureBuilder<List<RowData>>(
      future: future,
      builder: (context, s) {
        if (s.hasError) return ErrorBox('${s.error}', onRetry: () => setState(() => future = load()));
        if (!s.hasData) return const Center(child: CircularProgressIndicator());
        return ListView(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 24),
          children: [
            for (final g in s.requireData) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 14, 4, 4),
                child: Text(
                  '${g['name']}'.toUpperCase(),
                  style: const TextStyle(color: Colors.black54, fontSize: 12, fontWeight: FontWeight.w700),
                ),
              ),
              for (final d in asList(g['dashboards']))
                Panel(
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute(builder: (_) => DashboardView(api: widget.api, id: d['id'], title: '${d['name']}')),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.insights, color: odooPrimary),
                      const SizedBox(width: 12),
                      Expanded(child: Text('${d['name']}')),
                      const Icon(Icons.chevron_right, color: Colors.black38),
                    ],
                  ),
                ),
            ],
            if (s.requireData.isEmpty)
              const Padding(padding: EdgeInsets.all(24), child: Text('Chưa có báo cáo tổng quan.')),
          ],
        );
      },
    ),
  );
}

class DashboardView extends StatefulWidget {
  final Odoo api;
  final int id;
  final String title;
  const DashboardView({super.key, required this.api, required this.id, required this.title});
  @override
  State<DashboardView> createState() => _DashboardViewState();
}

class _DashboardViewState extends State<DashboardView> {
  late Future<RowData> future = load();
  Future<RowData> load() => widget.api.uiMap('dashboard', {'dashboard_id': widget.id});

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(widget.title)),
    body: FutureBuilder<RowData>(
      future: future,
      builder: (context, s) {
        if (s.hasError) return ErrorBox('${s.error}', onRetry: () => setState(() => future = load()));
        if (!s.hasData) return const Center(child: CircularProgressIndicator());
        final blocks = asList(s.requireData['blocks']);
        return RefreshIndicator(
          onRefresh: () async {
            setState(() => future = load());
            await future;
          },
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 24),
            children: [
              for (final b in blocks)
                Panel(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('${b['title']}', style: const TextStyle(fontWeight: FontWeight.bold)),
                      const SizedBox(height: 6),
                      if (b['kind'] == 'chart')
                        BarList(groups: asList(b['groups']), money: b['money'] == true)
                      else
                        _Table(block: b),
                    ],
                  ),
                ),
              if (blocks.isEmpty)
                const Padding(padding: EdgeInsets.all(24), child: Text('Báo cáo này chưa có số liệu.')),
            ],
          ),
        );
      },
    ),
  );
}

class _Table extends StatelessWidget {
  final RowData block;
  const _Table({required this.block});
  @override
  Widget build(BuildContext context) {
    final cols = [for (final c in block['columns'] as List? ?? []) '$c'];
    final moneyCols = [for (final m in block['money'] as List? ?? []) m == true];
    final rows = asList(block['rows']);
    if (rows.isEmpty) return const Text('Chưa có dữ liệu.', style: TextStyle(color: Colors.black54));
    return Column(
      children: [
        Row(
          children: [
            const Expanded(child: SizedBox()),
            for (final c in cols)
              SizedBox(
                width: 110,
                child: Text(c, textAlign: TextAlign.right, style: const TextStyle(fontSize: 12, color: Colors.black54)),
              ),
          ],
        ),
        for (final r in rows)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(
              children: [
                Expanded(child: Text('${r['label']}', style: const TextStyle(fontSize: 13))),
                for (int i = 0; i < (r['values'] as List).length; i++)
                  SizedBox(
                    width: 110,
                    child: Text(
                      i < moneyCols.length && moneyCols[i] ? money_(r['values'][i]) : fmtNum(r['values'][i] ?? 0),
                      textAlign: TextAlign.right,
                      style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}
