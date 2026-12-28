import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../odoo.dart';
import '../prefs.dart';
import '../style.dart';
import '../ui/ios.dart';
import '../ui/motion.dart';
import '../app/studio.dart';
import 'app_catalog.dart';
import 'records.dart';
import 'ui_api.dart';

/// Màn hình 1 module: thanh dưới đổi thành các mục menu của module đó
/// (giống thanh menu trên web), mỗi mục có ngăn điều hướng riêng.
class ModulePage extends StatefulWidget {
  final Odoo api;
  final RowData app;
  const ModulePage({super.key, required this.api, required this.app});

  /// [from]: khung biểu tượng vừa bấm, module phóng ra từ đó và thu về đó khi đóng.
  static Future<void> open(BuildContext context, Odoo api, RowData app, {Rect? from}) =>
      Navigator.of(context, rootNavigator: true).push(
        ZoomPageRoute(
          from: from,
          icon: from == null ? null : AppIcon(app: app),
          builder: (_) => ModulePage(api: api, app: app),
        ),
      );

  @override
  State<ModulePage> createState() => _ModulePageState();
}

/// Báo khi ngăn của một mục mở sâu hoặc quay về, để biết lúc nào được vuốt thoát module.
class _DepthObserver extends NavigatorObserver {
  final VoidCallback changed;
  _DepthObserver(this.changed);
  @override
  void didPush(Route route, Route? previousRoute) => changed();
  @override
  void didPop(Route route, Route? previousRoute) => changed();
  @override
  void didRemove(Route route, Route? previousRoute) => changed();
}

class _ModulePageState extends State<ModulePage> {
  static const maxTabs = 5;
  int index = 0;
  late final List<RowData> sections = () {
    final children = asList(widget.app['children']);
    if (children.isEmpty) return [widget.app];
    final action = widget.app['action'];
    bool hasAction(RowData menu) =>
        menu['action'] == action || asList(menu['children']).any(hasAction);
    if (action is int && !children.any(hasAction)) {
      return [
        {...widget.app, 'name': 'Tổng quan', 'children': []},
        ...children,
      ];
    }
    return children;
  }();
  late final keys = [for (final _ in sections) GlobalKey<NavigatorState>()];
  final built = <int>{0};
  late final observers = [
    for (final _ in sections)
      _DepthObserver(() => WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() {});
      })),
  ];

  late final depths = [for (final _ in sections) DepthObserver()];

  /// Đang ở đầu mục: cho vuốt mép trái (iPhone) hoặc Back (Android) ra màn hình chính.
  bool get atRoot => !(keys[index].currentState?.canPop() ?? false);

  bool get overflow => sections.length > maxTabs;
  int get barIndex => overflow && index >= maxTabs - 1 ? maxTabs - 1 : index;

  void select(int i) {
    if (i == index) {
      // Bấm lại mục đang mở: quay về đầu mục.
      keys[i].currentState?.popUntil((r) => r.isFirst);
      return;
    }
    setState(() {
      index = i;
      built.add(i);
    });
  }

  Future<void> more() async {
    final picked = await showModalBottomSheet<int>(
      context: context,
      useSafeArea: true,
      builder: (c) => ListView(
        shrinkWrap: true,
        children: [
          for (int i = maxTabs - 1; i < sections.length; i++)
            ListTile(
              leading: Icon(menuIcon('${sections[i]['name']}')),
              title: Text('${sections[i]['name']}'),
              selected: i == index,
              onTap: () => Navigator.pop(c, i),
            ),
        ],
      ),
    );
    if (picked != null) select(picked);
  }

  Widget root(int i) {
    final s = sections[i];
    return Navigator(
      key: keys[i],
      observers: [observers[i], depths[i]],
      onGenerateRoute: (_) => MaterialPageRoute(
        builder: (context) => _SectionHome(
          api: widget.api,
          app: widget.app,
          section: s,
          single: sections.length == 1,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final destinations = [
      for (
        int i = 0;
        i < sections.length && i < (overflow ? maxTabs - 1 : maxTabs);
        i++
      )
        NavigationDestination(
          icon: Icon(menuIcon('${sections[i]['name']}')),
          selectedIcon: PopIn(child: Icon(menuIcon('${sections[i]['name']}'))),
          label: '${sections[i]['name']}',
        ),
      if (overflow)
        NavigationDestination(
          icon: const Icon(Icons.more_horiz),
          label: index >= maxTabs - 1 ? '${sections[index]['name']}' : 'Thêm',
        ),
    ];
    return PopScope(
      canPop: atRoot,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        final nav = keys[index].currentState;
        if (nav != null && nav.canPop()) {
          await nav.maybePop();
          return;
        }
        if (context.mounted) Navigator.of(context).pop();
      },
      child: Scaffold(
        body: FadeIndexedStack(
          index: index,
          children: [
            for (int i = 0; i < sections.length; i++)
              built.contains(i) ? root(i) : const SizedBox.shrink(),
          ],
        ),
        bottomNavigationBar: destinations.length < 2
            ? null
            : AppTabBar(NavigationBarTheme(
                data: _barTheme(context, destinations),
                child: NavigationBar(
                labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
                selectedIndex: barIndex,
                onDestinationSelected: (i) =>
                    overflow && i == maxTabs - 1 ? more() : select(i),
                destinations: destinations,
              ))),
      ),
    );
  }

  /// Tên mục dài (vd. "Báo cáo tổng quan") xuống hai dòng và thanh cao thêm, thay vì bị cắt.
  NavigationBarThemeData _barTheme(BuildContext context, List<NavigationDestination> tabs) {
    final base = NavigationBarTheme.of(context);
    final style = base.labelTextStyle?.resolve({WidgetState.selected});
    if (style == null) return base;
    final scaler = MediaQuery.textScalerOf(context);
    // NavigationBar tự chặn cỡ chữ nhãn ở 1.3 lần
    final capped = scaler.clamp(maxScaleFactor: 1.3);
    final width = MediaQuery.sizeOf(context).width / tabs.length;
    final wraps = tabs.any((t) {
      final painter = TextPainter(
        text: TextSpan(text: t.label, style: DefaultTextStyle.of(context).style.merge(style)),
        textDirection: TextDirection.ltr,
        textScaler: capped,
      )..layout();
      return painter.width > width;
    });
    if (!wraps) return base;
    return base.copyWith(
      height: 46 + capped.scale(30),
      labelTextStyle: WidgetStateProperty.resolveWith(
        (s) => base.labelTextStyle!.resolve(s)!.copyWith(
          fontSize: 11.5,
          height: 1.2,
          overflow: TextOverflow.clip,
        ),
      ),
    );
  }
}

/// Trang đầu của 1 mục: có hành động thì mở luôn, có menu con thì liệt kê.
class _SectionHome extends StatelessWidget {
  final Odoo api;
  final RowData app, section;
  final bool single;
  const _SectionHome({
    required this.api,
    required this.app,
    required this.section,
    required this.single,
  });

  @override
  Widget build(BuildContext context) {
    final children = asList(section['children']);
    final title = single ? '${app['name']}' : '${section['name']}';
    final appBar = AppBar(
      leading: IconButton(
        tooltip: 'Về màn hình chính',
        icon: const Icon(Icons.arrow_back_ios_new, size: 21),
        onPressed: () => Navigator.of(context, rootNavigator: true).pop(),
      ),
      titleSpacing: 0,
      title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
    );
    if (children.isEmpty &&
        section['action'] is int &&
        section['action_model'] != 'ir.actions.act_window') {
      // Bảng điều khiển đặc biệt: màn hình native tự vẽ thanh tiêu đề của nó.
      return ActionView(
        api: api,
        actionId: section['action'],
        title: title,
        leading: appBar.leading,
      );
    }
    if (children.isEmpty) {
      return Scaffold(
        appBar: appBar,
        body: section['action'] is int
            ? ActionView(
                api: api,
                actionId: section['action'],
                title: '${section['name']}',
                embedded: true,
              )
            : const Center(child: Text('Mục này chưa có nội dung.')),
      );
    }
    return Scaffold(
      appBar: appBar,
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
        children: _groups(context, section),
      ),
    );
  }

  /// Mục mở được thì gom chung một nhóm; mục có menu con thành nhóm riêng có tiêu đề.
  List<Widget> _groups(BuildContext context, RowData menu, {String? header}) {
    final rows = <Widget>[], groups = <Widget>[];
    void row(RowData m) => rows.add(
      GroupedRow(
        icon: menuIcon('${m['name']}'),
        title: '${m['name']}',
        onTap: m['action'] is int
            ? () => ActionView.open(context, api, actionId: m['action'], title: '${m['name']}')
            : null,
      ),
    );
    void flush() {
      if (rows.isEmpty) return;
      groups.add(GroupedSection(header: header, children: [...rows]));
      header = null;
      rows.clear();
    }

    if (menu['action'] is int) row(menu);
    for (final m in asList(menu['children'])) {
      if (asList(m['children']).isEmpty) {
        row(m);
      } else {
        flush();
        groups.addAll(_groups(context, m, header: '${m['name']}'));
      }
    }
    flush();
    return groups;
  }
}

/// Tab "Ứng dụng": lưới module đúng quyền tài khoản (lấy từ menu Odoo).
class AppsPage extends StatefulWidget {
  final Odoo api;
  const AppsPage({super.key, required this.api});
  @override
  State<AppsPage> createState() => _AppsPageState();
}

class _AppsPageState extends State<AppsPage> {
  late Future<List<RowData>> future = load();
  String query = '';
  late List<String> pins = Prefs.instance.pins(widget.api.accountKey);

  /// Nhấn giữ: ghim hoặc bỏ ghim. Lưu theo tài khoản trên máy này.
  Future<void> pinMenu(RowData app) async {
    final key = appKey(app), on = pins.contains(key);
    HapticFeedback.selectionClick();
    final ok = await showModalBottomSheet<bool>(
      context: context,
      builder: (sheet) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: AppIcon(app: app, size: 40),
              title: Text('${app['name']}', style: const TextStyle(fontWeight: FontWeight.w600)),
            ),
            ListTile(
              leading: Icon(on ? Icons.push_pin : Icons.push_pin_outlined, color: odooPrimary),
              title: Text(on ? 'Bỏ ghim' : 'Ghim lên đầu'),
              onTap: () => Navigator.pop(sheet, true),
            ),
          ],
        ),
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => pins = on ? ([...pins]..remove(key)) : [...pins, key]);
    Prefs.instance.setPins(widget.api.accountKey, pins);
  }

  void openApp(RowData app, GlobalKey icon) {
    // quay lại đây thì ô tìm không tự bật bàn phím
    FocusManager.instance.primaryFocus?.unfocus();
    if (app['native_studio'] == true) {
      Navigator.of(context).push(MaterialPageRoute(builder: (_) => StudioPage(api: widget.api)));
      return;
    }
    final at = icon.currentContext;
    ModulePage.open(context, widget.api, app, from: at == null ? null : globalRect(at));
  }

  /// Thanh đổi từ trong suốt sang mờ khi cuộn: giữ nguyên ô tìm và chữ đang gõ.
  final _search = GlobalKey();

  PageBar get searchBar => PageBar(
    max: SearchBarRow.height,
    builder: (_, _) => SearchBarRow(
      key: _search,
      hint: 'Tìm ứng dụng',
      onChanged: (v) => setState(() => query = v),
    ),
  );

  List<Widget> section(String? title, List<RowData> apps) => [
    if (apps.isNotEmpty) ...[
      if (title != null)
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 10, 20, 2),
            child: Semantics(
              header: true,
              child: Text(
                title,
                style: TextStyle(color: brandMuted, fontSize: 14, fontWeight: FontWeight.w600),
              ),
            ),
          ),
        ),
      SliverPadding(
        padding: const EdgeInsets.fromLTRB(8, 2, 8, 6),
        sliver: SliverGrid.builder(
          gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
            maxCrossAxisExtent: 110,
            // chữ to theo cài đặt máy thì ô cao thêm, không cắt chữ
            mainAxisExtent: 74 + MediaQuery.textScalerOf(context).scale(36),
          ),
          itemCount: apps.length,
          itemBuilder: (_, i) {
            final app = apps[i];
            final icon = GlobalObjectKey((this, title, appKey(app)));
            return PressScale(
              child: InkWell(
                borderRadius: BorderRadius.circular(16),
                onTap: () => openApp(app, icon),
                onLongPress: () => pinMenu(app),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(4, 6, 4, 2),
                  child: Column(
                    children: [
                      AppIcon(key: icon, app: app),
                      const SizedBox(height: 6),
                      Text(
                        '${app['name']}',
                        maxLines: 2,
                        textAlign: TextAlign.center,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 12.5, height: 1.25),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    ],
  ];

  Future<List<RowData>> load() async {
    final apps = asList(await widget.api.ui('menus'));
    widget.api.remember('menus', apps);
    final uid = widget.api.userContext['uid'];
    if (uid is int) {
      try {
        final allowed = await widget.api.rpc('dataset/call_kw', {
          'model': 'res.users',
          'method': 'has_group',
          'args': [
            [uid],
            'om_pen.group_customizer',
          ],
          'kwargs': const {},
        });
        if (allowed == true) {
          return [
            {'name': 'Studio', 'native_studio': true},
            ...apps,
          ];
        }
      } catch (_) {
        // Studio may be absent on other Odoo databases.
      }
    }
    return apps;
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<List<RowData>>(
      future: future,
      initialData: widget.api.seen('menus'),
      builder: (context, s) {
        if (s.hasError || !s.hasData) {
          return LargeTitlePage(
            title: 'Ứng dụng',
            bar: searchBar,
            slivers: [
              SliverFillRemaining(
                child: s.hasError
                    ? ErrorBox('${s.error}', onRetry: () => setState(() => future = load()))
                    : const SkeletonGrid(),
              ),
            ],
          );
        }
        final q = query.toLowerCase();
        final apps = s.requireData
            .where((a) => '${a['name']}'.toLowerCase().contains(q))
            .toList();
        final pinned = [
          for (final key in pins)
            ...s.requireData.where((a) => appKey(a) == key),
        ];
        return LargeTitlePage(
          title: 'Ứng dụng',
          bar: searchBar,
          onRefresh: () async {
            setState(() => future = load());
            await future;
          },
          slivers: [
              if (q.isNotEmpty)
                ...section(null, apps)
              else ...[
                if (pinned.isNotEmpty) ...section('Hay dùng', pinned),
                for (final g in AppGroup.values)
                  ...section(g.label, [
                    for (final a in apps)
                      if (appLook('${a['name']}').group == g) a,
                  ]),
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                    child: Text(
                      'Nhấn giữ một biểu tượng để ghim lên đầu.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: brandMuted, fontSize: 13),
                    ),
                  ),
                ),
              ],
              if (apps.isEmpty)
                const SliverToBoxAdapter(
                  child: Padding(
                    padding: EdgeInsets.all(32),
                    child: Text('Không tìm thấy ứng dụng.', textAlign: TextAlign.center),
                  ),
                ),
            ],
        );
      },
    );
}
