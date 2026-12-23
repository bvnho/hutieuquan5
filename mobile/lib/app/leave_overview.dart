import 'package:flutter/material.dart';

import '../generic/ui_api.dart';
import '../odoo.dart';

/// The Odoo Time Off Overview rendered as a month of absences on a phone.
class LeaveOverviewPage extends StatefulWidget {
  const LeaveOverviewPage({
    super.key,
    required this.api,
    required this.action,
    required this.openList,
  });

  final Odoo api;
  final RowData action;
  /// Mở danh sách native đầy đủ của cùng dữ liệu.
  final VoidCallback openList;

  @override
  State<LeaveOverviewPage> createState() => _LeaveOverviewPageState();
}

class _LeaveOverviewPageState extends State<LeaveOverviewPage> {
  DateTime month = DateTime(DateTime.now().year, DateTime.now().month);
  late Future<List<RowData>> result = load();

  String date(DateTime value) => value.toIso8601String().substring(0, 10);

  Future<List<RowData>> load() async {
    final ctx = asMap(widget.action['context']);
    final uid = widget.api.userContext['uid'];
    final raw = await widget.api.rpc('dataset/call_kw', {
      'model': 'hr.leave.report.calendar',
      'method': 'search_read',
      'args': [
        [
          ...((widget.action['domain'] as List?) ?? []),
          [
            'start_datetime',
            '<',
            '${date(DateTime(month.year, month.month + 1))} 00:00:00',
          ],
          ['stop_datetime', '>=', '${date(month)} 00:00:00'],
          if (ctx['search_default_my_team'] == 1 && uid is int) ...[
            '|',
            ['employee_id.user_id', '=', uid],
            ['employee_id.parent_id.user_id', '=', uid],
          ],
          [
            'state',
            'in',
            ['confirm', 'validate1', 'validate'],
          ],
        ],
      ],
      'kwargs': {
        'fields': ['name', 'start_datetime', 'stop_datetime', 'state'],
        'order': 'start_datetime ASC, id ASC',
        'limit': 501,
        'context': {...widget.api.userContext, ...ctx},
      },
    });
    return asList(raw);
  }

  void move(int offset) => setState(() {
    month = DateTime(month.year, month.month + offset);
    result = load();
  });

  String shortDate(Object? value) {
    if (value is! String) return '—';
    final parsed = DateTime.tryParse('${value.replaceFirst(' ', 'T')}Z');
    if (parsed == null) return '—';
    return MaterialLocalizations.of(context).formatShortDate(parsed.toLocal());
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Tổng quan ngày nghỉ'),
      actions: [
        IconButton(
          tooltip: 'Xem danh sách đầy đủ',
          onPressed: widget.openList,
          icon: const Icon(Icons.list_alt),
        ),
      ],
    ),
    body: SafeArea(
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              IconButton(
                tooltip: 'Tháng trước',
                icon: const Icon(Icons.chevron_left),
                onPressed: () => move(-1),
              ),
              Text(MaterialLocalizations.of(context).formatMonthYear(month)),
              IconButton(
                tooltip: 'Tháng sau',
                icon: const Icon(Icons.chevron_right),
                onPressed: () => move(1),
              ),
            ],
          ),
          Expanded(
            child: FutureBuilder<List<RowData>>(
              future: result,
              builder: (context, s) {
                if (s.hasError) {
                  return ErrorBox(
                    '${s.error}',
                    onRetry: () => setState(() => result = load()),
                  );
                }
                if (s.connectionState != ConnectionState.done) {
                  return const Center(child: CircularProgressIndicator());
                }
                final rows = s.requireData;
                if (rows.isEmpty) {
                  return const Center(
                    child: Text('Tháng này chưa có ngày nghỉ phù hợp.'),
                  );
                }
                return ListView(
                  children: [
                    for (final row in rows.take(500))
                      ListTile(
                        leading: const Icon(Icons.event_available_outlined),
                        title: Text('${row['name'] ?? 'Ngày nghỉ'}'),
                        subtitle: Text(
                          '${shortDate(row['start_datetime'])} – ${shortDate(row['stop_datetime'])}',
                        ),
                        trailing: Text(switch (row['state']) {
                          'validate' => 'Đã duyệt',
                          'validate1' => 'Chờ duyệt lần hai',
                          _ => 'Chờ duyệt',
                        }),
                      ),
                    if (rows.length > 500)
                      TextButton(
                        onPressed: widget.openList,
                        child: const Text('Xem toàn bộ danh sách'),
                      ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    ),
  );
}
