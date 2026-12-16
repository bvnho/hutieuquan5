import 'package:flutter/material.dart';
import 'live.dart';
import 'odoo.dart';
import 'style.dart';
import 'work.dart' show shopNow, shopTime;

/// Chấm công Vào ca / Ra ca cho chính người đăng nhập.
/// Dùng chung dữ liệu với "Máy chấm công" và menu Nhân viên → Chấm công trên web.
class AttendancePage extends StatefulWidget {
  final Odoo api;
  const AttendancePage({super.key, required this.api});
  @override
  State<AttendancePage> createState() => _AttendanceState();
}

class _AttendanceState extends State<AttendancePage>
    with LivePage<AttendancePage> {
  RowData? state;
  String error = '';
  bool busy = false;

  @override
  void initState() {
    super.initState();
    load();
  }

  @override
  Future<void> refreshVisible() => load();

  Future<void> load() => _run(() => widget.api.pos('attendance'));

  Future<void> check() async {
    final inShift = state?['checked_in'] == true;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(inShift ? 'Ra ca?' : 'Vào ca?'),
        content: Text(
          'Ghi nhận lúc ${_clock(shopNow())} cho ${state?['employee'] ?? 'bạn'}.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Hủy'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: odooPrimary),
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Xác nhận'),
          ),
        ],
      ),
    );
    if (ok == true) await _run(() => widget.api.pos('check'));
  }

  Future<void> _run(Future<dynamic> Function() call) async {
    if (busy) return;
    setState(() {
      busy = true;
      error = '';
    });
    try {
      final r = await call() as RowData;
      if (mounted) setState(() => state = r);
    } catch (e) {
      if (mounted) setState(() => error = '$e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  String _clock(DateTime t) =>
      '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

  String _hours(num h) {
    final m = (h * 60).round();
    return '${m ~/ 60} giờ ${(m % 60).toString().padLeft(2, '0')} phút';
  }

  @override
  Widget build(BuildContext context) {
    final s = state;
    final inShift = s?['checked_in'] == true;
    final noEmployee = s != null && s['employee'] == false;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Chấm công'),
        actions: [IconButton(onPressed: load, icon: const Icon(Icons.refresh))],
      ),
      body: RefreshIndicator(
        onRefresh: load,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(16),
          children: [
            Container(
              decoration: BoxDecoration(
                color: odooPrimary,
                borderRadius: BorderRadius.circular(22),
              ),
              padding: const EdgeInsets.all(22),
              child: DefaultTextStyle(
                style: const TextStyle(color: Colors.white, fontSize: 15),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      s == null || noEmployee
                          ? 'Chấm công'
                          : '${s['employee']}',
                    ),
                    Text(
                      s == null
                          ? '…'
                          : noEmployee
                          ? 'Chưa gắn nhân viên'
                          : inShift
                          ? 'Đang trong ca'
                          : 'Ngoài ca',
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 32,
                      ),
                    ),
                    Text(
                      s == null || noEmployee
                          ? 'Nhờ quản lý gắn tài khoản với hồ sơ nhân viên'
                          : [
                              if (inShift && s['since'] is String)
                                'Vào ca lúc ${_clock(shopTime(s['since']))}',
                              'Hôm nay ${_hours(s['hours_today'] ?? 0)}',
                            ].join('   '),
                      style: const TextStyle(color: Color(0xffffd891)),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 20),
            if (error.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Text(error, style: const TextStyle(color: Colors.red)),
              ),
            FilledButton.icon(
              onPressed: busy || s == null || noEmployee ? null : check,
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(56),
                backgroundColor: inShift ? Colors.deepOrange : odooPrimary,
              ),
              icon: Icon(inShift ? Icons.logout : Icons.login),
              label: Text(
                busy
                    ? 'Đang gửi…'
                    : inShift
                    ? 'Ra ca'
                    : 'Vào ca',
                style: const TextStyle(fontSize: 18),
              ),
            ),
            if (s?['shifts'] is List) ...[
              const SizedBox(height: 16),
              const Text(
                'Kế hoạch hôm nay',
                style: TextStyle(
                  color: odooPrimary,
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                ),
              ),
              if (s!['shifts'].isEmpty) const Text('Chưa có ca đã xếp.'),
              for (final line in s['shifts'])
                Card(
                  color: Colors.white,
                  elevation: 0,
                  child: ListTile(
                    leading: const Icon(Icons.schedule, color: odooPrimary),
                    title: Text(line),
                  ),
                ),
            ],
            const Padding(
              padding: EdgeInsets.only(top: 16),
              child: Text(
                'Giờ vào/ra lưu trên Odoo, xem lại ở Nhân viên → Chấm công và Bảng giờ làm trên web.',
                textAlign: TextAlign.center,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
