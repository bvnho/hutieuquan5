import 'package:flutter/material.dart';
import '../generic/ui_api.dart';
import '../odoo.dart';
import '../style.dart';

Future<dynamic> _rec(Odoo api, String op, {int? id, List args = const [], RowData kwargs = const {}}) =>
    api.ui('rec', {'op': op, 'record_id': id ?? false, 'args': args, 'kwargs': kwargs});

/// Đối soát ngân hàng (màn hình Odoo Mates trên web) bản điện thoại.
class BankRecPage extends StatefulWidget {
  final Odoo api;
  final Widget? leading;
  final String title;
  const BankRecPage({super.key, required this.api, this.leading, this.title = 'Đối soát ngân hàng'});
  @override
  State<BankRecPage> createState() => _BankRecPageState();
}

class _BankRecPageState extends State<BankRecPage> {
  String state = 'to_reconcile', search = '';
  int? journal;
  List<RowData> journals = [], rows = [];
  int count = 0;
  bool loading = true;
  String error = '';

  @override
  void initState() {
    super.initState();
    widget.api.ui('rec_journals').then((j) {
      if (mounted) setState(() => journals = asList(j));
    }).catchError((_) {});
    load();
  }

  Future<void> load() async {
    setState(() {
      loading = true;
      error = '';
    });
    try {
      final r = asMap(await _rec(widget.api, 'search', kwargs: {
        'journal_id': journal ?? false,
        'search': search,
        'state': state,
        'limit': 80,
      }));
      if (mounted) {
        setState(() {
          rows = asList(r['transactions']);
          count = r['count'] ?? rows.length;
        });
      }
    } catch (e) {
      if (mounted) setState(() => error = '$e');
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> autoReconcile() async {
    try {
      final n = await _rec(widget.api, 'auto', args: [rows.map((r) => r['id']).toList()]);
      if (mounted) toast(context, 'Đã tự đối soát $n giao dịch.');
      await load();
    } catch (e) {
      if (mounted) toast(context, '$e');
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      leading: widget.leading,
      title: Text(widget.title),
      actions: [
        if (state == 'to_reconcile' && rows.isNotEmpty)
          IconButton(tooltip: 'Tự động đối soát', onPressed: autoReconcile, icon: const Icon(Icons.auto_fix_high)),
      ],
    ),
    body: Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
          child: SegmentedButton<String>(
            showSelectedIcon: false,
            segments: const [
              ButtonSegment(value: 'to_reconcile', label: Text('Cần đối soát')),
              ButtonSegment(value: 'to_review', label: Text('Cần rà soát')),
              ButtonSegment(value: 'reconciled', label: Text('Đã xong')),
            ],
            selected: {state},
            onSelectionChanged: (s) {
              state = s.first;
              load();
            },
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  textInputAction: TextInputAction.search,
                  onSubmitted: (v) {
                    search = v;
                    load();
                  },
                  decoration: const InputDecoration(isDense: true, prefixIcon: Icon(Icons.search), hintText: 'Nội dung, đối tác, số tiền'),
                ),
              ),
              if (journals.length > 1) ...[
                const SizedBox(width: 8),
                DropdownButton<int?>(
                  value: journal,
                  hint: const Text('Sổ'),
                  items: [
                    const DropdownMenuItem(value: null, child: Text('Tất cả sổ')),
                    for (final j in journals) DropdownMenuItem(value: j['id'] as int, child: Text('${j['name']}')),
                  ],
                  onChanged: (v) {
                    journal = v;
                    load();
                  },
                ),
              ],
            ],
          ),
        ),
        Expanded(
          child: loading
              ? const Center(child: CircularProgressIndicator())
              : error.isNotEmpty
              ? ErrorBox(error, onRetry: load)
              : RefreshIndicator(
                  onRefresh: load,
                  child: ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.fromLTRB(12, 8, 12, 24),
                    children: [
                      Text('$count giao dịch', style: const TextStyle(color: Colors.black54)),
                      for (final t in rows)
                        Panel(
                          onTap: () async {
                            await Navigator.of(context).push(
                              MaterialPageRoute(builder: (_) => _TransactionPage(api: widget.api, id: t['id'])),
                            );
                            load();
                          },
                          child: Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text('${t['label']}'.isEmpty ? '(không nội dung)' : '${t['label']}',
                                        style: const TextStyle(fontWeight: FontWeight.w600)),
                                    Text(
                                      [t['date_display'], t['partner_name'], t['journal_name']].where((x) => '${x ?? ''}'.isNotEmpty).join(' · '),
                                      style: const TextStyle(fontSize: 12, color: Colors.black54),
                                    ),
                                  ],
                                ),
                              ),
                              Text(
                                money_(t['amount']),
                                style: TextStyle(fontWeight: FontWeight.bold, color: ((t['amount'] ?? 0) as num) < 0 ? Colors.red : successGreen),
                              ),
                            ],
                          ),
                        ),
                      if (rows.isEmpty) const Padding(padding: EdgeInsets.all(24), child: Text('Không có giao dịch.', textAlign: TextAlign.center)),
                    ],
                  ),
                ),
        ),
      ],
    ),
  );
}

String money_(dynamic v) => money(((v ?? 0) as num));

class _TransactionPage extends StatefulWidget {
  final Odoo api;
  final int id;
  const _TransactionPage({required this.api, required this.id});
  @override
  State<_TransactionPage> createState() => _TransactionPageState();
}

class _TransactionPageState extends State<_TransactionPage> {
  RowData? data, preview;
  List<RowData> candidates = [], models = [], writeoffs = [];
  final picked = <int, RowData>{}; // aml_id -> candidate
  bool busy = false;
  String error = '', search = '';

  RowData get t => asMap(data?['transaction']);
  RowData proposal() => {
    'partner_id': t['partner_id'] ?? false,
    'matches': [for (final id in picked.keys) {'aml_id': id, 'amount': null}],
    'writeoffs': writeoffs,
  };

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    try {
      final d = asMap(await _rec(widget.api, 'get', id: widget.id));
      picked.clear();
      writeoffs = [];
      for (final m in asList(asMap(d['suggestion'])['matches'])) {
        picked[m['aml_id']] = asMap(m['candidate']);
      }
      models = asList(d['models']);
      if (!mounted) return;
      setState(() => data = d);
      if (t['is_reconciled'] != true) {
        await Future.wait([loadCandidates(), refresh()]);
      }
    } catch (e) {
      if (mounted) setState(() => error = '$e');
    }
  }

  Future<void> loadCandidates() async {
    final c = asList(await _rec(widget.api, 'candidates', id: widget.id, kwargs: {'search': search.isEmpty ? false : search}));
    if (mounted) setState(() => candidates = c);
  }

  Future<void> refresh() async {
    final p = asMap(await _rec(widget.api, 'preview', id: widget.id, args: [proposal()]));
    if (mounted) setState(() => preview = p);
  }

  Future<void> run(Future<void> Function() task) async {
    setState(() => busy = true);
    try {
      await task();
    } catch (e) {
      if (mounted) toast(context, '$e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> applyModel(RowData m) => run(() async {
    writeoffs = asList(await _rec(widget.api, 'writeoffs', id: widget.id, args: [m['id'], proposal()]));
    await refresh();
  });

  @override
  Widget build(BuildContext context) {
    final d = data;
    if (d == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Giao dịch')),
        body: error.isEmpty ? const Center(child: CircularProgressIndicator()) : ErrorBox(error, onRetry: load),
      );
    }
    final done = t['is_reconciled'] == true;
    final p = preview;
    return Scaffold(
      appBar: AppBar(title: Text('${t['date_display']} · ${money_(t['amount'])}')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 24),
        children: [
          Panel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('${t['label']}', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                Text('${t['partner_name']} · ${t['journal_name']}', style: const TextStyle(color: Colors.black54)),
                const SizedBox(height: 6),
                Text(money_(t['amount']), style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: odooPrimary)),
                if (done) const Text('✓ Đã đối soát', style: TextStyle(color: successGreen)),
              ],
            ),
          ),
          if (done) ...[
            const Padding(padding: EdgeInsets.fromLTRB(4, 10, 4, 4), child: Text('Bút toán đối ứng', style: TextStyle(fontWeight: FontWeight.bold))),
            for (final l in asList(d['entry_lines']))
              Panel(
                child: Row(
                  children: [
                    Expanded(child: Text('${l['account_display']}\n${l['label']}', style: const TextStyle(fontSize: 13))),
                    Text(money_(l['balance'])),
                  ],
                ),
              ),
          ] else ...[
            if (models.isNotEmpty) ...[
              const Padding(padding: EdgeInsets.fromLTRB(4, 10, 4, 4), child: Text('Mẫu đối soát', style: TextStyle(fontWeight: FontWeight.bold))),
              Wrap(
                spacing: 6,
                children: [
                  for (final m in models)
                    ActionChip(
                      avatar: m['applicable'] == true ? const Icon(Icons.star, size: 16, color: Colors.amber) : null,
                      label: Text('${m['name']}'),
                      onPressed: busy ? null : () => applyModel(m),
                    ),
                ],
              ),
            ],
            const Padding(padding: EdgeInsets.fromLTRB(4, 10, 4, 4), child: Text('Chọn chứng từ khớp', style: TextStyle(fontWeight: FontWeight.bold))),
            TextField(
              textInputAction: TextInputAction.search,
              onSubmitted: (v) {
                search = v;
                loadCandidates();
              },
              decoration: const InputDecoration(isDense: true, prefixIcon: Icon(Icons.search), hintText: 'Tìm hóa đơn, đối tác, số tiền'),
            ),
            for (final c in {...picked.values.map((x) => x['id']), ...candidates.map((x) => x['id'])}
                .map((id) => picked[id] ?? candidates.firstWhere((x) => x['id'] == id)))
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                value: picked.containsKey(c['id']),
                onChanged: busy
                    ? null
                    : (on) {
                        setState(() => on == true ? picked[c['id']] = c : picked.remove(c['id']));
                        run(refresh);
                      },
                title: Text('${c['move_name']} · ${money_(c['residual_transaction'])}', style: const TextStyle(fontSize: 14)),
                subtitle: Text(
                  [c['partner_name'], c['date_display'], c['label']].where((x) => '${x ?? ''}'.isNotEmpty).join(' · '),
                  style: const TextStyle(fontSize: 12),
                ),
              ),
            if (p != null) ...[
              const Divider(),
              for (final l in asList(p['lines']))
                Text('• ${l['account_display']}: ${money_(l['amount_transaction'])}', style: const TextStyle(fontSize: 13)),
              const SizedBox(height: 6),
              Text(
                p['is_complete'] == true ? 'Đã khớp đủ.' : 'Còn lại: ${money_(p['remaining'])}',
                style: TextStyle(fontWeight: FontWeight.bold, color: p['is_complete'] == true ? successGreen : Colors.deepOrange),
              ),
            ],
          ],
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 6, 12, 10),
          child: Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: busy ? null : () => run(() async {
                    await _rec(widget.api, 'review', id: widget.id, args: [t['review_state'] != 'todo']);
                    if (mounted) toast(this.context, t['review_state'] != 'todo' ? 'Đã đánh dấu cần rà soát.' : 'Đã rà soát.');
                    await load();
                  }),
                  child: Text(t['review_state'] == 'todo' ? 'Đánh dấu đã rà soát' : 'Cần rà soát'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: FilledButton(
                  style: FilledButton.styleFrom(backgroundColor: done ? Colors.deepOrange : successGreen),
                  onPressed: busy || (!done && p?['is_complete'] != true)
                      ? null
                      : () => run(() async {
                          final r = asMap(await _rec(widget.api, done ? 'undo' : 'validate', id: widget.id, args: done ? [] : [proposal()]));
                          if (mounted) {
                            setState(() => data = r);
                            toast(this.context, done ? 'Đã hoàn tác đối soát.' : 'Đã đối soát.');
                          }
                          await load();
                        }),
                  child: Text(done ? 'Hoàn tác' : 'Xác nhận'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Hạng mục còn mở (đối chiếu công nợ phải thu/phải trả).
class OpenItemsPage extends StatefulWidget {
  final Odoo api;
  final Widget? leading;
  final String title;
  const OpenItemsPage({super.key, required this.api, this.leading, this.title = 'Hạng mục còn mở'});
  @override
  State<OpenItemsPage> createState() => _OpenItemsPageState();
}

class _OpenItemsPageState extends State<OpenItemsPage> {
  String type = 'receivable';
  late Future<RowData> future = load();
  Future<RowData> load() async => asMap(await _rec(widget.api, 'groups', kwargs: {'account_type': type}));

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(leading: widget.leading, title: Text(widget.title)),
    body: Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
          child: SegmentedButton<String>(
            showSelectedIcon: false,
            segments: const [
              ButtonSegment(value: 'receivable', label: Text('Phải thu')),
              ButtonSegment(value: 'payable', label: Text('Phải trả')),
            ],
            selected: {type},
            onSelectionChanged: (s) => setState(() {
              type = s.first;
              future = load();
            }),
          ),
        ),
        Expanded(
          child: FutureBuilder<RowData>(
            future: future,
            builder: (context, s) {
              if (s.hasError) return ErrorBox('${s.error}', onRetry: () => setState(() => future = load()));
              if (!s.hasData) return const Center(child: CircularProgressIndicator());
              final groups = asList(s.requireData['groups']);
              return ListView(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 24),
                children: [
                  for (final g in groups)
                    Panel(
                      onTap: () async {
                        await Navigator.of(context).push(MaterialPageRoute(
                          builder: (_) => _OpenItemLines(api: widget.api, group: g),
                        ));
                        setState(() => future = load());
                      },
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text('${g['partner_name']}', style: const TextStyle(fontWeight: FontWeight.w600)),
                                Text('${g['account_display']} · ${g['count']} dòng', style: const TextStyle(fontSize: 12, color: Colors.black54)),
                              ],
                            ),
                          ),
                          Text(money_(g['residual']), style: const TextStyle(fontWeight: FontWeight.bold, color: odooPrimary)),
                        ],
                      ),
                    ),
                  if (groups.isEmpty) const Padding(padding: EdgeInsets.all(24), child: Text('Không còn hạng mục nào cần đối chiếu.', textAlign: TextAlign.center)),
                ],
              );
            },
          ),
        ),
      ],
    ),
  );
}

class _OpenItemLines extends StatefulWidget {
  final Odoo api;
  final RowData group;
  const _OpenItemLines({required this.api, required this.group});
  @override
  State<_OpenItemLines> createState() => _OpenItemLinesState();
}

class _OpenItemLinesState extends State<_OpenItemLines> {
  RowData? data;
  final picked = <int>{};
  bool busy = false;

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    final d = asMap(await _rec(widget.api, 'lines', kwargs: {
      'partner_id': widget.group['partner_id'] ?? false,
      'account_id': widget.group['account_id'],
    }));
    if (!mounted) return;
    setState(() {
      data = d;
      picked
        ..clear()
        ..addAll([for (final id in d['suggestion'] as List? ?? []) id as int]);
    });
  }

  num get sum => asList(data?['lines']).where((l) => picked.contains(l['id'])).fold<num>(0, (s, l) => s + (l['amount_residual'] as num));

  @override
  Widget build(BuildContext context) {
    final lines = asList(data?['lines']);
    return Scaffold(
      appBar: AppBar(title: Text('${widget.group['partner_name']}')),
      body: data == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 24),
              children: [
                Text('Nợ ${money_(data!['debit'])} · Có ${money_(data!['credit'])}', style: const TextStyle(color: Colors.black54)),
                for (final l in lines)
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    value: picked.contains(l['id']),
                    onChanged: (on) => setState(() => on == true ? picked.add(l['id']) : picked.remove(l['id'])),
                    title: Text('${l['move_name']} · ${money_(l['amount_residual'])}'),
                    subtitle: Text([l['date_display'], l['label']].where((x) => '${x ?? ''}'.isNotEmpty).join(' · ')),
                  ),
              ],
            ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 6, 12, 10),
          child: FilledButton(
            style: FilledButton.styleFrom(backgroundColor: successGreen, minimumSize: const Size.fromHeight(50)),
            onPressed: busy || picked.length < 2
                ? null
                : () async {
                    setState(() => busy = true);
                    try {
                      await _rec(widget.api, 'match', args: [picked.toList()]);
                      if (context.mounted) toast(context, 'Đã đối chiếu.');
                      await load();
                    } catch (e) {
                      if (context.mounted) toast(context, '$e');
                    } finally {
                      if (mounted) setState(() => busy = false);
                    }
                  },
            child: Text('Đối chiếu ${picked.length} dòng · chênh ${money_(sum)}'),
          ),
        ),
      ),
    );
  }
}
