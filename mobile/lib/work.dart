import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'generic/form.dart';
import 'live.dart';
import 'odoo.dart';
import 'style.dart';
import 'workspace.dart';

const _zone = Duration(hours: 7);
DateTime shopNow() => DateTime.now().toUtc().add(_zone);
String _pad(int n) => n.toString().padLeft(2, '0');
String _day(DateTime day) => '${_pad(day.day)}/${_pad(day.month)}/${day.year}';
String _time(DateTime day) => '${_pad(day.hour)}:${_pad(day.minute)}';
DateTime shopTime(String value) => DateTime.parse('${value}Z').add(_zone);
String serverTime(DateTime local) => local
    .subtract(_zone)
    .toIso8601String()
    .substring(0, 19)
    .replaceFirst('T', ' ');
String _text(dynamic v) => v is String
    ? v
    : v is List
    ? v.last
    : '';

class WorkPage extends StatefulWidget {
  final Odoo api;
  final bool active;

  /// Mở thẳng 1 mục ('ticket' | 'shift' | 'appointment') và ẩn nút chuyển mục
  /// (dùng khi mở từ menu module trên app); null = như cũ.
  final String? only;
  final Widget? leading;
  final String? title;
  final bool showWeek;
  final bool embedded;
  const WorkPage({
    super.key,
    required this.api,
    this.active = true,
    this.only,
    this.leading,
    this.title,
    this.showWeek = false,
    this.embedded = false,
  });
  @override
  State<WorkPage> createState() => _WorkState();
}

class _WorkState extends State<WorkPage> with LivePage<WorkPage> {
  late String model = widget.only ?? 'ticket';
  String query = '', error = '';
  final search = TextEditingController();
  DateTime day = DateUtils.dateOnly(shopNow());
  RowData? options;
  List<RowData> rows = [];
  Map<String, String> get titles => {
    for (final e in (options?['tabs'] as Map? ?? {}).entries)
      e.key: e.value['title'],
  };
  Map<String, String> get states =>
      Map<String, String>.from(options!['tabs'][model]['states']);
  Map<String, String> get priority =>
      Map<String, String>.from(options!['priority']);
  int request = 0;
  bool loading = true;
  late bool weekly = widget.showWeek;
  int branch = 0;
  List<RowData> branches(RowData settings) =>
      (settings['planning_companies'] as List? ?? []).cast<RowData>();
  RowData planningContext(RowData settings) => {
    if (branches(settings).isNotEmpty)
      'allowed_company_ids': [
        for (final item in branches(settings)) item['id'],
      ],
  };
  DateTime get midnight => DateTime.utc(
    day.year,
    day.month,
    day.day - (weekly ? day.weekday - 1 : 0),
  );
  String get dateLabel => weekly
      ? '${_day(midnight)} – ${_day(midnight.add(const Duration(days: 6)))}'
      : _day(day);
  bool get scheduled => model != 'ticket';
  bool get editable => model != 'shift' || options?['plan'] == true;

  void toggleWeek() {
    weekly = !weekly;
    load();
  }

  @override
  void initState() {
    super.initState();
    load();
  }

  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  @override
  Future<void> refreshVisible() async {
    if (widget.active) await load(quiet: true);
  }

  @override
  void didUpdateWidget(covariant WorkPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.active && !oldWidget.active) refreshVisible();
  }

  Future<void> load({bool quiet = false}) async {
    final id = ++request;
    if (!quiet) {
      setState(() {
        loading = true;
        error = '';
        rows = [];
      });
    }
    try {
      final settings =
          await widget.api.work('ticket', 'mobile_options') as RowData;
      if (id != request || !mounted) return;
      if (model == 'appointment' && settings['booking'] != true) {
        model = 'ticket';
        rows = [];
      }

      final data = await widget.api.work(
        model,
        'search_read',
        [
          [
            if (model != 'shift') ['company_id', '=', settings['company']],
            if (model == 'shift' && branch != 0) ['company_id', '=', branch],
            if (scheduled) ...[
              [
                'start_at',
                '<',
                serverTime(midnight.add(Duration(days: weekly ? 7 : 1))),
              ],
              ['end_at', '>', serverTime(midnight)],
              ['state', '!=', 'cancel'],
            ],
          ],
        ],
        {
          'fields': settings['tabs'][model]['fields'],
          if (model == 'shift') 'context': planningContext(settings),
        },
      );
      if (!mounted || request != id) return;
      setState(() {
        options = settings;
        rows = (data as List).cast<RowData>();
        error = '';
      });
    } catch (e) {
      if (mounted && id == request) {
        setState(() {
          error = e.toString();
          rows = [];
        });
      }
    } finally {
      if (mounted && id == request) setState(() => loading = false);
    }
  }

  Future<void> edit([RowData? row]) async {
    request++;
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => model == 'shift'
            ? RecordForm(
                api: widget.api,
                model: 'hutieu.shift',
                title: row == null ? 'Ca mới' : _text(row['name']),
                resId: row?['id'] as int?,
                context: {
                  ...planningContext(options!),
                  if (row == null) ...{
                    if (branch != 0) 'default_company_id': branch,
                    'default_start_at': serverTime(
                      DateTime.utc(day.year, day.month, day.day, 9),
                    ),
                    'default_end_at': serverTime(
                      DateTime.utc(day.year, day.month, day.day, 17),
                    ),
                  },
                },
              )
            : _Editor(
                api: widget.api,
                model: model,
                options: options!,
                row: row,
                states: states,
                priority: priority,
                day: day,
                editable: editable,
              ),
      ),
    );
    if (mounted) await load(quiet: true);
  }

  Future<void> selectDay([int? offset]) async {
    final value = offset == null
        ? await showDatePicker(
            context: context,
            initialDate: day,
            firstDate: DateTime(2000),
            lastDate: DateTime(2100),
          )
        : DateTime(day.year, day.month, day.day + offset * (weekly ? 7 : 1));
    if (value != null && mounted) {
      day = value;
      load();
    }
  }

  bool previewing = false;
  Future<void> preview(RowData row) async {
    if (previewing) return;
    previewing = true;
    try {
      final ids = [row['id']];
      final callOptions = {'context': planningContext(options!)};
      final data =
          await widget.api.work('shift', 'payroll_preview', [ids], callOptions)
              as RowData;
      if (!mounted) return;
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(data['title']),
          content: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  data['summary'],
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    color: odooPrimary,
                  ),
                ),
                for (final line in data['lines'])
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Text(line),
                  ),
                Text(data['notice'], style: const TextStyle(fontSize: 13)),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Đóng'),
            ),
            if (data['ready'] == true && options?['pay_manager'] == true)
              FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Tính phiếu chờ duyệt'),
              ),
          ],
        ),
      );
      if (!mounted || ok != true) return;
      final slip = await widget.api.work('shift', 'prepare_shift_slip', [
        ids,
        data['revision'],
      ], callOptions);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Phiếu ${slip["number"]} đang chờ duyệt.')),
      );
      await load(quiet: true);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('$e')));
      }
    } finally {
      previewing = false;
    }
  }

  Widget tile(RowData r) {
    final state = r['state'];
    final colors = options!['colors'][state];
    Color color(String hex) =>
        Color(int.parse(hex.substring(1), radix: 16) | 0xff000000);
    final bg = color(colors[0]), fg = color(colors[1]);
    final detail = <String>[
      if (scheduled) ...[
        if (weekly) _day(shopTime(r['start_at'])),
        '${_time(shopTime(r["start_at"]))} – ${_time(shopTime(r["end_at"]))}',
      ],
      if (r['employee_id'] is List) _text(r['employee_id']),
      if (!scheduled) priority[r['priority']]!,
      if (r['deadline'] is String) 'Hạn ${_day(DateTime.parse(r["deadline"]))}',
      if (r['table_id'] is List) _text(r['table_id']),
      if (r['guests'] is int) '${r["guests"]} khách',
      if (model == 'shift' && r['company_id'] is List) _text(r['company_id']),
    ];
    return Card(
      color: Colors.white,
      elevation: 0,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => edit(r),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      r['name'],
                      style: const TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.bold,
                        color: odooPrimary,
                      ),
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      vertical: 5,
                      horizontal: 10,
                    ),
                    decoration: BoxDecoration(
                      color: bg,
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text(
                      states[state]!,
                      style: TextStyle(
                        color: fg,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(detail.join('  ·  ')),
              if (_text(r['notes']).isNotEmpty)
                Text(r['notes'], maxLines: 2, overflow: TextOverflow.ellipsis),
              if (r['pay_mode'] != null) ...[
                const SizedBox(height: 8),
                Text(_text(r['attendance_summary'])),
                TextButton.icon(
                  onPressed: () => preview(r),
                  icon: const Icon(Icons.access_time),
                  label: const Text('Bảng công tháng'),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final visible = rows
        .where(
          (r) => [
            'name',
            'notes',
            'phone',
            'employee_id',
            'table_id',
          ].any((key) => _text(r[key]).toLowerCase().contains(query)),
        )
        .toList();
    return Scaffold(
      appBar: widget.embedded
          ? null
          : AppBar(
              automaticallyImplyLeading: false,
              leading: widget.leading,
              title: Text(widget.title ?? 'Công việc'),
              actions: [
                if (widget.only != 'shift')
                  IconButton(
                    tooltip: 'Không gian nội bộ',
                    icon: const Icon(Icons.folder_shared_outlined),
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => WorkspacePage(api: widget.api),
                      ),
                    ),
                  ),
                if (scheduled)
                  TextButton(
                    style: appBarTextButtonStyle,
                    onPressed: toggleWeek,
                    child: Text(weekly ? 'Lịch ngày' : 'Lịch tuần'),
                  ),
                IconButton(
                  onPressed: load,
                  icon: const Icon(Icons.refresh),
                  tooltip: 'Tải lại',
                ),
              ],
            ),
      floatingActionButton: editable && !loading && error.isEmpty
          ? FloatingActionButton.extended(
              backgroundColor: odooPrimary,
              foregroundColor: Colors.white,
              onPressed: () => edit(),
              icon: const Icon(Icons.add),
              label: const Text('Mới'),
            )
          : null,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (options != null && widget.only == null)
                SegmentedButton<String>(
                  style: ButtonStyle(
                    backgroundColor: WidgetStateProperty.resolveWith(
                      (s) => s.contains(WidgetState.selected)
                          ? Theme.of(context).colorScheme.secondaryContainer
                          : Colors.transparent,
                    ),
                  ),
                  showSelectedIcon: false,
                  segments: [
                    for (final e in titles.entries)
                      if (e.key != 'appointment' || options?['booking'] == true)
                        ButtonSegment(
                          value: e.key,
                          label: Text(e.value, maxLines: 1),
                        ),
                  ],
                  selected: {model},
                  onSelectionChanged: (v) {
                    model = v.first;
                    weekly = false;
                    search.clear();
                    query = '';
                    load();
                  },
                ),
              if (scheduled)
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    IconButton(
                      onPressed: () => selectDay(-1),
                      icon: const Icon(Icons.chevron_left),
                    ),
                    Flexible(
                      child: TextButton.icon(
                        onPressed: () => selectDay(),
                        icon: const Icon(Icons.calendar_today),
                        label: FittedBox(child: Text(dateLabel)),
                      ),
                    ),
                    IconButton(
                      onPressed: () => selectDay(1),
                      icon: const Icon(Icons.chevron_right),
                    ),
                  ],
                ),
              if (model == 'shift' &&
                  options != null &&
                  branches(options!).length > 1)
                DropdownButton<int>(
                  isExpanded: true,
                  value: branch,
                  items: [
                    const DropdownMenuItem(
                      value: 0,
                      child: Text('Tất cả chi nhánh'),
                    ),
                    for (final item in branches(options!))
                      DropdownMenuItem(
                        value: item['id'] as int,
                        child: Text(_text(item['name'])),
                      ),
                  ],
                  onChanged: (value) {
                    setState(() => branch = value ?? 0);
                    load();
                  },
                ),
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: search,
                        onChanged: (v) =>
                            setState(() => query = v.trim().toLowerCase()),
                        decoration: InputDecoration(
                          hintText: 'Tìm trong ${titles[model] ?? "Công việc"}',
                          prefixIcon: const Icon(Icons.search),
                          isDense: true,
                        ),
                      ),
                    ),
                    if (widget.embedded) ...[
                      IconButton(
                        onPressed: toggleWeek,
                        icon: Icon(weekly ? Icons.today : Icons.view_week),
                        tooltip: weekly ? 'Lịch ngày' : 'Lịch tuần',
                      ),
                      IconButton(
                        onPressed: load,
                        icon: const Icon(Icons.refresh),
                        tooltip: 'Tải lại',
                      ),
                    ],
                  ],
                ),
              ),
              Expanded(
                child: loading
                    ? const Center(child: CircularProgressIndicator())
                    : RefreshIndicator(
                        onRefresh: load,
                        child: ListView.builder(
                          physics: const AlwaysScrollableScrollPhysics(),
                          padding: const EdgeInsets.only(bottom: 94),
                          itemCount: visible.isEmpty ? 1 : visible.length,
                          itemBuilder: (_, i) => visible.isEmpty
                              ? Padding(
                                  padding: const EdgeInsets.all(24),
                                  child: Text(
                                    error.isNotEmpty
                                        ? error
                                        : 'Chưa có dữ liệu phù hợp.',
                                    textAlign: TextAlign.center,
                                  ),
                                )
                              : tile(visible[i]),
                        ),
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Editor extends StatefulWidget {
  final Odoo api;
  final String model;
  final RowData options;
  final RowData? row;
  final Map<String, String> states, priority;
  final DateTime day;
  final bool editable;
  const _Editor({
    required this.api,
    required this.model,
    required this.options,
    required this.row,
    required this.states,
    required this.priority,
    required this.day,
    required this.editable,
  });
  @override
  State<_Editor> createState() => _EditorState();
}

class _EditorState extends State<_Editor> {
  late RowData values;
  late DateTime start, end;
  DateTime? deadline;
  bool saving = false;
  String error = '';
  bool get ticket => widget.model == 'ticket';
  bool get booking => widget.model == 'appointment';
  @override
  void initState() {
    super.initState();
    final r = widget.row;
    values = {
      'name': _text(r?['name']),
      'state': r?['state'] ?? 'new',
      'notes': _text(r?['notes']),
      'employee_id': r?['employee_id'] is List ? r!['employee_id'][0] : false,
      if (ticket) ...{
        'priority': r?['priority'] ?? '0',
        'resolution': _text(r?['resolution']),
      },
      if (booking) ...{
        'phone': _text(r?['phone']),
        'guests': r?['guests'] ?? 1,
        'table_id': r?['table_id'] is List ? r!['table_id'][0] : false,
      },
      if (r != null) 'revision': r['revision'],
    };
    final d = widget.day;
    start = r?['start_at'] is String
        ? shopTime(r!['start_at'])
        : DateTime.utc(d.year, d.month, d.day, 9);
    end = r?['end_at'] is String
        ? shopTime(r!['end_at'])
        : start.add(const Duration(hours: 1));
    if (r?['deadline'] is String) deadline = DateTime.parse(r!['deadline']);
  }

  Future<void> pick(String field) async {
    final original = field == 'end'
        ? end
        : field == 'start'
        ? start
        : deadline ?? widget.day;
    final d = await showDatePicker(
      context: context,
      initialDate: original,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (!mounted || d == null) return;
    if (field == 'deadline') {
      setState(() => deadline = d);
      return;
    }
    final t = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(original),
      builder: (c, child) => MediaQuery(
        data: MediaQuery.of(c).copyWith(alwaysUse24HourFormat: true),
        child: child!,
      ),
    );
    if (!mounted || t == null) return;
    final value = DateTime.utc(d.year, d.month, d.day, t.hour, t.minute);
    setState(() {
      if (field == 'start') {
        end = value.add(end.difference(start));
        start = value;
      } else {
        end = value;
      }
    });
  }

  Future<void> save() async {
    if (saving) return;
    setState(() {
      saving = true;
      error = '';
    });
    try {
      values['name'] = values['name'].trim();
      if (values['name'].isEmpty) throw 'Hãy nhập tiêu đề.';
      if (ticket) {
        values['deadline'] =
            deadline?.toIso8601String().substring(0, 10) ?? false;
      } else {
        if (!end.isAfter(start)) throw 'Giờ kết thúc phải sau giờ bắt đầu.';
        if (values['table_id'] == false && values['employee_id'] == false) {
          throw 'Chọn bàn hoặc nhân viên tiếp khách.';
        }
        values['start_at'] = serverTime(start);
        values['end_at'] = serverTime(end);
      }
      final id = widget.row?['id'];
      await widget.api.work(widget.model, id == null ? 'create' : 'write', [
        if (id != null) [id],
        values,
      ]);
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        setState(() {
          error = e.toString();
          saving = false;
        });
      }
    }
  }

  bool numeric(String key) => key == 'guests';
  Widget field(String key, String label, {int lines = 1}) => TextFormField(
    key: ValueKey(key),
    initialValue: values[key].toString(),
    maxLines: lines,
    keyboardType: numeric(key)
        ? TextInputType.number
        : key == 'phone'
        ? TextInputType.phone
        : null,
    inputFormatters: numeric(key)
        ? [FilteringTextInputFormatter.digitsOnly]
        : null,
    decoration: InputDecoration(labelText: label),
    onChanged: (s) => values[key] = numeric(key) ? (int.tryParse(s) ?? 0) : s,
  );
  Widget select(String key, String title, Map<dynamic, String> options) {
    final value = values[key];
    if (!options.containsKey(value)) {
      options = {...options, value: _text(widget.row?[key])};
    }
    return DropdownButtonFormField<dynamic>(
      isExpanded: true,
      initialValue: value,
      decoration: InputDecoration(labelText: title),
      items: [
        for (final item in options.entries)
          DropdownMenuItem(
            value: item.key,
            child: Text(item.value, overflow: TextOverflow.ellipsis),
          ),
      ],
      onChanged: (v) => setState(() => values[key] = v),
    );
  }

  Widget dateField(String key, String label, DateTime? value) => ListTile(
    tileColor: Colors.white,
    leading: const Icon(Icons.event, color: odooPrimary),
    title: Text(label),
    subtitle: Text(
      value == null
          ? 'Chưa đặt'
          : '${_day(value)} ${ticket ? "" : _time(value)}',
    ),
    onTap: () => pick(key),
    trailing: ticket && value != null
        ? IconButton(
            onPressed: () => setState(() => deadline = null),
            icon: const Icon(Icons.close),
          )
        : null,
  );
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(widget.options["tabs"][widget.model]["title"]),
      actions: [
        if (widget.editable)
          TextButton(
            style: appBarTextButtonStyle,
            onPressed: saving ? null : save,
            child: Text(saving ? 'Đang lưu…' : 'Lưu'),
          ),
      ],
    ),
    body: SafeArea(
      child: Column(
        children: [
          if (error.isNotEmpty)
            Padding(
              padding: const EdgeInsets.all(12),
              child: Text(error, style: const TextStyle(color: Colors.red)),
            ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                for (final child in [
                  select('state', 'Trạng thái', widget.states),
                  field(
                    'name',
                    ticket
                        ? 'Vấn đề cần xử lý'
                        : booking
                        ? 'Tên khách hoặc nội dung cuộc hẹn'
                        : 'Tên ca hoặc công việc',
                  ),
                  select('employee_id', 'Phụ trách', {
                    false: 'Chưa chọn',
                    for (final e in widget.options['employees'])
                      e['id']: e['name'],
                  }),
                  if (ticket) ...[
                    select('priority', 'Ưu tiên', widget.priority),
                    dateField('deadline', 'Hạn xử lý', deadline),
                  ] else ...[
                    dateField('start', 'Bắt đầu', start),
                    dateField('end', 'Kết thúc', end),
                  ],
                  if (booking) ...[
                    field('phone', 'Điện thoại'),
                    field('guests', 'Số khách'),
                    select('table_id', 'Bàn', {
                      false: 'Không chọn bàn',
                      for (final t in widget.options['tables'])
                        t['id']: '${t["name"]} · ${t["seats"]} chỗ',
                    }),
                  ],
                  field('notes', 'Ghi chú', lines: 3),
                  if (ticket) field('resolution', 'Cách giải quyết', lines: 3),
                ])
                  Padding(
                    padding: const EdgeInsets.only(bottom: 16),
                    child: AbsorbPointer(
                      absorbing: !widget.editable || saving,
                      child: child,
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}
