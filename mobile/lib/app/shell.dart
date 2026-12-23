import 'package:flutter/material.dart';
import '../attendance.dart';
import '../generic/module.dart';
import '../generic/records.dart';
import '../generic/ui_api.dart';
import '../live.dart';
import '../odoo.dart';
import 'sell.dart';
import '../style.dart';
import '../work.dart' show shopNow, shopTime;
import 'discuss_call_dialog.dart';
import 'discuss_calls.dart';

/// Khung app sau đăng nhập: 4 tab, tab thứ 2 đổi theo vai trò.
class HomeShell extends StatefulWidget {
  final Odoo api;
  final VoidCallback onLogout;
  const HomeShell({super.key, required this.api, required this.onLogout});
  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  RowData? me;
  String error = '';
  int tab = 0;
  final built = <int>{0};
  late final DiscussCalls calls;
  DialogRoute<void>? callRoute;

  @override
  void initState() {
    super.initState();
    calls = DiscussCalls.of(widget.api)..addListener(_showCall);
    if (widget.api.cookie != null) calls.start();
    load();
  }

  void _showCall() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final current = calls.call;
      if (current == null) {
        _closeCallRoute();
      } else if (callRoute == null) {
        final route = DialogRoute<void>(
          context: context,
          barrierDismissible: false,
          useSafeArea: false,
          builder: (_) => DiscussCallDialog(calls: calls, call: current),
        );
        callRoute = route;
        Navigator.of(context, rootNavigator: true).push(route).whenComplete(() {
          if (!mounted || !identical(callRoute, route)) return;
          callRoute = null;
          calls.dismiss(current);
        });
      }
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  void _closeCallRoute() {
    final route = callRoute;
    callRoute = null;
    if (route != null && route.isActive) route.navigator?.removeRoute(route);
  }

  @override
  void dispose() {
    final route = callRoute;
    callRoute = null;
    if (route != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (route.isActive) route.navigator?.removeRoute(route);
      });
    }
    calls.removeListener(_showCall);
    calls.dispose();
    super.dispose();
  }

  Future<void> load() async {
    setState(() => error = '');
    try {
      final m = await widget.api.uiMap('me');
      if (mounted) setState(() => me = m);
    } catch (e) {
      if (mounted) setState(() => error = '$e');
    }
  }

  RowData get roles => asMap(me?['roles']);
  bool get sells => roles['cashier'] == true || roles['manager'] == true;
  bool get cooks => roles['kitchen'] == true;

  @override
  Widget build(BuildContext context) {
    if (me == null) {
      return Scaffold(
        body: error.isEmpty
            ? const Center(child: CircularProgressIndicator())
            : ErrorBox(error, onRetry: load),
      );
    }
    final pages = <(String, IconData, IconData, Widget Function())>[
      (
        'Hôm nay',
        Icons.today_outlined,
        Icons.today,
        () => TodayPage(
          api: widget.api,
          onOpenTab: (i) => setState(() {
            tab = i;
            built.add(i);
          }),
        ),
      ),
      if (sells)
        (
          'Bán hàng',
          Icons.point_of_sale_outlined,
          Icons.point_of_sale,
          () => SellPage(api: widget.api),
        )
      else if (cooks)
        (
          'Bếp',
          Icons.soup_kitchen_outlined,
          Icons.soup_kitchen,
          () => KitchenPage(api: widget.api, me: me!),
        ),
      ('Ứng dụng', Icons.apps_outlined, Icons.apps, () => AppsPage(api: widget.api)),
      (
        'Tôi',
        Icons.person_outline,
        Icons.person,
        () => MePage(api: widget.api, me: me!, onLogout: widget.onLogout),
      ),
    ];
    return Scaffold(
      body: IndexedStack(
        index: tab,
        children: [
          for (int i = 0; i < pages.length; i++)
            built.contains(i) ? pages[i].$4() : const SizedBox.shrink(),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        height: 64,
        selectedIndex: tab,
        onDestinationSelected: (i) => setState(() {
          FocusManager.instance.primaryFocus?.unfocus();
          tab = i;
          built.add(i);
        }),
        destinations: [
          for (final p in pages)
            NavigationDestination(
              icon: Icon(p.$2),
              selectedIcon: Icon(p.$3),
              label: p.$1,
            ),
        ],
      ),
    );
  }
}

// ======================================================================= Hôm nay
class TodayPage extends StatefulWidget {
  final Odoo api;
  final ValueChanged<int> onOpenTab;
  const TodayPage({super.key, required this.api, required this.onOpenTab});
  @override
  State<TodayPage> createState() => _TodayPageState();
}

class _TodayPageState extends State<TodayPage> with LivePage<TodayPage> {
  RowData? today, shift;
  String error = '';
  bool checking = false;

  @override
  void initState() {
    super.initState();
    load();
  }

  @override
  Future<void> refreshVisible() => load();

  Future<void> load() async {
    try {
      final results = await Future.wait([
        widget.api.uiMap('today'),
        widget.api.pos('attendance').then(asMap).catchError((_) => <String, dynamic>{}),
      ]);
      if (!mounted) return;
      setState(() {
        today = results[0];
        shift = results[1];
        error = '';
      });
    } catch (e) {
      if (mounted) setState(() => error = '$e');
    }
  }

  String clock(DateTime t) =>
      '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

  String hours(num h) {
    final m = (h * 60).round();
    return '${m ~/ 60}g${(m % 60).toString().padLeft(2, '0')}';
  }

  Future<void> check() async {
    final inShift = shift?['checked_in'] == true;
    if (!await confirmBox(
      context,
      inShift ? 'Ra ca?' : 'Vào ca?',
      'Ghi nhận lúc ${clock(shopNow())}.',
      'Xác nhận',
    )) {
      return;
    }
    setState(() => checking = true);
    try {
      final r = asMap(await widget.api.pos('check'));
      if (mounted) setState(() => shift = r);
    } catch (e) {
      if (mounted) toast(context, '$e');
    } finally {
      if (mounted) setState(() => checking = false);
    }
  }

  Widget shiftCard() {
    final s = shift ?? {};
    final noEmployee = s.isEmpty || s['employee'] == false;
    final inShift = s['checked_in'] == true;
    final shifts = s['shifts'] is List ? s['shifts'] as List : const [];
    return Container(
      decoration: BoxDecoration(
        color: odooPrimary,
        borderRadius: BorderRadius.circular(20),
      ),
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 14),
      child: DefaultTextStyle(
        style: const TextStyle(color: Colors.white, fontSize: 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        noEmployee
                            ? 'Chấm công'
                            : inShift
                            ? 'Đang trong ca'
                            : 'Ngoài ca',
                        style: const TextStyle(
                          fontSize: 24,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      Text(
                        noEmployee
                            ? 'Tài khoản chưa gắn hồ sơ nhân viên'
                            : [
                                if (inShift && s['since'] is String)
                                  'Vào lúc ${clock(shopTime(s['since']))}',
                                'Hôm nay ${hours(s['hours_today'] ?? 0)}',
                              ].join(' · '),
                        style: const TextStyle(color: Color(0xffffd891)),
                      ),
                    ],
                  ),
                ),
                FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: inShift
                        ? Colors.deepOrange
                        : successGreen,
                    minimumSize: const Size(0, 46),
                  ),
                  onPressed: noEmployee || checking ? null : check,
                  icon: Icon(inShift ? Icons.logout : Icons.login),
                  label: Text(inShift ? 'Ra ca' : 'Vào ca'),
                ),
              ],
            ),
            if (shifts.isNotEmpty) ...[
              const Divider(color: Colors.white24, height: 18),
              for (final line in shifts.take(3))
                Padding(
                  padding: const EdgeInsets.only(bottom: 2),
                  child: Row(
                    children: [
                      const Icon(Icons.schedule, size: 15, color: Colors.white70),
                      const SizedBox(width: 6),
                      Expanded(child: Text('$line')),
                    ],
                  ),
                ),
            ],
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                style: TextButton.styleFrom(
                  foregroundColor: Colors.white,
                  visualDensity: VisualDensity.compact,
                ),
                onPressed: () async {
                  await Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => AttendancePage(api: widget.api),
                    ),
                  );
                  load();
                },
                child: const Text('Chi tiết chấm công ›'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget card(RowData c) {
    final lines = [for (final l in (c['lines'] as List? ?? [])) '$l'];
    return Panel(
      onTap: () {
        if (c['action'] is int) {
          ActionView.open(context, widget.api, actionId: c['action'], title: '${c['title']}')
              .then((_) => load());
        } else if (c['model'] is String) {
          ActionView.open(
            context,
            widget.api,
            title: '${c['title']}',
            action: {
              'type': 'window',
              'name': c['title'],
              'model': c['model'],
              'views': [
                [false, 'list'],
                [false, 'form'],
              ],
              'domain': [],
              'context': {},
            },
          ).then((_) => load());
        }
      },
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CircleAvatar(
            radius: 20,
            backgroundColor: odooPrimary.withValues(alpha: .1),
            child: Icon(menuIcon('${c['title']}'), color: odooPrimary, size: 21),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${c['title']}',
                  style: const TextStyle(color: Colors.black54, fontSize: 13),
                ),
                Text(
                  '${c['value']}',
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                for (final l in lines.take(4))
                  Text(
                    l,
                    style: const TextStyle(fontSize: 13, color: Colors.black87),
                  ),
              ],
            ),
          ),
          const Icon(Icons.chevron_right, color: Colors.black26),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final me = asMap(today?['me']);
    final user = asMap(me['user']);
    final now = shopNow();
    const weekdays = ['Thứ hai', 'Thứ ba', 'Thứ tư', 'Thứ năm', 'Thứ sáu', 'Thứ bảy', 'Chủ nhật'];
    return Scaffold(
      appBar: MainTabAppBar(
        user.isEmpty ? 'Hôm nay' : 'Chào ${user['name']}',
        actions: [IconButton(onPressed: load, icon: const Icon(Icons.refresh))],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: Text(
                '${weekdays[now.weekday - 1]}, ${now.day}/${now.month}/${now.year}',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
          ),
          Expanded(
            child: today == null && error.isEmpty
                ? const Center(child: CircularProgressIndicator())
                : today == null
                ? ErrorBox(error, onRetry: load)
                : RefreshIndicator(
                    onRefresh: load,
                    child: ListView(
                      physics: const AlwaysScrollableScrollPhysics(),
                      padding: const EdgeInsets.fromLTRB(12, 12, 12, 24),
                      children: [
                        shiftCard(),
                        const SizedBox(height: 8),
                        for (final c in asList(today!['cards'])) card(c),
                        if (asList(today!['cards']).isEmpty)
                          const Padding(
                            padding: EdgeInsets.all(24),
                            child: Text(
                              'Hôm nay chưa có việc nào cần chú ý.',
                              textAlign: TextAlign.center,
                            ),
                          ),
                      ],
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

// =========================================================================== Bếp
class KitchenPage extends StatefulWidget {
  final Odoo api;
  final RowData me;
  const KitchenPage({super.key, required this.api, required this.me});
  @override
  State<KitchenPage> createState() => _KitchenPageState();
}

class _KitchenPageState extends State<KitchenPage> {
  int part = 0;
  @override
  Widget build(BuildContext context) {
    final actions = asMap(widget.me['actions']);
    final parts = [
      ('Nồi nước lèo', actions['broth']),
      ('Nguyên liệu', actions['stock']),
      ('Định lượng', actions['bom']),
    ].where((p) => p.$2 is int).toList();
    return Scaffold(
      appBar: MainTabAppBar('Bếp'),
      body: Column(
        children: [
          if (parts.length > 1)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
              child: SegmentedButton<int>(
                showSelectedIcon: false,
                segments: [
                  for (int i = 0; i < parts.length; i++)
                    ButtonSegment(value: i, label: Text(parts[i].$1)),
                ],
                selected: {part},
                onSelectionChanged: (s) => setState(() => part = s.first),
              ),
            ),
          Expanded(
            child: parts.isEmpty
                ? const Center(child: Text('Chưa có quyền dùng mục bếp.'))
                : ActionView(
                    key: ValueKey(part),
                    api: widget.api,
                    actionId: parts[part].$2,
                    title: parts[part].$1,
                    embedded: true,
                  ),
          ),
        ],
      ),
    );
  }
}

// ============================================================================ Tôi
class MePage extends StatefulWidget {
  final Odoo api;
  final RowData me;
  final VoidCallback onLogout;
  const MePage({
    super.key,
    required this.api,
    required this.me,
    required this.onLogout,
  });
  @override
  State<MePage> createState() => _MePageState();
}

class _MePageState extends State<MePage> {
  late RowData me = widget.me;

  Future<void> refresh() async {
    try {
      final m = await widget.api.uiMap('me');
      if (mounted) setState(() => me = m);
    } catch (e) {
      if (mounted) toast(context, '$e');
    }
  }

  Future<void> changePassword() async {
    final changed = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _ChangePasswordDialog(api: widget.api),
    );
    if (!mounted || changed != true) return;
    toast(context, 'Đã đổi mật khẩu. Hãy đăng nhập lại bằng mật khẩu mới.');
    widget.onLogout();
  }

  @override
  Widget build(BuildContext context) {
    final user = asMap(me['user']);
    final emp = asMap(me['employee']);
    final roles = asMap(me['roles']);
    final slips = asList(me['payslips']);
    final roleNames = [
      if (roles['manager'] == true) 'Quản lý',
      if (roles['cashier'] == true) 'Thu ngân',
      if (roles['kitchen'] == true) 'Bếp',
    ];
    final name = '${user['name'] ?? ''}';
    return Scaffold(
      appBar: MainTabAppBar('Tôi'),
      body: RefreshIndicator(
        onRefresh: refresh,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 24),
          children: [
            Panel(
              child: Row(
                children: [
                  CircleAvatar(
                    radius: 28,
                    backgroundColor: colorFor(name),
                    child: Text(
                      name.isEmpty ? '?' : name.characters.first.toUpperCase(),
                      style: const TextStyle(color: Colors.white, fontSize: 24),
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(name, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                        if (emp.isNotEmpty)
                          Text(
                            [emp['job'], emp['department']]
                                .where((x) => '${x ?? ''}'.isNotEmpty)
                                .join(' · '),
                            style: const TextStyle(color: Colors.black54),
                          ),
                        Text(
                          roleNames.isEmpty ? 'Nhân viên' : roleNames.join(', '),
                          style: const TextStyle(color: odooPrimary, fontSize: 13),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            Panel(
              child: Row(
                children: [
                  const Icon(Icons.timer_outlined, color: odooPrimary),
                  const SizedBox(width: 12),
                  const Expanded(child: Text('Giờ làm tuần này')),
                  Text(
                    '${fmtNum(me['hours_week'] ?? 0)} giờ',
                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                  ),
                ],
              ),
            ),
            if (slips.isNotEmpty)
              Panel(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Phiếu lương', style: TextStyle(fontWeight: FontWeight.bold)),
                    for (final s in slips)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Row(
                          children: [
                            Expanded(child: Text('Tháng ${s['period']}')),
                            Text(
                              money(s['net'] ?? 0),
                              style: const TextStyle(color: odooPrimary, fontWeight: FontWeight.bold),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            Panel(
              padding: EdgeInsets.zero,
              child: Column(
                children: [
                  ListTile(
                    leading: const Icon(Icons.lock_outline),
                    title: const Text('Đổi mật khẩu'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: changePassword,
                  ),
                  ListTile(
                    leading: const Icon(Icons.dns_outlined),
                    title: const Text('Máy chủ'),
                    subtitle: Text(
                      '${widget.api.server.replace(userInfo: '').authority} · ${user['login'] ?? ''}',
                    ),
                  ),
                  ListTile(
                    leading: const Icon(Icons.logout, color: Colors.redAccent),
                    title: const Text('Đăng xuất', style: TextStyle(color: Colors.redAccent)),
                    onTap: () async {
                      if (await confirmBox(context, 'Đăng xuất?', null, 'Đăng xuất')) {
                        widget.onLogout();
                      }
                    },
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// Keep the controllers alive until Flutter removes the dialog and its fields.
class _ChangePasswordDialog extends StatefulWidget {
  const _ChangePasswordDialog({required this.api});

  final Odoo api;

  @override
  State<_ChangePasswordDialog> createState() => _ChangePasswordDialogState();
}

class _ChangePasswordDialogState extends State<_ChangePasswordDialog> {
  final current = TextEditingController();
  final fresh = TextEditingController();
  final repeated = TextEditingController();
  bool submitting = false;
  String error = '';

  @override
  void dispose() {
    current.dispose();
    fresh.dispose();
    repeated.dispose();
    super.dispose();
  }

  Future<void> submit() async {
    if (submitting) return;
    final newPassword = fresh.text.trim();
    if (current.text.isEmpty) {
      setState(() => error = 'Hãy nhập mật khẩu hiện tại.');
      return;
    }
    if (newPassword.length < 6 || newPassword != repeated.text.trim()) {
      setState(() {
        error = 'Mật khẩu mới phải từ 6 ký tự và nhập lại giống nhau.';
      });
      return;
    }

    FocusScope.of(context).unfocus();
    setState(() {
      submitting = true;
      error = '';
    });
    try {
      final changed = await widget.api.ui('change_password', {
        'old_password': current.text,
        'new_password': newPassword,
      });
      if (changed != true) throw 'Odoo chưa xác nhận đổi mật khẩu.';
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) {
        setState(() {
          error = '$e';
          submitting = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !submitting,
    child: AlertDialog(
      title: const Text('Đổi mật khẩu'),
      scrollable: true,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final (controller, label) in [
            (current, 'Mật khẩu hiện tại'),
            (fresh, 'Mật khẩu mới'),
            (repeated, 'Nhập lại mật khẩu mới'),
          ])
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: TextField(
                controller: controller,
                enabled: !submitting,
                obscureText: true,
                autocorrect: false,
                enableSuggestions: false,
                textInputAction: controller == repeated
                    ? TextInputAction.done
                    : TextInputAction.next,
                onSubmitted: controller == repeated ? (_) => submit() : null,
                decoration: InputDecoration(labelText: label, isDense: true),
              ),
            ),
          if (error.isNotEmpty)
            Semantics(
              liveRegion: true,
              child: Text(
                error,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: submitting ? null : () => Navigator.of(context).pop(),
          child: const Text('Hủy'),
        ),
        FilledButton(
          onPressed: submitting ? null : submit,
          child: Text(submitting ? 'Đang đổi…' : 'Đổi'),
        ),
      ],
    ),
  );
}
