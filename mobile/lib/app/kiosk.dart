import 'package:flutter/material.dart';
import '../generic/ui_api.dart';
import '../odoo.dart';
import '../style.dart';

/// Máy chấm công chung (chế độ ki-ốt): đặt điện thoại/máy tính bảng ở quầy,
/// nhân viên chọn tên, nhập PIN, vào/ra ca.
class KioskPage extends StatefulWidget {
  final Odoo api;
  final Widget? leading;
  final String title;
  const KioskPage({super.key, required this.api, this.leading, this.title = 'Máy chấm công'});
  @override
  State<KioskPage> createState() => _KioskPageState();
}

class _KioskPageState extends State<KioskPage> {
  RowData? data;
  String error = '';

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    try {
      final d = await widget.api.uiMap('kiosk_employees');
      if (mounted) {
        setState(() {
          data = d;
          error = '';
        });
      }
    } catch (e) {
      if (mounted) setState(() => error = '$e');
    }
  }

  Future<void> tap(RowData e) async {
    String pin = '';
    if (data?['use_pin'] == true && e['has_pin'] != true) {
      toast(context, '${e['name']} chưa có mã PIN. Nhờ quản lý đặt mã PIN trong hồ sơ nhân viên.');
      return;
    }
    if (data?['use_pin'] == true) {
      final entered = await showDialog<String>(context: context, builder: (_) => _PinDialog(name: '${e['name']}'));
      if (entered == null) return;
      pin = entered;
    }
    try {
      final r = await widget.api.uiMap('kiosk_check', {'employee_id': e['id'], 'pin': pin});
      if (!mounted) return;
      await showDialog(
        context: context,
        builder: (c) => AlertDialog(
          icon: Icon(r['in'] == true ? Icons.login : Icons.logout, color: r['in'] == true ? successGreen : warnOrange, size: 44),
          title: Text(r['in'] == true ? 'Chào ${r['name']}!' : 'Tạm biệt ${r['name']}!'),
          content: Text(r['in'] == true ? 'Đã vào ca.' : 'Đã ra ca. Hôm nay làm ${fmtNum(r['hours_today'] ?? 0)} giờ.', textAlign: TextAlign.center),
          actions: [FilledButton(onPressed: () => Navigator.pop(c), child: const Text('Xong'))],
        ),
      );
      await load();
    } catch (err) {
      if (mounted) toast(context, '$err');
    }
  }

  @override
  Widget build(BuildContext context) {
    final emps = asList(data?['employees']);
    return Scaffold(
      appBar: AppBar(
        leading: widget.leading,
        title: Text(widget.title),
        actions: [IconButton(onPressed: load, icon: const Icon(Icons.refresh))],
      ),
      body: data == null
          ? (error.isEmpty ? const Center(child: CircularProgressIndicator()) : ErrorBox(error, onRetry: load))
          : GridView.builder(
              padding: const EdgeInsets.all(12),
              gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
                maxCrossAxisExtent: MediaQuery.textScalerOf(context).scale(180), // chữ to thì ít cột hơn
                mainAxisExtent: 108 + MediaQuery.textScalerOf(context).scale(72), // ảnh + tên hai dòng + trạng thái
                crossAxisSpacing: 10,
                mainAxisSpacing: 10,
              ),
              itemCount: emps.length,
              itemBuilder: (_, i) {
                final e = emps[i];
                final inShift = e['in'] == true;
                return Panel(
                  onTap: () => tap(e),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      CircleAvatar(
                        radius: 28,
                        backgroundColor: colorFor('${e['name']}'),
                        child: Text('${e['name']}'.characters.first, style: const TextStyle(color: Colors.white, fontSize: 22)),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        '${e['name']}',
                        maxLines: 2,
                        textAlign: TextAlign.center,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      Text(
                        inShift ? '● Trong ca' : 'Ngoài ca',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 12, color: inShift ? successGreen : brandMuted),
                      ),
                    ],
                  ),
                );
              },
            ),
    );
  }
}

class _PinDialog extends StatefulWidget {
  final String name;
  const _PinDialog({required this.name});
  @override
  State<_PinDialog> createState() => _PinDialogState();
}

class _PinDialogState extends State<_PinDialog> {
  String pin = '';
  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.name, textAlign: TextAlign.center),
    content: SizedBox(
      width: 260,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(pin.isEmpty ? 'Nhập mã PIN' : '•' * pin.length, style: const TextStyle(fontSize: 26, letterSpacing: 6)),
          const SizedBox(height: 12),
          GridView.count(
            crossAxisCount: 3,
            shrinkWrap: true,
            childAspectRatio: 1.6,
            physics: const NeverScrollableScrollPhysics(),
            children: [
              for (final k in ['1', '2', '3', '4', '5', '6', '7', '8', '9', '⌫', '0', 'OK'])
                Padding(
                  padding: const EdgeInsets.all(4),
                  child: FilledButton.tonal(
                    onPressed: () {
                      if (k == 'OK') {
                        Navigator.pop(context, pin);
                      } else if (k == '⌫') {
                        if (pin.isNotEmpty) setState(() => pin = pin.substring(0, pin.length - 1));
                      } else if (pin.length < 8) {
                        setState(() => pin += k);
                      }
                    },
                    child: Text(k, style: const TextStyle(fontSize: 18)),
                  ),
                ),
            ],
          ),
        ],
      ),
    ),
  );
}
