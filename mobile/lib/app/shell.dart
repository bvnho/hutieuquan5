import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollDirection;
import '../attendance.dart';
import '../generic/module.dart';
import '../generic/records.dart';
import '../generic/ui_api.dart';
import '../live.dart';
import '../odoo.dart';
import 'sell.dart';
import '../style.dart';
import '../prefs.dart';
import '../ui/appearance.dart';
import '../ui/ios.dart';
import '../ui/motion.dart';
import '../ui/notice.dart';
import '../work.dart' show shopNow, shopTime;
import 'discuss_call_dialog.dart';
import 'discuss.dart';
import 'discuss_calls.dart';
import 'push.dart';

/// Chọn chi nhánh để làm việc. Trả về null khi không đổi.
Future<int?> pickCompany(BuildContext context, Odoo api) async {
  final id = await showModalBottomSheet<int>(
    context: context,
    builder: (sheet) => SafeArea(
      child: ListView(
        shrinkWrap: true,
        children: [
          for (final c in api.companies)
            ListTile(
              leading: Icon(
                c['id'] == api.companyId ? Icons.radio_button_checked : Icons.radio_button_off,
                color: odooPrimary,
              ),
              title: Text('${c['name']}'),
              onTap: () => Navigator.pop(sheet, c['id'] as int),
            ),
        ],
      ),
    ),
  );
  return id == api.companyId ? null : id;
}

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
  bool compact = false; // thanh tab thu gọn khi cuộn xuống
  final built = <int>{0};
  late final DiscussCalls calls;
  DialogRoute<void>? callRoute;
  final _told = <String>{}; // tin đã báo

  @override
  void initState() {
    super.initState();
    calls = DiscussCalls.of(widget.api)..addListener(_showCall);
    if (widget.api.cookie != null) {
      calls.onMessage = _newMessage;
      calls.start();
      Push.listen(_onPush);
      Push.start(widget.api);
    }
    load();
  }

  void _onPush(PushEvent e) {
    if (!mounted) return;
    switch (e.action) {
      case 'open':
        _openChat(e.channel, e.title);
      case 'answer':
        calls.answerFromSystem(e.channel, e.title);
      case 'message':
        _newMessage(e.channel); // tin đầu tiên của cuộc trò chuyện vừa tạo chỉ đến bằng đường này
      case 'call':
        calls.checkNow();
      case 'system_ring':
        calls.systemRinging(e.channel);
      case 'system_done':
        calls.systemDone(e.channel);
      case 'hangup':
        calls.hangUpFromSystem(e.channel);
      case 'mute':
        calls.muteFromSystem(e.channel, e.muted);
    }
  }

  Future<RowData?> _channel(int id) async {
    try {
      return asList(await widget.api.ui('channels')).where((c) => c['id'] == id).firstOrNull;
    } catch (_) {
      return null;
    }
  }

  Future<void> _openChat(int id, String title, [RowData? known]) async {
    if (ChatPage.refresh(id)) return;
    final c = known ?? await _channel(id);
    if (!mounted || ChatPage.refresh(id)) return;
    await Navigator.of(context, rootNavigator: true).push(
      MaterialPageRoute<void>(
        builder: (_) => ChatPage(
          api: widget.api,
          channelId: id,
          title: '${c?['name'] ?? title}',
          direct: c?['type'] == 'chat',
        ),
      ),
    );
  }

  /// Tin mới khi app đang mở: đang xem đúng cuộc trò chuyện thì tải tin, ở màn hình khác thì báo phía trên.
  Future<void> _newMessage(int id) async {
    if (ChatPage.refresh(id)) return;
    final state = WidgetsBinding.instance.lifecycleState;
    if (state != null && state != AppLifecycleState.resumed) return;
    final c = await _channel(id);
    // kênh chung chỉ báo khi được nhắc tên, giống Odoo trên web
    if (!mounted || c == null || c['mine'] == true || c['muted'] == true || c['type'] == 'channel') return;
    if (c['unread'] == 0 || !_told.add('${c['last_id']}')) return; // cùng một tin đến bằng hai đường
    final name = '${c['name']}', author = '${c['last_author']}', text = '${c['last']}';
    final body = text.isEmpty ? 'Đã gửi tệp đính kèm' : text;
    showNotice(
      Navigator.of(context, rootNavigator: true).overlay!,
      title: name,
      body: c['type'] == 'chat' || author.isEmpty ? body : '$author: $body',
      onTap: () => _openChat(id, name, c),
    );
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
    if (widget.api.cookie != null) Push.pause();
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

  /// Đổi chi nhánh: dựng lại mọi tab để không còn dữ liệu của chi nhánh cũ.
  void changeCompany(int id) {
    widget.api.switchCompany(id);
    setState(() {
      me = null;
      built
        ..clear()
        ..add(tab);
    });
    load();
  }

  Future<void> chooseCompany() async {
    final id = await pickCompany(context, widget.api);
    if (mounted && id != null) changeCompany(id);
  }

  void openTab(int i) => setState(() {
    tab = i;
    built.add(i);
  });

  bool _onScroll(UserScrollNotification n) {
    if (n.metrics.axis != Axis.vertical || n.metrics.maxScrollExtent < 60) return false;
    final next = switch (n.direction) {
      ScrollDirection.reverse => true,
      ScrollDirection.forward => false,
      _ => compact,
    };
    if (next != compact) setState(() => compact = next);
    return false;
  }

  RowData get roles => asMap(me?['roles']);
  bool get sells => roles['cashier'] == true || roles['manager'] == true;
  bool get cooks => roles['kitchen'] == true;

  @override
  Widget build(BuildContext context) {
    if (me == null) {
      return Scaffold(
        body: error.isEmpty
            ? const SafeArea(child: SkeletonList())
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
          onOpenTab: openTab,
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
        () => MePage(
          api: widget.api,
          me: me!,
          onLogout: widget.onLogout,
          onCompany: changeCompany,
        ),
      ),
    ];
    final company = widget.api.companies
        .where((c) => c['id'] == widget.api.companyId)
        .firstOrNull;
    return Scaffold(
      extendBody: true, // nội dung trượt sau thanh tab mờ
      body: HomeBar(
        branch: '${company?['name'] ?? ''}',
        user: '${asMap(me!['user'])['name'] ?? ''}',
        onBranch: widget.api.companies.length > 1 ? chooseCompany : null,
        // đang ở tab Tôi thì không cần nút vào Tôi
        onProfile: tab == pages.length - 1 ? null : () => openTab(pages.length - 1),
        child: NotificationListener<UserScrollNotification>(
        onNotification: _onScroll,
        child: Builder(
        builder: (context) => FadeIndexedStack(
          index: tab,
          children: [
            for (int i = 0; i < pages.length; i++)
              if (!built.contains(i))
                const SizedBox.shrink()
              else if (pages[i].$1 == 'Bán hàng' || pages[i].$1 == 'Bếp')
                // có nút và thanh riêng ở đáy: nằm trên thanh tab, không nằm sau
                ColoredBox(
                  color: brandCanvas,
                  child: Padding(
                    padding: EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom),
                    child: MediaQuery.removePadding(
                      context: context,
                      removeBottom: true,
                      child: pages[i].$4(),
                    ),
                  ),
                )
              else
                pages[i].$4(),
          ],
        ),
      ))),
      bottomNavigationBar: FloatingTabBar(
        compact: compact,
        selected: tab,
        onSelected: (i) => setState(() {
          FocusManager.instance.primaryFocus?.unfocus();
          tab = i;
          compact = false;
          built.add(i);
        }),
        destinations: [
          for (final p in pages)
            NavigationDestination(
              icon: Icon(p.$2),
              selectedIcon: PopIn(child: Icon(p.$3)),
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
  late RowData? today = widget.api.seen('today');
  RowData? shift;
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
        widget.api.remember('today', today);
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
    return AnimatedContainer(
      duration: const Duration(milliseconds: 450),
      curve: Curves.easeOut,
      decoration: BoxDecoration(
        // trong ca: xanh chính; ngoài ca: xanh trầm hơn
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: inShift
              ? const [brandFill, Color(0xff0b3c9c)]
              : const [Color(0xff2b4a78), navyInk],
        ),
        borderRadius: BorderRadius.circular(20),
      ),
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 14),
      child: DefaultTextStyle.merge(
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
                const SizedBox(width: 12),
                FilledButton.icon(
                  style: FilledButton.styleFrom(
                    // nút trắng trên thẻ xanh để đủ tương phản
                    backgroundColor: Colors.white,
                    foregroundColor: inShift ? warnFill : brandFill,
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
                  style: TextStyle(color: brandMuted, fontSize: 13),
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
                    style: TextStyle(fontSize: 13, color: brandText),
                  ),
              ],
            ),
          ),
          Icon(Icons.chevron_right, color: controlBorder),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final me = asMap(today?['me']);
    final user = asMap(me['user']);
    final now = shopNow();
    // lời chào và màu nền phớt theo buổi, theo giờ của quán: (chữ, nền sáng, nền tối)
    final part = switch (now.hour) {
      >= 4 && < 11 => ('Buổi sáng tốt lành', 0xffd9ebff, 0xff1d3350),
      >= 11 && < 14 => ('Giờ trưa đông khách', 0xffe2f4fb, 0xff1a3a44),
      >= 14 && < 18 => ('Buổi chiều vui vẻ', 0xffe8e6fb, 0xff2b2c50),
      _ => ('Buổi tối ấm áp', 0xffd8dff2, 0xff1e2544),
    };
    const weekdays = ['Thứ hai', 'Thứ ba', 'Thứ tư', 'Thứ năm', 'Thứ sáu', 'Thứ bảy', 'Chủ nhật'];
    return LargeTitlePage(
      title: 'Hôm nay',
      subtitle:
          '${user.isEmpty ? part.$1 : 'Chào ${user['name']}'} · ${weekdays[now.weekday - 1]}, ${now.day}/${now.month}/${now.year}',
      glow: Color(darkMode ? part.$3 : part.$2),
      actions: [
        IconButton(tooltip: 'Tải lại', onPressed: load, icon: const Icon(Icons.refresh)),
      ],
      onRefresh: load,
      slivers: [
        if (today == null)
          SliverFillRemaining(
            child: error.isEmpty
                ? const SkeletonList(padding: EdgeInsets.symmetric(horizontal: 16))
                : ErrorBox(error, onRetry: load),
          )
        else
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            sliver: SliverList.list(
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
      ],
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
              child: SlidingSegments(
                labels: [for (final p in parts) p.$1],
                selected: part,
                onChanged: (i) => setState(() => part = i),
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
  final ValueChanged<int>? onCompany;
  const MePage({
    super.key,
    required this.api,
    required this.me,
    required this.onLogout,
    this.onCompany,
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

  Future<void> chooseCompany() async {
    final id = await pickCompany(context, widget.api);
    if (mounted && id != null) widget.onCompany?.call(id);
  }

  /// Giá trị ở cuối dòng, có mũi tên khi bấm được.
  Widget _value(String text, {Color? color, bool more = false}) => ConstrainedBox(
    constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * .45),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(
          child: Text(
            text,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.end,
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: color ?? brandText),
          ),
        ),
        if (more) Icon(Icons.chevron_right, color: controlBorder, size: 22),
      ],
    ),
  );

  static const _modes = {'system': 'Theo điện thoại', 'light': 'Sáng', 'dark': 'Tối'};

  Future<void> chooseAppearance() async {
    final mode = await showModalBottomSheet<String>(
      context: context,
      builder: (sheet) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            for (final (id, icon) in const [
              ('system', Icons.phone_iphone),
              ('light', Icons.light_mode_outlined),
              ('dark', Icons.dark_mode_outlined),
            ])
              ListTile(
                leading: Icon(icon, color: odooPrimary),
                title: Text(_modes[id]!),
                trailing: Prefs.instance.appearance == id
                    ? Icon(Icons.check, color: odooPrimary)
                    : null,
                onTap: () => Navigator.pop(sheet, id),
              ),
          ],
        ),
      ),
    );
    if (mode == null) return;
    AppRoot.choose(mode);
    if (mounted) setState(() {});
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
    final detail = [
      for (final x in [emp['job'], emp['department']])
        if (x is String && x.isNotEmpty) x,
      roleNames.isEmpty ? 'Nhân viên' : roleNames.join(', '),
    ].join(' · ');
    final branch =
        '${widget.api.companies.where((c) => c['id'] == widget.api.companyId).firstOrNull?['name'] ?? ''}';
    return LargeTitlePage(
      title: 'Tôi',
      bar: PageBar(
        max: ProfileBar.heightOf(context),
        min: MainTabAppBar.rowHeight,
        builder: (_, t) => ProfileBar(name: name, detail: detail, t: t),
      ),
      onRefresh: refresh,
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          sliver: SliverList.list(children: [
            GroupedSection(
              children: [
                if (branch.isNotEmpty)
                  GroupedRow(
                    icon: Icons.location_on_outlined,
                    title: 'Chi nhánh',
                    trailing: _value(
                      HomeBar.shorten(branch),
                      color: odooPrimary,
                      more: widget.api.companies.length > 1,
                    ),
                    onTap: widget.api.companies.length > 1 ? chooseCompany : null,
                  ),
                GroupedRow(
                  icon: Icons.timer_outlined,
                  title: 'Giờ làm tuần này',
                  trailing: _value('${fmtNum(me['hours_week'] ?? 0)} giờ'),
                ),
              ],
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
                              style: TextStyle(color: odooPrimary, fontWeight: FontWeight.bold),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            GroupedSection(
              children: [
                GroupedRow(
                  icon: Icons.contrast,
                  title: 'Giao diện',
                  subtitle: _modes[Prefs.instance.appearance],
                  onTap: chooseAppearance,
                ),
                GroupedRow(
                  icon: Icons.lock_outline,
                  title: 'Đổi mật khẩu',
                  onTap: changePassword,
                ),
                GroupedRow(
                  icon: Icons.dns_outlined,
                  title: 'Máy chủ',
                  subtitle:
                      '${widget.api.server.replace(userInfo: '').authority} · ${user['login'] ?? ''}',
                ),
              ],
            ),
            GroupedSection(
              children: [
                GroupedRow(
                  icon: Icons.logout,
                  title: 'Đăng xuất',
                  color: errorRed,
                  onTap: () async {
                    if (await confirmBox(context, 'Đăng xuất?', null, 'Đăng xuất', true)) {
                      widget.onLogout();
                    }
                  },
                ),
              ],
            ),
          ]),
        ),
      ],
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
