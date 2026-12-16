import 'package:flutter/material.dart';
import '../generic/ui_api.dart';
import '../odoo.dart';
import '../style.dart';
import 'scan.dart';

/// Academy (khóa học tự làm module của Odoo Mates): đọc khóa học, từng bước, mã nguồn mẫu.
class AcademyPage extends StatefulWidget {
  final Odoo api;
  final Widget? leading;
  final String title;
  const AcademyPage({super.key, required this.api, this.leading, this.title = 'Academy'});
  @override
  State<AcademyPage> createState() => _AcademyPageState();
}

Future<dynamic> _ac(Odoo api, String op, [List args = const []]) => api.ui('academy', {'op': op, 'args': args});

class _AcademyPageState extends State<AcademyPage> {
  late Future<RowData> future = _ac(widget.api, 'academy_home').then(asMap);

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(leading: widget.leading, title: Text(widget.title)),
    body: FutureBuilder<RowData>(
      future: future,
      builder: (context, s) {
        if (s.hasError) return ErrorBox('${s.error}');
        if (!s.hasData) return const Center(child: CircularProgressIndicator());
        final courses = asList(s.requireData['courses']);
        return ListView(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 24),
          children: [
            for (final c in courses)
              Panel(
                onTap: () => Navigator.of(context).push(MaterialPageRoute(
                  builder: (_) => _Course(api: widget.api, keyName: '${c['key']}', title: '${c['name']}'),
                )),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(child: Text('${c['name']}', style: const TextStyle(fontWeight: FontWeight.bold))),
                        if (c['done'] is num && c['steps'] is num)
                          Text('${c['done']}/${c['steps']} bước', style: const TextStyle(color: odooPrimary, fontSize: 12)),
                      ],
                    ),
                    Text('${c['summary']}', style: const TextStyle(fontSize: 13, color: Colors.black54)),
                    Text('${c['level']} · ${c['minutes']} phút', style: const TextStyle(fontSize: 12)),
                  ],
                ),
              ),
          ],
        );
      },
    ),
  );
}

class _Course extends StatelessWidget {
  final Odoo api;
  final String keyName, title;
  const _Course({required this.api, required this.keyName, required this.title});
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(title)),
    body: FutureBuilder<RowData>(
      future: _ac(api, 'academy_open', [keyName]).then(asMap),
      builder: (context, s) {
        if (s.hasError) return ErrorBox('${s.error}');
        if (!s.hasData) return const Center(child: CircularProgressIndicator());
        return ListView(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 24),
          children: [
            for (final st in asList(s.requireData['steps']))
              Panel(
                onTap: () => Navigator.of(context).push(MaterialPageRoute(
                  builder: (_) => _Step(api: api, keyName: keyName, index: st['index']),
                )),
                child: Row(
                  children: [
                    Icon(st['done'] == true ? Icons.check_circle : Icons.circle_outlined,
                        color: st['done'] == true ? successGreen : Colors.black26, size: 20),
                    const SizedBox(width: 10),
                    Expanded(child: Text('${(st['index'] ?? 0) + 1}. ${st['title']}')),
                  ],
                ),
              ),
          ],
        );
      },
    ),
  );
}

class _Step extends StatelessWidget {
  final Odoo api;
  final String keyName;
  final int index;
  const _Step({required this.api, required this.keyName, required this.index});
  @override
  Widget build(BuildContext context) => FutureBuilder<RowData>(
    future: _ac(api, 'academy_step', [keyName, index]).then(asMap),
    builder: (context, s) {
      final st = s.data;
      return Scaffold(
        appBar: AppBar(title: Text(st == null ? 'Bước ${index + 1}' : '${st['title']}')),
        body: s.hasError
            ? ErrorBox('${s.error}')
            : st == null
            ? const Center(child: CircularProgressIndicator())
            : ListView(
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 24),
                children: [
                  Text('${st['explain']}', style: const TextStyle(fontSize: 15, height: 1.4)),
                  for (final note in [st['code_note'], st['live_note']])
                    if (note is String && note.isNotEmpty)
                      Padding(padding: const EdgeInsets.only(top: 8), child: Text(note, style: const TextStyle(color: Colors.black54))),
                  for (final f in asList(st['files']))
                    if (f['empty'] != true)
                      Panel(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('${f['path']}', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
                            const SizedBox(height: 4),
                            SingleChildScrollView(
                              scrollDirection: Axis.horizontal,
                              child: Text('${f['content']}', style: const TextStyle(fontFamily: 'monospace', fontSize: 11.5)),
                            ),
                          ],
                        ),
                      ),
                ],
              ),
      );
    },
  );
}

/// Bàn đăng ký sự kiện: quét vé để check-in khách.
class EventDeskPage extends StatefulWidget {
  final Odoo api;
  final Widget? leading;
  final String title;
  final int? eventId;
  const EventDeskPage({super.key, required this.api, this.leading, this.title = 'Bàn đăng ký', this.eventId});
  @override
  State<EventDeskPage> createState() => _EventDeskPageState();
}

class _EventDeskPageState extends State<EventDeskPage> {
  List<RowData> events = [];
  int? eventId;
  final log = <RowData>[];

  @override
  void initState() {
    super.initState();
    eventId = widget.eventId;
    widget.api.ui('events').then((e) {
      if (mounted) setState(() => events = asList(e));
    }).catchError((_) {});
  }

  Future<void> scan(String code) async {
    try {
      final r = asMap(await widget.api.ui('event_scan', {'barcode': code, 'event_id': eventId ?? false}));
      if (!mounted) return;
      setState(() => log.insert(0, {...r, 'code': code}));
      if (r['status'] == 'need_manual_confirmation' &&
          await confirmBox(context, 'Vé của sự kiện khác', '${r['name']} · ${r['event']}\nVẫn check-in?', 'Check-in') &&
          r['id'] is int) {
        await widget.api.ui('event_confirm', {'registration_id': r['id']});
        if (mounted) setState(() => log.first['message'] = 'Đã check-in (xác nhận tay).');
      }
    } catch (e) {
      if (mounted) toast(context, '$e');
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(leading: widget.leading, title: Text(widget.title)),
    body: ListView(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 24),
      children: [
        DropdownButtonFormField<int?>(
          initialValue: eventId,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Sự kiện', isDense: true),
          items: [
            const DropdownMenuItem(value: null, child: Text('Mọi sự kiện')),
            for (final e in events) DropdownMenuItem(value: e['id'] as int, child: Text('${e['name']}', overflow: TextOverflow.ellipsis)),
          ],
          onChanged: (v) => setState(() => eventId = v),
        ),
        const SizedBox(height: 10),
        ScanField(onCode: scan, hint: 'Quét hoặc nhập mã vé'),
        const SizedBox(height: 10),
        for (final r in log)
          Panel(
            child: Row(
              children: [
                Icon(r['ok'] == true ? Icons.check_circle : Icons.info_outline,
                    color: r['ok'] == true ? successGreen : Colors.deepOrange),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('${r['message']}', style: const TextStyle(fontWeight: FontWeight.w600)),
                      Text([r['name'], r['event'], r['code']].where((x) => '${x ?? ''}'.isNotEmpty && x != false).join(' · '),
                          style: const TextStyle(fontSize: 12, color: Colors.black54)),
                    ],
                  ),
                ),
              ],
            ),
          ),
      ],
    ),
  );
}
