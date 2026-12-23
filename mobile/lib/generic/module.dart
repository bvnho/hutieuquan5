import 'package:flutter/material.dart';
import '../odoo.dart';
import '../style.dart';
import '../app/studio.dart';
import 'records.dart';
import 'ui_api.dart';

/// Màn hình 1 module: thanh dưới đổi thành các mục menu của module đó
/// (giống thanh menu trên web), mỗi mục có ngăn điều hướng riêng.
class ModulePage extends StatefulWidget {
  final Odoo api;
  final RowData app;
  const ModulePage({super.key, required this.api, required this.app});

  static Future<void> open(BuildContext context, Odoo api, RowData app) =>
      Navigator.of(context, rootNavigator: true).push(
        MaterialPageRoute(
          builder: (_) => ModulePage(api: api, app: app),
        ),
      );

  @override
  State<ModulePage> createState() => _ModulePageState();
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
          label: '${sections[i]['name']}',
        ),
      if (overflow)
        NavigationDestination(
          icon: const Icon(Icons.more_horiz),
          label: index >= maxTabs - 1 ? '${sections[index]['name']}' : 'Thêm',
        ),
    ];
    return PopScope(
      canPop: false,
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
        body: IndexedStack(
          index: index,
          children: [
            for (int i = 0; i < sections.length; i++)
              built.contains(i) ? root(i) : const SizedBox.shrink(),
          ],
        ),
        bottomNavigationBar: destinations.length < 2
            ? null
            : NavigationBar(
                height: 64,
                labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
                selectedIndex: barIndex,
                onDestinationSelected: (i) =>
                    overflow && i == maxTabs - 1 ? more() : select(i),
                destinations: destinations,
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
        icon: const Icon(Icons.arrow_back),
        onPressed: () => Navigator.of(context, rootNavigator: true).pop(),
      ),
      titleSpacing: 0,
      title: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: const TextStyle(fontSize: 18)),
          if (!single)
            Text(
              '${app['name']}',
              style: const TextStyle(fontSize: 12, color: Colors.white70),
            ),
        ],
      ),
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
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 24),
        children: [
          if (section['action'] is int)
            ..._entries(context, {...section, 'children': []}, 0),
          for (final c in children) ..._entries(context, c, 0),
        ],
      ),
    );
  }

  List<Widget> _entries(BuildContext context, RowData m, int depth) {
    final children = asList(m['children']);
    if (children.isEmpty) {
      return [
        Panel(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          onTap: m['action'] is int
              ? () => ActionView.open(
                  context,
                  api,
                  actionId: m['action'],
                  title: '${m['name']}',
                )
              : null,
          child: Row(
            children: [
              Icon(menuIcon('${m['name']}'), color: odooPrimary, size: 22),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  '${m['name']}',
                  style: const TextStyle(fontSize: 15),
                ),
              ),
              const Icon(Icons.chevron_right, color: Colors.black38),
            ],
          ),
        ),
      ];
    }
    return [
      Padding(
        padding: const EdgeInsets.fromLTRB(4, 14, 4, 4),
        child: Text(
          '${m['name']}'.toUpperCase(),
          style: const TextStyle(
            color: Colors.black54,
            fontSize: 12,
            fontWeight: FontWeight.w700,
            letterSpacing: .4,
          ),
        ),
      ),
      if (m['action'] is int)
        ..._entries(context, {...m, 'children': []}, depth),
      for (final c in children) ..._entries(context, c, depth + 1),
    ];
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

  Future<List<RowData>> load() async {
    final apps = asList(await widget.api.ui('menus'));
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
  Widget build(BuildContext context) => Scaffold(
    appBar: MainTabAppBar('Ứng dụng'),
    body: FutureBuilder<List<RowData>>(
      future: future,
      builder: (context, s) {
        if (s.hasError) {
          return ErrorBox(
            '${s.error}',
            onRetry: () => setState(() => future = load()),
          );
        }
        if (!s.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        final q = query.toLowerCase();
        final apps = s.requireData
            .where((a) => '${a['name']}'.toLowerCase().contains(q))
            .toList();
        return RefreshIndicator(
          onRefresh: () async {
            setState(() => future = load());
            await future;
          },
          child: CustomScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: [
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
                sliver: SliverToBoxAdapter(
                  child: TextField(
                    onChanged: (v) => setState(() => query = v),
                    decoration: const InputDecoration(
                      isDense: true,
                      prefixIcon: Icon(Icons.search),
                      hintText: 'Tìm ứng dụng',
                    ),
                  ),
                ),
              ),
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(8, 4, 8, 24),
                sliver: SliverGrid.builder(
                  gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                    maxCrossAxisExtent: 110,
                    mainAxisExtent: 112,
                  ),
                  itemCount: apps.length,
                  itemBuilder: (_, i) => InkWell(
                    borderRadius: BorderRadius.circular(14),
                    onTap: () {
                      if (apps[i]['native_studio'] == true) {
                        Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => StudioPage(api: widget.api),
                          ),
                        );
                      } else {
                        ModulePage.open(context, widget.api, apps[i]);
                      }
                    },
                    child: Padding(
                      padding: const EdgeInsets.all(6),
                      child: Column(
                        children: [
                          AppIcon(app: apps[i]),
                          const SizedBox(height: 6),
                          Text(
                            '${apps[i]['name']}',
                            maxLines: 2,
                            textAlign: TextAlign.center,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 12.5),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    ),
  );
}
