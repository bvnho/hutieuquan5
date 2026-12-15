import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'odoo.dart';
import 'pos.dart';

import 'style.dart';
import 'live.dart';
import 'work.dart';
import 'attendance.dart';

const titles = ['Nồi nước lèo', 'Thực đơn', 'Doanh số'];
void main() => runApp(
  MaterialApp(
    debugShowCheckedModeBanner: false,
    locale: const Locale('vi'),
    supportedLocales: const [Locale('vi')],
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    theme: ThemeData(
      colorScheme: ColorScheme.fromSeed(seedColor: green),
      scaffoldBackgroundColor: const Color(0xfffffaf1),
      inputDecorationTheme: const InputDecorationTheme(
        border: OutlineInputBorder(),
        filled: true,
        fillColor: Colors.white,
      ),
    ),
    home: const Shop(),
  ),
);

String label(dynamic v) => v is List ? v.last : '—';

class Shop extends StatefulWidget {
  const Shop({super.key});
  @override
  State<Shop> createState() => _ShopState();
}

class _ShopState extends State<Shop> with LivePage<Shop> {
  @override
  Future<void> refreshVisible() async {
    if (api != null && !busy) await reload();
  }

  final inputs = [
    for (final s in [
      kDebugMode
          ? (Platform.isAndroid
                ? 'http://10.0.2.2:8069'
                : 'http://localhost:8069')
          : '',
      'hutieu',
      '',
      '',
    ])
      TextEditingController(text: s),
  ];
  Odoo? api;
  bool busy = false;
  String error = '', query = '';
  int tab = 0;
  DateTime day = DateTime.now().toUtc().add(const Duration(hours: 7));
  Future<List<RowData>>? result;
  @override
  void dispose() {
    for (final c in inputs) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> login() async {
    setState(() {
      busy = true;
      error = '';
    });
    Odoo? client;
    try {
      if (inputs.any((c) => c.text.isEmpty)) {
        throw 'Vui lòng nhập đủ thông tin.';
      }
      client = Odoo(Uri.parse(inputs.first.text.trim()));
      await client.login(
        inputs[1].text.trim(),
        inputs[2].text.trim(),
        inputs[3].text,
      );
      inputs.last.clear();
      if (!mounted) {
        client.close();
        return;
      }
      api = client;
      reload();
    } catch (e) {
      client?.close();
      error = e is String ? e : 'Kiểm tra địa chỉ Odoo.';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> reload() async {
    // Thân hàm dạng khối: callback của setState không được trả về Future,
    // nếu không Flutter (bản debug) báo lỗi và bỏ qua việc vẽ lại -> tab bấm không đổi.
    final next = api!.read(tab, day.toIso8601String().substring(0, 10));
    setState(() {
      result = next;
    });
    try {
      await result;
    } catch (_) {
      /* FutureBuilder displays errors. */
    }
  }

  Widget signIn() => Center(
    child: SingleChildScrollView(
      padding: const EdgeInsets.all(26),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 400),
        child: Column(
          children: [
            Image.asset('logo.png', height: 108),
            const Text(
              'Hủ tiếu Quận 5',
              style: TextStyle(
                fontSize: 29,
                fontWeight: FontWeight.bold,
                color: green,
              ),
            ),
            const Padding(
              padding: EdgeInsets.only(bottom: 26),
              child: Text('Dành cho nhân viên'),
            ),
            for (int i = 0; i < 4; i++)
              Padding(
                padding: const EdgeInsets.only(bottom: 14),
                child: TextField(
                  controller: inputs[i],
                  enabled: !busy,
                  autocorrect: false,
                  obscureText: i == 3,
                  textInputAction: i == 3
                      ? TextInputAction.done
                      : TextInputAction.next,
                  onSubmitted: i == 3 ? (_) => login() : null,
                  decoration: InputDecoration(
                    labelText: [
                      'Máy chủ Odoo',
                      'Cơ sở dữ liệu',
                      'Tài khoản',
                      'Mật khẩu',
                    ][i],
                  ),
                ),
              ),
            if (error.isNotEmpty)
              Text(error, style: const TextStyle(color: Colors.red)),
            FilledButton(
              onPressed: busy ? null : login,
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(52),
                backgroundColor: green,
              ),
              child: Text(busy ? 'Đang kết nối…' : 'Đăng nhập'),
            ),
          ],
        ),
      ),
    ),
  );
  Widget content(List<RowData> rows) {
    num total(String key) => rows.fold<num>(0, (s, r) => s + r[key]);
    final items = rows
        .where((r) => r.values.join(' ').toLowerCase().contains(query))
        .toList();
    final (heading, value, detail) = switch (tab) {
      0 => (
        'Đã nấu',
        '${rows.where((r) => r["state"] == "done").fold<num>(0, (s, r) => s + r["qty_cooked"])} lít',
        '${rows.where((r) => r["state"] == "draft").length} nồi đang chuẩn bị',
      ),
      1 => ('Thực đơn', '${rows.length} món', 'Giá bán niêm yết'),
      _ => (
        'Doanh thu gồm thuế',
        money(total('amount')),
        'Lãi gộp   ${money(total("margin"))}',
      ),
    };
    return RefreshIndicator(
      onRefresh: reload,
      child: ListView.builder(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(16),
        itemCount: items.length + 2,
        itemBuilder: (context, i) {
          if (i == 0) {
            return Container(
              decoration: BoxDecoration(
                color: green,
                borderRadius: BorderRadius.circular(22),
              ),
              padding: const EdgeInsets.all(22),
              child: DefaultTextStyle(
                style: const TextStyle(color: Colors.white, fontSize: 15),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(heading),
                    Text(
                      value,
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 32,
                      ),
                    ),
                    Text(
                      detail,
                      style: const TextStyle(color: Color(0xffffd891)),
                    ),
                  ],
                ),
              ),
            );
          }
          if (i == 1) {
            return Padding(
              padding: const EdgeInsets.symmetric(vertical: 16),
              child: Column(
                children: [
                  TextField(
                    key: ValueKey(tab),
                    onChanged: (s) => setState(() => query = s.toLowerCase()),
                    decoration: const InputDecoration(
                      prefixIcon: Icon(Icons.search),
                      hintText: 'Tìm trong danh sách',
                    ),
                  ),
                  if (items.isEmpty)
                    const Padding(
                      padding: EdgeInsets.all(24),
                      child: Text('Không có dữ liệu phù hợp'),
                    ),
                ],
              ),
            );
          }
          final r = items[i - 2];
          final (title, sub, amount) = switch (tab) {
            0 => (
              '${r["name"]} · ${label(r["warehouse_id"])}',
              '${const {"draft": "Đang chuẩn bị", "done": "Đã xong", "cancel": "Đã hủy"}[r["state"]]} · ${label(r["user_id"])}${r["note"] is String ? "\n${r["note"]}" : ""}',
              r["state"] == "cancel"
                  ? "—"
                  : "${r[r["state"] == "done" ? "qty_cooked" : "qty_planned"]} L",
            ),
            1 => (
              r['name'] as String,
              const {
                'dish': 'Hủ tiếu',
                'drink': 'Đồ uống',
                'topping': 'Món thêm',
              }[r['hutieu_type']]!,
              money(r['list_price']),
            ),
            _ => (
              '${r["qty"]} × ${label(r["product_id"])}',
              '${label(r["pos_config_id"])} · ${label(r["employee_id"])}',
              money(r['amount']),
            ),
          };
          return Card(
            color: Colors.white,
            elevation: 0,
            child: ListTile(
              title: Text(title),
              subtitle: Text(sub),
              trailing: Text(
                amount,
                style: const TextStyle(
                  color: green,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (api == null) return Scaffold(body: SafeArea(child: signIn()));
    return Scaffold(
      appBar: AppBar(
        title: Text(titles[tab]),
        actions: [
          TextButton.icon(
            icon: const Icon(Icons.point_of_sale),
            label: const Text('Bán hàng'),
            onPressed: () async {
              await Navigator.of(
                context,
              ).push(MaterialPageRoute(builder: (_) => PosPage(api: api!)));
              if (mounted) reload();
            },
          ),
          IconButton(
            tooltip: 'Chấm công',
            icon: const Icon(Icons.badge_outlined),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => AttendancePage(api: api!)),
            ),
          ),
          IconButton(onPressed: reload, icon: const Icon(Icons.refresh)),
          IconButton(
            tooltip: 'Đăng xuất',
            onPressed: () {
              api!.close();
              setState(() {
                api = null;
                result = null;
                tab = 0;
                query = '';
              });
            },
            icon: const Icon(Icons.logout),
          ),
        ],
      ),
      body: Column(
        children: [
          ListTile(
            title: Text(api!.user),
            trailing: tab == 1
                ? null
                : TextButton.icon(
                    icon: const Icon(Icons.calendar_today),
                    label: Text('${day.day}/${day.month}/${day.year}'),
                    onPressed: () async {
                      final d = await showDatePicker(
                        context: context,
                        initialDate: day,
                        firstDate: DateTime(2000),
                        lastDate: DateTime(2100),
                      );
                      if (d != null && mounted) {
                        day = d;
                        reload();
                      }
                    },
                  ),
          ),
          Expanded(
            child: FutureBuilder<List<RowData>>(
              key: ValueKey((tab, day)),
              future: result,
              builder: (context, s) {
                if (!s.hasData && s.connectionState != ConnectionState.done) {
                  return const Center(child: CircularProgressIndicator());
                }
                if (s.hasError) {
                  return Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text('${s.error}', textAlign: TextAlign.center),
                    ),
                  );
                }
                return content(s.requireData);
              },
            ),
          ),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: tab,
        onDestinationSelected: (i) async {
          if (i == 3) {
            await Navigator.of(
              context,
            ).push(MaterialPageRoute(builder: (_) => WorkPage(api: api!)));
            if (mounted) await reload();
            return;
          }
          if (tab != i) {
            tab = i;
            query = '';
            reload();
          }
        },
        destinations: [
          for (int i = 0; i < 3; i++)
            NavigationDestination(
              icon: Icon(
                [Icons.soup_kitchen, Icons.restaurant_menu, Icons.bar_chart][i],
              ),
              label: titles[i],
            ),
          const NavigationDestination(
            icon: Icon(Icons.work_outline),
            label: 'Công việc',
          ),
        ],
      ),
    );
  }
}
