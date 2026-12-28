import 'dart:convert';

import 'package:flutter/material.dart';

import '../odoo.dart';
import '../style.dart';
import '../ui/ios.dart';
import '../ui/motion.dart';
import '../work.dart' show shopNow, serverTime;
import 'ui_api.dart';

/// Lịch tháng hoặc tuần của một dữ liệu Odoo có màn hình lịch: lưới ngày ở trên,
/// việc của ngày đang chọn ở dưới. Ngày và giờ do Odoo tính sẵn theo giờ của quán.
class CalendarPane extends StatefulWidget {
  final Odoo api;
  final String model;
  final int? viewId;
  final List domain;
  final List filterGroups;
  final RowData context;
  final ValueChanged<RowData> onOpen;
  final VoidCallback onList;
  const CalendarPane({
    super.key,
    required this.api,
    required this.model,
    this.viewId,
    this.domain = const [],
    this.filterGroups = const [],
    this.context = const {},
    required this.onOpen,
    required this.onList,
  });
  @override
  State<CalendarPane> createState() => CalendarPaneState();
}

class CalendarPaneState extends State<CalendarPane> {
  static const _weekdays = ['T2', 'T3', 'T4', 'T5', 'T6', 'T7', 'CN'];
  final DateTime today = DateUtils.dateOnly(shopNow());
  late DateTime day = today;
  late DateTime month = DateTime(today.year, today.month);
  bool weekly = false, loading = false;
  String error = '';
  RowData info = {};
  int request = 0;

  List<RowData> get events => asList(info['events']);

  DateTime _monday(DateTime d) => DateTime(d.year, d.month, d.day - (d.weekday - 1));

  /// Ngày đầu của lưới và số hàng tuần đang hiện.
  (DateTime, int) get grid {
    if (weekly) return (_monday(day), 1);
    final first = _monday(month);
    final days = DateUtils.getDaysInMonth(month.year, month.month) + month.weekday - 1;
    return (first, (days / 7).ceil());
  }

  static String iso(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  @override
  void initState() {
    super.initState();
    load();
  }

  @override
  void didUpdateWidget(CalendarPane oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (jsonEncode([oldWidget.domain, oldWidget.filterGroups], toEncodable: (v) => '$v') !=
        jsonEncode([widget.domain, widget.filterGroups], toEncodable: (v) => '$v')) {
      load();
    }
  }

  Future<void> load() async {
    final my = ++request;
    final (first, weeks) = grid;
    final range = {
      'start': iso(first),
      'stop': iso(DateTime(first.year, first.month, first.day + weeks * 7)),
    };
    final key = jsonEncode(
      ['calendar', widget.model, range, widget.domain, widget.filterGroups],
      toEncodable: (v) => '$v',
    );
    setState(() {
      // tháng đã xem thì hiện ngay, cập nhật ngầm
      info = asMap(widget.api.seen(key) ?? {...info, 'events': const []});
      loading = true;
      error = '';
    });
    try {
      final result = await widget.api.uiMap('calendar', {
        'model': widget.model,
        ...range,
        'view_id': widget.viewId ?? false,
        'domain': widget.domain,
        'filter_groups': widget.filterGroups,
        'context': widget.context,
      });
      widget.api.remember(key, result);
      if (mounted && my == request) setState(() => info = result);
    } catch (e) {
      if (mounted && my == request) setState(() => error = '$e');
    } finally {
      if (mounted && my == request) setState(() => loading = false);
    }
  }

  void go(DateTime next, {bool? week}) {
    setState(() {
      day = next;
      month = DateTime(next.year, next.month);
      weekly = week ?? weekly;
    });
    load();
  }

  void step(int by) {
    if (weekly) return go(DateTime(day.year, day.month, day.day + 7 * by));
    final next = DateTime(month.year, month.month + by);
    // sang tháng khác thì chọn ngày 1, riêng tháng này chọn hôm nay
    go(next.year == today.year && next.month == today.month ? today : next);
  }

  void pick(DateTime d) {
    if (!weekly && d.month != month.month) return go(d);
    setState(() => day = d);
  }

  /// Điền sẵn 9 đến 10 giờ sáng ngày đang chọn khi thêm mới.
  RowData defaults() {
    final start = info['start_field'], stop = info['stop_field'];
    if (start is! String) return {};
    if (info['date_only'] == true) {
      return {'default_$start': iso(day), if (stop is String) 'default_$stop': iso(day)};
    }
    return {
      'default_$start': serverTime(DateTime(day.year, day.month, day.day, 9)),
      if (stop is String) 'default_$stop': serverTime(DateTime(day.year, day.month, day.day, 10)),
    };
  }

  bool _on(RowData e, String d) => '${e['first']}'.compareTo(d) <= 0 && '${e['last']}'.compareTo(d) >= 0;

  Widget _cell(DateTime d, double height, TextScaler scaler) {
    final key = iso(d);
    final count = events.where((e) => _on(e, key)).length;
    final chosen = DateUtils.isSameDay(d, day), now = DateUtils.isSameDay(d, today);
    final outside = !weekly && d.month != month.month;
    return Expanded(
      child: Semantics(
        button: true,
        selected: chosen,
        label: '${now ? 'Hôm nay, ' : ''}ngày ${d.day} tháng ${d.month}, ${count == 0 ? 'chưa có việc' : '$count việc'}',
        excludeSemantics: true,
        onTap: () => pick(d),
        child: InkResponse(
          key: ValueKey('day-$key'),
          onTap: () => pick(d),
          radius: height / 2,
          child: SizedBox(
            height: height,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Container(
                  width: height - 12,
                  height: height - 12,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: chosen ? brandFill : null,
                    border: now && !chosen ? Border.all(color: odooPrimary, width: 1.4) : null,
                  ),
                  child: Text(
                    '${d.day}',
                    textScaler: scaler,
                    style: TextStyle(
                      fontSize: 15,
                      height: 1.1,
                      fontWeight: chosen || now ? FontWeight.w700 : FontWeight.w400,
                      color: chosen
                          ? Colors.white
                          : now
                          ? odooPrimary
                          : outside
                          ? brandMuted
                          : brandText,
                    ),
                  ),
                ),
                SizedBox(
                  height: 7,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      for (int i = 0; i < count && i < 3; i++)
                        Container(
                          width: 5,
                          height: 5,
                          margin: const EdgeInsets.symmetric(horizontal: 1),
                          decoration: BoxDecoration(shape: BoxShape.circle, color: odooPrimary),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _event(RowData e) => Panel(
    onTap: () => widget.onOpen(e),
    padding: const EdgeInsets.fromLTRB(12, 11, 12, 11),
    child: IntrinsicHeight(
      child: Row(
        children: [
          Container(
            width: 4,
            decoration: BoxDecoration(color: odooPrimary, borderRadius: BorderRadius.circular(2)),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${e['name']}',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 2),
                Text('${e['time']}', style: TextStyle(color: brandMuted, fontSize: 13)),
              ],
            ),
          ),
          Icon(Icons.chevron_right, color: controlBorder),
        ],
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final (first, weeks) = grid;
    final scaler = MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.3);
    final height = 34 + scaler.scale(12);
    final key = iso(day);
    final list = [for (final e in events) if (_on(e, key)) e];
    final sameMonth = DateUtils.isSameMonth(month, today) && DateUtils.isSameDay(day, today);
    const names = ['Thứ hai', 'Thứ ba', 'Thứ tư', 'Thứ năm', 'Thứ sáu', 'Thứ bảy', 'Chủ nhật'];
    return RefreshIndicator(
      onRefresh: load,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(12, 0, 12, 88),
        children: [
          Row(
            children: [
              IconButton(
                tooltip: weekly ? 'Tuần trước' : 'Tháng trước',
                onPressed: () => step(-1),
                icon: Icon(Icons.chevron_left, color: odooPrimary),
              ),
              Expanded(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    'Tháng ${month.month}, ${month.year}',
                    style: TextStyle(color: brandNavy, fontSize: 17, fontWeight: FontWeight.w600),
                  ),
                ),
              ),
              IconButton(
                tooltip: weekly ? 'Tuần sau' : 'Tháng sau',
                onPressed: () => step(1),
                icon: Icon(Icons.chevron_right, color: odooPrimary),
              ),
            ],
          ),
          Row(
            children: [
              Expanded(
                child: SlidingSegments(
                  labels: const ['Tháng', 'Tuần'],
                  selected: weekly ? 1 : 0,
                  onChanged: (i) => go(day, week: i == 1),
                ),
              ),
              if (!sameMonth)
                TextButton(
                  onPressed: () => go(today),
                  child: Text('Hôm nay', textScaler: scaler),
                ),
              IconButton(
                tooltip: 'Xem danh sách',
                onPressed: widget.onList,
                icon: Icon(Icons.format_list_bulleted, color: odooPrimary),
              ),
            ],
          ),
          const SizedBox(height: 6),
          // vuốt ngang để sang tháng hoặc tuần khác
          GestureDetector(
            onHorizontalDragEnd: (d) {
              final v = d.primaryVelocity ?? 0;
              if (v.abs() > 200) step(v < 0 ? 1 : -1);
            },
            child: Panel(
              padding: const EdgeInsets.fromLTRB(4, 8, 4, 4),
              child: AnimatedSize(
                duration: still(context) ? Duration.zero : const Duration(milliseconds: 260),
                curve: Curves.easeOutCubic,
                alignment: Alignment.topCenter,
                child: Column(
                  children: [
                    Row(
                      children: [
                        for (final w in _weekdays)
                          Expanded(
                            child: Text(
                              w,
                              textAlign: TextAlign.center,
                              textScaler: scaler,
                              style: TextStyle(
                                color: brandMuted,
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                      ],
                    ),
                    for (int w = 0; w < weeks; w++)
                      Row(
                        children: [
                          for (int i = 0; i < 7; i++)
                            _cell(
                              DateTime(first.year, first.month, first.day + w * 7 + i),
                              height,
                              scaler,
                            ),
                        ],
                      ),
                  ],
                ),
              ),
            ),
          ),
          SizedBox(
            height: 2,
            child: loading ? const LinearProgressIndicator(minHeight: 2) : null,
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 8, 4, 4),
            child: Text(
              '${names[day.weekday - 1]}, ${day.day}/${day.month}',
              style: TextStyle(color: brandMuted, fontSize: 14, fontWeight: FontWeight.w600),
            ),
          ),
          if (error.isNotEmpty)
            ErrorBox(error, onRetry: load)
          else ...[
            for (final e in list) _event(e),
            if (list.isEmpty && !loading)
              Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  'Ngày này chưa có việc.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: brandMuted),
                ),
              ),
            if (info['more'] == true)
              Text(
                'Khoảng này có quá nhiều việc nên chưa hiện hết. Dùng bộ lọc hoặc xem theo tuần.',
                textAlign: TextAlign.center,
                style: TextStyle(color: brandMuted, fontSize: 13),
              ),
          ],
        ],
      ),
    );
  }
}
