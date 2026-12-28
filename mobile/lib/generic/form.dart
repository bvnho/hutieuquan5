import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../odoo.dart';
import '../style.dart';
import 'records.dart';
import 'ui_api.dart';

/// Biểu mẫu 1 bản ghi, dựng theo đúng biểu mẫu của Odoo (nhóm, trang, nút, trạng thái).
class RecordForm extends StatefulWidget {
  final Odoo api;
  final String model;
  final int? resId;
  final int? viewId;
  final RowData context;
  final String title;
  final bool embedded;
  final bool wizard;
  const RecordForm({
    super.key,
    required this.api,
    required this.model,
    this.resId,
    this.viewId,
    this.context = const {},
    this.title = '',
    this.embedded = false,
    this.wizard = false,
  });
  @override
  State<RecordForm> createState() => _RecordFormState();
}

class _RecordFormState extends State<RecordForm> {
  RowData? data;
  String error = '';
  bool busy = false, editing = false, changedSomething = false;
  final changes = <String, dynamic>{};
  int rev = 0;
  int? id;
  int? signerId;

  RowData get form => asMap(asMap(data?['view'])['form']);
  RowData get mods => asMap(data?['mods']);
  RowData get values => asMap(data?['values']);
  bool get canWrite => data?['can_write'] == true;

  @override
  void initState() {
    super.initState();
    id = widget.resId;
    load();
  }

  Future<void> load() async {
    setState(() {
      busy = true;
      error = '';
    });
    try {
      final d = await widget.api.uiMap('read', {
        'model': widget.model,
        'res_id': id ?? false,
        'view_id': widget.viewId ?? false,
        'context': widget.context,
      });
      final signer = await ownSigner();
      if (!mounted) return;
      setState(() {
        data = d;
        signerId = signer;
        changes.clear();
        editing = id == null;
        rev++;
      });
    } catch (e) {
      if (mounted) setState(() => error = '$e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<int?> ownSigner() async {
    if (widget.model != 'sign.request' || id == null) return null;
    try {
      final rows = asList(
        await widget.api.rpc('dataset/call_kw', {
          'model': 'sign.request.signer',
          'method': 'search_read',
          'args': [
            [
              ['request_id', '=', id],
              ['state', '=', 'to_sign'],
            ],
          ],
          'kwargs': {
            'fields': ['is_me'],
            'context': widget.api.userContext,
          },
        }),
      );
      for (final row in rows) {
        if (row['is_me'] == true && row['id'] is int) return row['id'] as int;
      }
    } catch (_) {
      // The request remains readable even if the signer model is restricted.
    }
    return null;
  }

  Future<void> openSigning() async {
    final signer = signerId;
    if (signer == null || busy) return;
    setState(() => busy = true);
    try {
      final result = asMap(
        await widget.api.rpc('dataset/call_kw', {
          'model': 'sign.request.signer',
          'method': 'action_sign',
          'args': [
            [signer],
          ],
          'kwargs': {'context': widget.api.userContext},
        }),
      );
      if (!mounted) return;
      await ActionView.open(
        context,
        widget.api,
        action: {'type': 'url', 'url': result['url']},
      );
      if (mounted) await load();
    } catch (e) {
      if (mounted) toast(context, '$e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  bool hidden(String key) => asMap(mods[key])['invisible'] == true;
  bool readonly(RowData item) =>
      !canWrite || asMap(mods[item['name']])['readonly'] == true;
  bool required(RowData item) => asMap(mods[item['name']])['required'] == true;
  dynamic raw(String name) =>
      changes.containsKey(name) ? changes[name] : asMap(values[name])['raw'];

  Iterable<RowData> allItems() sync* {
    yield* asList(form['title']);
    if (form['statusbar'] is Map) yield asMap(form['statusbar']);
    for (final s in asList(form['sections'])) {
      yield* asList(s['items']);
    }
    for (final p in asList(form['pages'])) {
      for (final s in asList(p['sections'])) {
        yield* asList(s['items']);
      }
    }
  }

  bool showEmpty = false;

  /// Lúc xem: ô chưa có gì ("Hình ảnh: —", "Yêu thích: Không") được gom lại cho gọn.
  /// Số 0 vẫn hiện vì là thông tin; dòng con còn thêm được thì vẫn hiện để có nút thêm.
  bool empty(RowData item) {
    if (editing) return false;
    if (item['type'] == 'one2many' || item['type'] == 'many2many') {
      return (asMap(values[item['name']])['count'] ?? 0) == 0 && !canAddLine(item);
    }
    return isEmptyValue(raw('${item['name']}'));
  }

  bool shown(RowData item) => !hidden(item['name']) && (showEmpty || !empty(item));

  bool canAddLine(RowData item) =>
      item['type'] == 'one2many' &&
      item['relation_field'] is String &&
      id != null &&
      canWrite &&
      !readonly(item);

  bool hasContent(RowData page) =>
      asList(page['sections']).any((s) => asList(s['items']).any(shown));

  int emptyCount(List<RowData> pages) => [
    ...asList(form['title']),
    for (final s in asList(form['sections'])) ...asList(s['items']),
    for (final p in pages)
      for (final s in asList(p['sections'])) ...asList(s['items']),
  ].where((i) => !hidden(i['name']) && empty(i)).length;

  /// Các ô còn sửa được (để ẩn nút Sửa khi bản ghi đã khóa, ví dụ nồi đã nấu xong).
  List<RowData> editableItems() => [
    for (final item in allItems())
      if (!hidden(item['name']) &&
          !readonly(item) &&
          !['one2many', 'many2many', 'binary'].contains(item['type']))
        item,
  ];

  /// Lưu; trả về id bản ghi (null nếu thiếu dữ liệu hoặc lỗi).
  Future<int?> save() async {
    final missing = [
      for (final item in allItems())
        if (!hidden(item['name']) &&
            required(item) &&
            !readonly(item) &&
            !['one2many', 'many2many', 'boolean'].contains(item['type']) &&
            isEmptyValue(raw(item['name'])))
          '${item['string']}',
    ];
    if (missing.isNotEmpty) {
      toast(context, 'Cần nhập: ${missing.toSet().join(', ')}');
      return null;
    }
    if (changes.isEmpty && id != null) {
      setState(() => editing = false);
      return id;
    }
    setState(() => busy = true);
    try {
      final d = await widget.api.uiMap('save', {
        'model': widget.model,
        'res_id': id ?? false,
        'vals': {
          ...changes,
          if (id != null &&
              widget.model == 'hutieu.shift' &&
              raw('revision') is String)
            'revision': raw('revision'),
        },
        'view_id': widget.viewId ?? false,
        'context': widget.context,
      });
      if (!mounted) return null;
      setState(() {
        data = d;
        id = d['id'];
        changes.clear();
        editing = false;
        changedSomething = true;
        rev++;
      });
      if (!widget.wizard) toast(context, 'Đã lưu');
      return id;
    } catch (e) {
      if (mounted) toast(context, '$e');
      return null;
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> press(RowData b) async {
    if ('${b['confirm']}'.isNotEmpty &&
        !await confirmBox(context, '${b['string']}', '${b['confirm']}')) {
      return;
    }
    final rid = (editing || id == null) ? await save() : id;
    if (rid == null || !mounted) return;
    setState(() => busy = true);
    try {
      final res = await widget.api.uiMap('button', {
        'model': widget.model,
        'res_id': rid,
        'name': b['name'],
        'button_type': b['type'],
        'context': widget.context,
        'button_context': b['context'] ?? '',
      });
      changedSomething = true;
      if (!mounted) return;
      await handle(res);
    } catch (e) {
      if (mounted) toast(context, '$e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> handle(RowData res) async {
    switch (res['type']) {
      case 'notify':
        final msg = '${res['message'] ?? ''}'.isEmpty
            ? '${res['name'] ?? ''}'
            : '${res['message']}';
        if (msg.isNotEmpty) toast(context, msg);
        if (widget.wizard) {
          Navigator.of(context).pop(true);
        } else {
          await load();
        }
      case 'window':
      case 'native':
      case 'report':
        await Navigator.of(context).push(
          MaterialPageRoute(
            fullscreenDialog: res['target'] == 'new',
            builder: (_) => ActionView(api: widget.api, action: res),
          ),
        );
        if (!mounted) return;
        if (widget.wizard) {
          Navigator.of(context).pop(true);
        } else {
          await load();
        }
      case 'client':
        final params = asMap(res['params']);
        final msg = '${params['message'] ?? params['title'] ?? ''}';
        if (msg.isNotEmpty) toast(context, msg);
        if (widget.wizard) {
          Navigator.of(context).pop(true);
        } else {
          await load();
        }
      case 'url':
        await ActionView.open(
          context,
          widget.api,
          action: res,
          title: widget.title,
        );
        if (mounted) await load();
      default:
        if (widget.wizard) {
          Navigator.of(context).pop(true);
        } else {
          toast(context, 'Đã thực hiện');
          await load();
        }
    }
  }

  Future<void> remove() async {
    if (!await confirmBox(
      context,
      'Xóa bản ghi?',
      '${data?['name'] ?? ''}',
      'Xóa',
    )) {
      return;
    }
    try {
      await widget.api.ui('unlink', {'model': widget.model, 'res_id': id});
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) toast(context, '$e');
    }
  }

  // ---------------------------------------------------------------- hiển thị
  Widget statusbar() {
    final sb = asMap(form['statusbar']);
    if (sb.isEmpty || hidden(sb['name'])) return const SizedBox.shrink();
    final current = raw(sb['name']);
    final visible = [for (final v in (sb['visible'] as List? ?? [])) '$v'];
    final options = [
      for (final o in (sb['selection'] as List? ?? []))
        if (visible.isEmpty || visible.contains(o[0]) || o[0] == current) o,
    ];
    if (options.isEmpty) {
      final d = asMap(values[sb['name']])['display'];
      return Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Chip(label: Text(showValue(d))),
      );
    }
    return SizedBox(
      height: 38,
      child: ListView(
        scrollDirection: Axis.horizontal,
        children: [
          for (final o in options)
            Padding(
              padding: const EdgeInsets.only(right: 4),
              child: ActionChip(
                onPressed:
                    sb['clickable'] == true &&
                        canWrite &&
                        !readonly(sb) &&
                        o[0] != current
                    ? () {
                        // Như Odoo: bấm bước trên thanh trạng thái là chuyển luôn.
                        setState(() => changes[sb['name']] = o[0]);
                        if (!editing && id != null) save();
                      }
                    : null,
                visualDensity: VisualDensity.compact,
                backgroundColor: o[0] == current ? brandFill : brandSurface,
                disabledColor: o[0] == current ? brandFill : brandSurface,
                side: BorderSide(
                  color: o[0] == current ? odooPrimary : brandBorder,
                ),
                label: Text(
                  '${o[1]}',
                  style: TextStyle(
                    fontSize: 12,
                    color: o[0] == current ? Colors.white : brandMuted,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  List<RowData> visibleButtons(String key) => [
    for (final b in asList(form[key]))
      if (!hidden(b['key'])) b,
  ];

  Widget headerButtons() {
    final buttons = visibleButtons('buttons');
    if ((buttons.isEmpty && signerId == null) || id == null || widget.wizard) {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Wrap(
        spacing: 8,
        runSpacing: 6,
        children: [
          if (signerId != null && !editing)
            FilledButton.icon(
              onPressed: busy ? null : openSigning,
              icon: const Icon(Icons.draw_outlined),
              label: const Text('Ký PDF'),
            ),
          for (final b in buttons)
            b['primary'] == true
                ? FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: brandFill,
                      visualDensity: VisualDensity.compact,
                    ),
                    onPressed: busy ? null : () => press(b),
                    child: Text('${b['string']}'),
                  )
                : OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                    ),
                    onPressed: busy ? null : () => press(b),
                    child: Text('${b['string']}'),
                  ),
        ],
      ),
    );
  }

  Widget section(RowData s) {
    final items = [
      for (final i in asList(s['items']))
        if (shown(i)) i,
    ];
    if (items.isEmpty) return const SizedBox.shrink();
    return Panel(
      padding: const EdgeInsets.fromLTRB(14, 8, 14, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (s['label'] is String && '${s['label']}'.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 4, bottom: 2),
              child: Text(
                '${s['label']}'.toUpperCase(),
                style: TextStyle(
                  color: odooPrimary,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  letterSpacing: .4,
                ),
              ),
            ),
          for (final i in items) field(i),
        ],
      ),
    );
  }

  Widget field(RowData item) {
    final type = '${item['type']}';
    if (type == 'one2many' || type == 'many2many') return lines(item);
    final name = '${item['name']}';
    final label = '${item['string']}${editing && required(item) ? ' *' : ''}';
    final editable = editing && !readonly(item);
    final Widget valueWidget = editable
        ? editor(item)
        : item['widget'] == 'priority' && type == 'selection'
        ? Align(
            alignment: Alignment.centerLeft,
            child: stars(item, editable: false),
          )
        : Text(
            changes.containsKey(name)
                ? showValue(changes[name], type)
                : showValue(asMap(values[name])['display'], type),
            style: const TextStyle(fontSize: 15),
          );
    if (editable && ['char', 'text', 'html'].contains(type)) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: editorText(item, label),
      );
    }
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          SizedBox(
            width: 128,
            child: Text(
              label,
              style: TextStyle(color: brandMuted, fontSize: 13),
            ),
          ),
          Expanded(child: valueWidget),
        ],
      ),
    );
  }

  Widget editorText(RowData item, String label) {
    final name = '${item['name']}';
    final type = '${item['type']}';
    final v = raw(name);
    return TextFormField(
      key: ValueKey('$rev-$name'),
      initialValue: type == 'html'
          ? '${asMap(values[name])['display'] is String ? asMap(values[name])['display'] : ''}'
          : (v is String ? v : ''),
      minLines: type == 'char' ? 1 : 2,
      maxLines: type == 'char' ? 1 : 6,
      decoration: InputDecoration(labelText: label, isDense: true),
      onChanged: (s) => changes[name] = s,
    );
  }

  /// Ưu tiên dạng sao như Odoo (widget="priority").
  Widget stars(RowData item, {required bool editable}) {
    final name = '${item['name']}';
    final options = [
      for (final o in (item['selection'] as List? ?? [])) '${o[0]}',
    ];
    final current = options.indexOf('${raw(name)}');
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (int i = 1; i < options.length; i++)
          InkWell(
            onTap: editable
                ? () => setState(
                    () => changes[name] = options[current == i ? 0 : i],
                  )
                : null,
            child: Padding(
              padding: const EdgeInsets.all(2),
              child: Icon(
                i <= current ? Icons.star : Icons.star_border,
                color: i <= current ? Colors.amber : controlBorder,
              ),
            ),
          ),
      ],
    );
  }

  Widget editor(RowData item) {
    final name = '${item['name']}';
    final type = '${item['type']}';
    final v = raw(name);
    if (item['widget'] == 'priority' && type == 'selection') {
      return Align(
        alignment: Alignment.centerLeft,
        child: stars(item, editable: true),
      );
    }
    switch (type) {
      case 'integer':
      case 'float':
      case 'monetary':
        return TextFormField(
          key: ValueKey('$rev-$name'),
          initialValue: v is num ? fmtPlain(v) : '',
          keyboardType: const TextInputType.numberWithOptions(
            decimal: true,
            signed: true,
          ),
          inputFormatters: [
            FilteringTextInputFormatter.allow(RegExp(r'[-0-9.,]')),
          ],
          decoration: const InputDecoration(isDense: true),
          onChanged: (s) {
            final n = num.tryParse(s.replaceAll(',', '.'));
            changes[name] = type == 'integer' ? n?.round() ?? 0 : n ?? 0;
          },
        );
      case 'boolean':
        return Align(
          alignment: Alignment.centerLeft,
          child: Switch(
            value: v == true,
            onChanged: (on) => setState(() => changes[name] = on),
          ),
        );
      case 'selection':
        final options = item['selection'] as List? ?? [];
        return DropdownButtonFormField<String>(
          key: ValueKey('$rev-$name'),
          initialValue: options.any((o) => o[0] == v) ? v : null,
          isExpanded: true,
          isDense: true,
          decoration: const InputDecoration(isDense: true),
          items: [
            for (final o in options)
              DropdownMenuItem(value: '${o[0]}', child: Text('${o[1]}')),
          ],
          onChanged: (s) => setState(() => changes[name] = s ?? false),
        );
      case 'date':
      case 'datetime':
        return tapBox(
          changes.containsKey(name)
              ? showDate(changes[name], type)
              : showValue(asMap(values[name])['display']),
          Icons.event,
          () => pickDate(name, type, v),
        );
      case 'many2one':
        final shown = changes.containsKey(name)
            ? showValue(changes[name])
            : showValue(asMap(values[name])['display']);
        return tapBox(shown, Icons.arrow_drop_down, () => pickRecord(item));
      default:
        return Text(showValue(asMap(values[name])['display'], type));
    }
  }

  Widget tapBox(String text, IconData icon, VoidCallback onTap) => InkWell(
    onTap: onTap,
    borderRadius: BorderRadius.circular(6),
    child: InputDecorator(
      decoration: InputDecoration(isDense: true, suffixIcon: Icon(icon)),
      child: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis),
    ),
  );

  String fmtPlain(num n) => n == n.roundToDouble() ? '${n.round()}' : '$n';

  String showDate(dynamic v, String type) {
    if (v is! String || v.isEmpty) return '—';
    final d = DateTime.parse(type == 'datetime' ? '${v}Z' : v).toLocal();
    final day =
        '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';
    return type == 'datetime'
        ? '$day ${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}'
        : day;
  }

  Future<void> pickDate(String name, String type, dynamic current) async {
    DateTime initial = DateTime.now();
    if (current is String && current.isNotEmpty) {
      initial =
          DateTime.tryParse(
            type == 'datetime' ? '${current}Z' : current,
          )?.toLocal() ??
          initial;
    }
    final d = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (d == null || !mounted) return;
    if (type == 'date') {
      setState(() => changes[name] = d.toIso8601String().substring(0, 10));
      return;
    }
    final t = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(initial),
    );
    if (t == null || !mounted) return;
    final utc = DateTime(d.year, d.month, d.day, t.hour, t.minute).toUtc();
    setState(
      () => changes[name] = utc
          .toIso8601String()
          .replaceFirst('T', ' ')
          .substring(0, 19),
    );
  }

  Future<void> pickRecord(RowData item) async {
    final field = '${item['name']}';
    final dependencies = item['picker_fields'];
    final picked = await showModalBottomSheet<RowData>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _RecordPicker(
        api: widget.api,
        model: '${item['relation']}',
        title: '${item['string']}',
        allowClear: !required(item),
        source: dependencies is List
            ? {
                'model': widget.model,
                'field': field,
                'values': {
                  for (final name in dependencies.whereType<String>())
                    name: relationId(name),
                },
              }
            : null,
      ),
    );
    if (picked == null || !mounted) return;
    if (picked['id'] == relationId(field)) return;
    setState(() {
      changes[field] = picked['id'] == false ? false : picked;
      for (final dependent in allItems()) {
        final name = '${dependent['name']}';
        final fields = dependent['picker_fields'];
        if (fields is List &&
            fields.contains(field) &&
            relationId(name) is int) {
          changes[name] = false;
        }
      }
    });
  }

  dynamic relationId(String name) {
    final value = raw(name);
    return value is Map ? value['id'] : value;
  }

  Widget lines(RowData item) {
    final name = '${item['name']}';
    final v = asMap(values[name]);
    final rows = asList(v['rows']);
    final cols = asList(item['columns']);
    final canAdd = canAddLine(item);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '${item['string']} (${v['count'] ?? 0})',
                  style: TextStyle(color: brandMuted, fontSize: 13),
                ),
              ),
              if (canAdd)
                TextButton.icon(
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                  ),
                  onPressed: () => openLine(item, null),
                  icon: const Icon(Icons.add, size: 18),
                  label: const Text('Thêm dòng'),
                ),
            ],
          ),
          for (final r in rows)
            InkWell(
              onTap: () => openLine(item, r),
              child: Container(
                width: double.infinity,
                margin: const EdgeInsets.only(top: 4),
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: brandCanvas,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${r['name']}',
                      style: const TextStyle(fontWeight: FontWeight.w500),
                    ),
                    if (cols.isNotEmpty)
                      Text(
                        [
                          for (final c in cols)
                            if (!isEmptyValue(asMap(r['values'])[c['name']]) &&
                                c['name'] != 'name' &&
                                c['name'] != r['title_col'])
                              '${c['string']}: ${showValue(asMap(r['values'])[c['name']], c['type'])}',
                        ].join(' · '),
                        style: TextStyle(
                          color: brandMuted,
                          fontSize: 12,
                        ),
                      ),
                  ],
                ),
              ),
            ),
          if ((v['count'] ?? 0) > rows.length)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                '… và ${(v['count'] ?? 0) - rows.length} dòng nữa',
                style: TextStyle(color: brandMuted, fontSize: 12),
              ),
            ),
        ],
      ),
    );
  }

  Future<void> openLine(RowData item, RowData? row) async {
    final changed = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => RecordForm(
          api: widget.api,
          model: '${item['relation']}',
          resId: row?['id'],
          title: row?['name'] ?? 'Thêm ${item['string']}',
          context: row == null
              ? {'default_${item['relation_field']}': id}
              : const {},
        ),
      ),
    );
    if (mounted && changed != false) await load();
  }

  @override
  Widget build(BuildContext context) {
    final d = data;
    final title = d != null && '${d['name']}'.isNotEmpty
        ? '${d['name']}'
        : widget.title;
    Widget body;
    if (d == null) {
      body = error.isNotEmpty
          ? ErrorBox(error, onRetry: load)
          : const Center(child: CircularProgressIndicator());
    } else {
      final pages = [
        for (final p in asList(form['pages']))
          if (!hidden(p['key'])) p,
      ];
      final empties = emptyCount(pages);
      // trang có nội dung đầu tiên (thường là thông tin chính) mở sẵn
      final main = pages.where(hasContent).firstOrNull;
      body = RefreshIndicator(
        onRefresh: editing ? () async {} : load,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 24),
          children: [
            statusbar(),
            headerButtons(),
            for (final t in asList(form['title']))
              if (shown(t))
                !['char', 'text'].contains(t['type'])
                    ? field(t)
                    : editing && !readonly(t)
                    ? Padding(
                        padding: const EdgeInsets.only(bottom: 6),
                        child: editorText(t, '${t['string']}'),
                      )
                    : Padding(
                        padding: const EdgeInsets.fromLTRB(4, 4, 4, 6),
                        child: Text(
                          showValue(asMap(values[t['name']])['display']),
                          style: const TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
            for (final s in asList(form['sections'])) section(s),
            for (final p in pages)
              if (editing || showEmpty || hasContent(p)) Card(
                key: ValueKey('page-${p['key']}'),
                elevation: 0,
                color: brandSurface,
                margin: const EdgeInsets.symmetric(vertical: 5),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                  side: BorderSide(color: brandBorder),
                ),
                clipBehavior: Clip.antiAlias,
                child: ExpansionTile(
                  title: Text(
                    '${p['label']}',
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  initiallyExpanded: identical(p, main),
                  childrenPadding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
                  shape: const Border(),
                  children: [for (final s in asList(p['sections'])) section(s)],
                ),
              ),
            if (empties > 0)
              Center(
                child: TextButton.icon(
                  onPressed: () => setState(() => showEmpty = !showEmpty),
                  icon: Icon(showEmpty ? Icons.expand_less : Icons.expand_more),
                  label: Text(showEmpty ? 'Ẩn ô trống' : 'Hiện $empties ô trống'),
                ),
              ),
          ],
        ),
      );
    }
    final footer = visibleButtons('footer');
    Widget? bottom;
    if (d != null) {
      if (widget.wizard) {
        bottom = _BottomBar(
          children: [
            OutlinedButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('Hủy'),
            ),
            for (final b in footer)
              FilledButton(
                style: FilledButton.styleFrom(backgroundColor: brandFill),
                onPressed: busy ? null : () => press(b),
                child: Text('${b['string']}'),
              ),
            if (footer.isEmpty)
              FilledButton(
                onPressed: busy
                    ? null
                    : () async {
                        final nav = Navigator.of(context);
                        if (await save() != null) nav.pop(true);
                      },
                child: const Text('Lưu'),
              ),
          ],
        );
      } else if (editing) {
        bottom = _BottomBar(
          children: [
            OutlinedButton(
              onPressed: busy
                  ? null
                  : () {
                      if (id == null) {
                        Navigator.of(context).maybePop(false);
                      } else {
                        setState(() {
                          changes.clear();
                          editing = false;
                          rev++;
                        });
                      }
                    },
              child: const Text('Hủy'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: brandFill),
              onPressed: busy ? null : save,
              child: Text(busy ? 'Đang lưu…' : 'Lưu'),
            ),
          ],
        );
      } else if (canWrite && editableItems().isNotEmpty) {
        bottom = _BottomBar(
          children: [
            FilledButton.tonalIcon(
              onPressed: () => setState(() => editing = true),
              icon: const Icon(Icons.edit_outlined),
              label: const Text('Sửa'),
            ),
          ],
        );
      }
    }
    return PopScope(
      canPop: widget.embedded || !changedSomething,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) Navigator.of(context).pop(true);
      },
      child: Scaffold(
        appBar: widget.embedded && !widget.wizard
            ? null
            : AppBar(
                title: Text(title, overflow: TextOverflow.ellipsis),
                actions: [
                  if (d != null && !widget.wizard)
                    PopupMenuButton<String>(
                      onSelected: (v) => v == 'delete' ? remove() : load(),
                      itemBuilder: (_) => [
                        const PopupMenuItem(
                          value: 'reload',
                          child: Text('Tải lại'),
                        ),
                        if (d['can_unlink'] == true)
                          const PopupMenuItem(
                            value: 'delete',
                            child: Text('Xóa'),
                          ),
                      ],
                    ),
                ],
              ),
        body: body,
        bottomNavigationBar: bottom,
      ),
    );
  }
}

class _BottomBar extends StatelessWidget {
  final List<Widget> children;
  const _BottomBar({required this.children});
  @override
  Widget build(BuildContext context) => SafeArea(
    child: Container(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
      decoration: BoxDecoration(
        color: brandSurface,
        border: Border(top: BorderSide(color: brandBorder)),
      ),
      child: Row(
        children: [
          for (final c in children)
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: SizedBox(height: 46, child: c),
              ),
            ),
        ],
      ),
    ),
  );
}

class _RecordPicker extends StatefulWidget {
  final Odoo api;
  final String model, title;
  final bool allowClear;
  final RowData? source;
  const _RecordPicker({
    required this.api,
    required this.model,
    required this.title,
    required this.allowClear,
    this.source,
  });
  @override
  State<_RecordPicker> createState() => _RecordPickerState();
}

class _RecordPickerState extends State<_RecordPicker> {
  List<RowData> rows = [];
  String error = '';
  int request = 0;

  @override
  void initState() {
    super.initState();
    find('');
  }

  Future<void> find(String q) async {
    final my = ++request;
    try {
      final r = asList(
        await widget.api.ui('name_search', {
          'model': widget.model,
          'query': q,
          'limit': 30,
          if (widget.source != null) 'source': widget.source,
        }),
      );
      if (mounted && my == request) setState(() => rows = r);
    } catch (e) {
      if (mounted) setState(() => error = '$e');
    }
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
    child: SizedBox(
      height: MediaQuery.sizeOf(context).height * .7,
      child: Column(
        children: [
          ListTile(
            title: Text(
              'Chọn ${widget.title.toLowerCase()}',
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
            trailing: widget.allowClear
                ? TextButton(
                    onPressed: () =>
                        Navigator.pop(context, {'id': false, 'name': ''}),
                    child: const Text('Bỏ chọn'),
                  )
                : null,
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: TextField(
              autofocus: true,
              onChanged: find,
              decoration: const InputDecoration(
                isDense: true,
                prefixIcon: Icon(Icons.search),
                hintText: 'Tìm…',
              ),
            ),
          ),
          if (error.isNotEmpty) Text(error),
          Expanded(
            child: ListView(
              children: [
                for (final r in rows)
                  ListTile(
                    title: Text('${r['name']}'),
                    onTap: () => Navigator.pop(context, r),
                  ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}
