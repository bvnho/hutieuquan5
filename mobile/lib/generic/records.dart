import 'dart:async';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import '../odoo.dart';
import '../style.dart';
import '../work.dart';
import '../workspace.dart';
import '../app/bank_rec.dart';
import '../app/discuss.dart';
import '../app/kiosk.dart';
import 'report.dart';
import 'om_report.dart';
import '../app/barcode.dart';
import '../app/extras.dart';
import 'form.dart';
import 'ui_api.dart';

/// Mở một hành động Odoo (menu, nút, thẻ) thành màn hình Flutter.
class ActionView extends StatefulWidget {
  final Odoo api;
  final int? actionId;
  final RowData? action;
  final RowData context;
  final String title;
  final bool embedded;
  /// Nút góc trái (ví dụ "về màn hình chính" khi mở từ thanh dưới của module).
  final Widget? leading;
  const ActionView({
    super.key,
    required this.api,
    this.actionId,
    this.action,
    this.context = const {},
    this.title = '',
    this.embedded = false,
    this.leading,
  });

  static Future<T?> open<T>(
    BuildContext context,
    Odoo api, {
    int? actionId,
    RowData? action,
    String title = '',
  }) => Navigator.of(context).push<T>(
    MaterialPageRoute(
      builder: (_) =>
          ActionView(api: api, actionId: actionId, action: action, title: title),
    ),
  );

  @override
  State<ActionView> createState() => _ActionViewState();
}

class _ActionViewState extends State<ActionView> {
  late Future<RowData> future = load();

  Future<RowData> load() async {
    if (widget.action != null) return widget.action!;
    if (widget.actionId == null) return {'type': 'empty'};
    return widget.api.uiMap('action', {
      'action_id': widget.actionId,
      'context': widget.context,
    });
  }

  Widget frame(Widget body, [String? title]) => widget.embedded
      ? body
      : Scaffold(
          appBar: AppBar(leading: widget.leading, title: Text(title ?? widget.title)),
          body: body,
        );

  Widget? _back() => Navigator.of(context).canPop() ? const BackButton() : null;

  /// Màn hình web viết bằng JS -> màn hình native tương ứng trên app.
  Widget? native(RowData a, String title) {
    final leading = widget.leading ?? _back();
    if (a['type'] == 'native') {
      return switch ('${a['screen']}') {
        'discuss' => DiscussPage(api: widget.api, leading: leading, title: title),
        'dashboards' => DashboardsPage(api: widget.api, leading: leading, title: title),
        'bank_rec' => BankRecPage(api: widget.api, leading: leading, title: title),
        'open_items' => OpenItemsPage(api: widget.api, leading: leading, title: title),
        'kiosk' => KioskPage(api: widget.api, leading: leading),
        'om_report' => OmReportView(
          api: widget.api,
          model: '${asMap(a['params'])['model']}',
          variant: asMap(a['params'])['variant'],
          title: title,
          leading: leading,
        ),
        'barcode' => BarcodeApp(api: widget.api, leading: leading, title: title),
        'academy' => AcademyPage(api: widget.api, leading: leading, title: title),
        'event_desk' => EventDeskPage(
          api: widget.api,
          leading: leading,
          title: title,
          eventId: asMap(a['params'])['event_id'] is int ? asMap(a['params'])['event_id'] : null,
        ),
        _ => null,
      };
    }
    final params = asMap(a['params']);
    switch ('${a['tag']}') {
      case 'hutieu_operations.board':
        return WorkPage(
          api: widget.api,
          only: '${params['tab'] ?? 'ticket'}',
          title: title,
          leading: leading,
        );
      case 'hutieu_workspace.board':
        return WorkspacePage(api: widget.api, leading: leading);
    }
    return null;
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<RowData>(
    future: future,
    builder: (context, s) {
      if (s.hasError) {
        return frame(
          ErrorBox(
            '${s.error}',
            onRetry: () => setState(() => future = load()),
          ),
        );
      }
      if (!s.hasData) {
        return frame(const Center(child: CircularProgressIndicator()));
      }
      final a = s.requireData;
      final title = '${a['name'] ?? ''}'.isEmpty ? widget.title : a['name'];
      switch (a['type']) {
        case 'window':
          final views = [for (final v in a['views'] as List) '${v[1]}'];
          int? viewOf(String type) {
            for (final v in a['views'] as List) {
              if (v[1] == type && v[0] is int) return v[0];
            }
            return null;
          }

          // Chỉ có biểu đồ/pivot (báo cáo phân tích) -> báo cáo nhóm native.
          if (!views.any((v) => ['list', 'kanban', 'form', 'calendar'].contains(v)) &&
              views.any((v) => v == 'graph' || v == 'pivot')) {
            return ReportView(
              api: widget.api,
              action: a,
              title: '$title',
              embedded: widget.embedded,
              leading: widget.leading ?? _back(),
            );
          }
          final resId = a['res_id'] is int ? a['res_id'] as int : null;
          final formOnly =
              resId != null ||
              a['target'] == 'new' ||
              !(views.contains('list') ||
                  views.contains('kanban') ||
                  views.contains('graph') ||
                  views.contains('pivot') ||
                  views.contains('calendar'));
          if (formOnly) {
            return RecordForm(
              api: widget.api,
              model: a['model'],
              resId: resId,
              viewId: viewOf('form'),
              context: asMap(a['context']),
              title: title,
              embedded: widget.embedded,
              wizard: a['target'] == 'new',
            );
          }
          return RecordList(
            api: widget.api,
            action: a,
            title: title,
            embedded: widget.embedded,
            leading: widget.leading,
          );
        case 'url':
          return frame(
            _Notice(
              icon: Icons.link,
              text: 'Liên kết ngoài: ${a['url']}',
              action: 'Mở liên kết',
              onTap: () => launchUrl(Uri.parse('${a['url']}')),
            ),
            title,
          );
        case 'notify':
          return frame(
            _Notice(
              icon: a['level'] == 'danger' ? Icons.error_outline : Icons.check_circle_outline,
              text: '${a['message'] ?? ''}'.isEmpty ? '$title' : '${a['message']}',
            ),
            title,
          );
        case 'done':
          return frame(
            const _Notice(icon: Icons.check_circle, text: 'Đã thực hiện xong.'),
            title,
          );
        case 'native':
        case 'client':
          final page = native(a, '$title');
          if (page != null) return page;
          return frame(
            _Notice(
              icon: Icons.widgets_outlined,
              text: clientText('${a['tag']}', '$title'),
            ),
            title,
          );
        case 'report':
          return frame(
            const _Notice(
              icon: Icons.print_outlined,
              text: 'Đây là mẫu in. Mở bản ghi cần in để xem nội dung.',
            ),
            title,
          );
        case 'empty':
          return frame(
            const _Notice(icon: Icons.inbox_outlined, text: 'Mục này trống.'),
            title,
          );
        default:
          return frame(
            _Notice(
              icon: Icons.info_outline,
              text: 'Chức năng "$title" chưa hỗ trợ trên điện thoại.',
            ),
            title,
          );
      }
    },
  );
}

String clientText(String tag, String title) => switch (tag) {
  'pos.ui' => 'Bán hàng dùng tab "Bán hàng" ở màn hình chính của app.',
  'mail.action_discuss' ||
  'discuss' => 'Tin nhắn nội bộ chưa có trên app. Các mục khác của Thảo luận vẫn dùng được.',
  'reload' || 'soft_reload' => 'Đã cập nhật.',
  _ => 'Màn hình "$title" là bảng điều khiển đặc biệt, chưa có bản điện thoại.',
};

class _Notice extends StatelessWidget {
  final IconData icon;
  final String text;
  final String? action;
  final VoidCallback? onTap;
  const _Notice({
    required this.icon,
    required this.text,
    this.action,
    this.onTap,
  });
  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(28),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 44, color: odooPrimary),
          const SizedBox(height: 12),
          Text(text, textAlign: TextAlign.center),
          if (action != null)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: FilledButton(onPressed: onTap, child: Text(action!)),
            ),
        ],
      ),
    ),
  );
}

/// Danh sách bản ghi gọn: tìm kiếm, bộ lọc của Odoo, tải thêm, thêm mới.
class RecordList extends StatefulWidget {
  final Odoo api;
  final RowData action;
  final String title;
  final bool embedded;
  final Widget? leading;
  const RecordList({
    super.key,
    required this.api,
    required this.action,
    this.title = '',
    this.embedded = false,
    this.leading,
  });
  @override
  State<RecordList> createState() => _RecordListState();
}

class _RecordListState extends State<RecordList> {
  RowData? view;
  List<RowData> rows = [];
  int total = 0;
  bool loading = true;
  String error = '';
  Set<String> active = {};
  final search = TextEditingController();
  Timer? debounce;
  int request = 0;

  String get model => widget.action['model'];
  RowData get ctx => asMap(widget.action['context']);
  List<RowData> get columns => asList(view?['columns'])
      .where((c) => c['optional'] != 'hide')
      .toList();
  List<RowData> get filters => asList(view?['filters']);

  @override
  void initState() {
    super.initState();
    load(reset: true);
  }

  @override
  void dispose() {
    debounce?.cancel();
    search.dispose();
    super.dispose();
  }

  int? viewId(String type) {
    for (final v in widget.action['views'] as List) {
      if (v[1] == type && v[0] is int) return v[0];
    }
    return null;
  }

  Future<void> load({bool reset = false}) async {
    final my = ++request;
    setState(() {
      loading = true;
      error = '';
    });
    try {
      if (view == null) {
        view = await widget.api.uiMap('view', {
          'model': model,
          'view_type': viewId('list') != null ? 'list' : 'kanban',
          'view_id': viewId('list') ?? viewId('kanban') ?? false,
        });
        active = {
          for (final f in filters)
            if (ctx['search_default_${f['name']}'] != null &&
                ctx['search_default_${f['name']}'] != false &&
                ctx['search_default_${f['name']}'] != 0)
              '${f['name']}',
        };
      }
      final res = await widget.api.uiMap('list', {
        'model': model,
        'domain': widget.action['domain'] ?? [],
        'columns': [for (final c in columns) c['name']],
        'search': search.text.trim(),
        'offset': reset ? 0 : rows.length,
        'limit': 40,
        'filter_domains': [
          for (final f in filters)
            if (active.contains(f['name'])) f['domain'],
        ],
        'context': ctx,
      });
      if (!mounted || my != request) return;
      setState(() {
        rows = [if (!reset) ...rows, ...asList(res['rows'])];
        total = res['total'] ?? rows.length;
      });
    } catch (e) {
      if (mounted && my == request) setState(() => error = '$e');
    } finally {
      if (mounted && my == request) setState(() => loading = false);
    }
  }

  Future<void> open([RowData? row]) async {
    final changed = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => RecordForm(
          api: widget.api,
          model: model,
          resId: row?['id'],
          viewId: viewId('form'),
          context: ctx,
          title: row?['name'] ?? 'Tạo mới · ${widget.title}',
        ),
      ),
    );
    if (mounted && changed != false) load(reset: true);
  }

  Widget card(RowData row) {
    final values = asMap(row['values']);
    final cols = columns
        .where((c) => c['name'] != 'name' && c['name'] != 'display_name')
        .toList();
    RowData? trailing = cols
        .where((c) => c['type'] == 'monetary')
        .firstOrNull;
    trailing ??= cols
        .where((c) => c['name'] == 'state' || c['type'] == 'selection')
        .firstOrNull;
    final details = [
      for (final c in cols)
        if (c != trailing &&
            c['name'] != row['title_col'] &&
            !isEmptyValue(values[c['name']]))
          '${c['string']}: ${showValue(values[c['name']], c['type'])}',
    ].take(4).toList();
    final isState = trailing != null && trailing['type'] == 'selection';
    return Panel(
      onTap: () => open(row),
      padding: const EdgeInsets.fromLTRB(14, 11, 12, 11),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '${row['name']}',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              if (trailing != null && !isEmptyValue(values[trailing['name']]))
                isState
                    ? Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: odooPrimary.withValues(alpha: .1),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Text(
                          showValue(values[trailing['name']]),
                          style: const TextStyle(
                            color: odooPrimary,
                            fontSize: 12,
                          ),
                        ),
                      )
                    : Text(
                        showValue(values[trailing['name']]),
                        style: const TextStyle(
                          color: odooPrimary,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
            ],
          ),
          if (details.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                details.join('\n'),
                style: const TextStyle(color: Colors.black54, fontSize: 13),
              ),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final canCreate = view?['can_create'] == true;
    final body = Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
          child: TextField(
            controller: search,
            textInputAction: TextInputAction.search,
            onChanged: (_) {
              debounce?.cancel();
              debounce = Timer(
                const Duration(milliseconds: 400),
                () => load(reset: true),
              );
            },
            decoration: InputDecoration(
              isDense: true,
              prefixIcon: const Icon(Icons.search),
              hintText: 'Tìm trong ${widget.title.toLowerCase()}',
              suffixText: loading ? null : '$total',
            ),
          ),
        ),
        if (filters.isNotEmpty)
          SizedBox(
            height: 44,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              children: [
                for (final f in filters)
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: FilterChip(
                      label: Text('${f['string']}'),
                      selected: active.contains(f['name']),
                      visualDensity: VisualDensity.compact,
                      onSelected: (on) {
                        setState(
                          () => on
                              ? active.add(f['name'])
                              : active.remove(f['name']),
                        );
                        load(reset: true);
                      },
                    ),
                  ),
              ],
            ),
          ),
        if (loading && rows.isEmpty)
          const Expanded(child: Center(child: CircularProgressIndicator()))
        else if (error.isNotEmpty && rows.isEmpty)
          Expanded(
            child: ErrorBox(error, onRetry: () => load(reset: true)),
          )
        else
          Expanded(
            child: RefreshIndicator(
              onRefresh: () => load(reset: true),
              child: ListView.builder(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(12, 4, 12, 88),
                itemCount: rows.length + 1,
                itemBuilder: (_, i) {
                  if (i < rows.length) return card(rows[i]);
                  if (rows.isEmpty) {
                    return Padding(
                      padding: const EdgeInsets.all(32),
                      child: Text(
                        '${widget.action['help'] ?? ''}'.isNotEmpty
                            ? '${widget.action['help']}'
                            : 'Chưa có dữ liệu.',
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: Colors.black54),
                      ),
                    );
                  }
                  if (rows.length >= total) return const SizedBox.shrink();
                  return Padding(
                    padding: const EdgeInsets.all(8),
                    child: OutlinedButton(
                      onPressed: loading ? null : () => load(),
                      child: Text(
                        loading
                            ? 'Đang tải…'
                            : 'Xem thêm (${rows.length}/$total)',
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
      ],
    );
    return Scaffold(
      appBar: widget.embedded
          ? null
          : AppBar(leading: widget.leading, title: Text(widget.title)),
      body: body,
      floatingActionButton: canCreate
          ? FloatingActionButton(
              heroTag: null,
              backgroundColor: odooPrimary,
              foregroundColor: Colors.white,
              onPressed: () => open(),
              child: const Icon(Icons.add),
            )
          : null,
    );
  }
}
