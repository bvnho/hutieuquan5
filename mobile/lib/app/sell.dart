import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';
import '../generic/ui_api.dart';
import '../odoo.dart';
import '../drafts.dart';
import '../sale.dart';
import '../style.dart';
import '../ui/ios.dart';
import '../ui/motion.dart';
import 'receipt.dart';

/// Tab Bán hàng: POS native gọn cho điện thoại.
/// Gọi món (bàn, topping theo tô, ghi chú) · Đơn hôm nay · Ca (mở/đóng ca).
class SellPage extends StatefulWidget {
  final Odoo api;
  final PendingSale? storage;
  final DraftStore? draftStore;
  const SellPage({super.key, required this.api, this.storage, this.draftStore});
  @override
  State<SellPage> createState() => _SellPageState();
}

class CartLine {
  final RowData product;
  int qty;
  String note;
  final List<RowData> toppings; // {id,name,price,qty}
  CartLine(this.product, {this.qty = 1, this.note = '', List<RowData>? toppings})
    : toppings = toppings ?? [];
  int get unit =>
      (product['price'] as int) +
      toppings.fold<int>(0, (s, t) => s + (t['price'] as int) * (t['qty'] as int));
  int get total => unit * qty;
  RowData toJson() => {
    'id': product['id'],
    'qty': qty,
    'price': product['price'],
    'note': note,
    'toppings': [
      for (final t in toppings)
        {'id': t['id'], 'qty': t['qty'] * qty, 'price': t['price']},
    ],
  };
}

typedef _OrderKey = ({int sessionId, int? tableId});

class _OrderDraft {
  final lines = <CartLine>[];
  int guests = 1;
  String note = '';
  _OrderDraft();

  int get total => lines.fold(0, (sum, line) => sum + line.total);
  int get count => lines.fold(0, (sum, line) => sum + line.qty);

  RowData toJson(_OrderKey key) => {
    'session_id': key.sessionId,
    'table_id': key.tableId,
    'guests': guests,
    'note': note,
    'lines': [
      for (final l in lines)
        {
          'id': l.product['id'],
          'qty': l.qty,
          'note': l.note,
          'toppings': [
            for (final t in l.toppings) {'id': t['id'], 'qty': t['qty']},
          ],
        },
    ],
  };

  /// Dựng lại từ đơn đã lưu, lấy tên và giá hiện tại trong [menu]; món đã ngừng bán thì bỏ.
  _OrderDraft.restore(RowData saved, Map<int, RowData> menu) {
    guests = saved['guests'] is int ? saved['guests'] as int : 1;
    note = saved['note'] is String ? saved['note'] as String : '';
    for (final row in asList(saved['lines'])) {
      final product = menu[row['id']];
      if (product == null || row['qty'] is! int) continue;
      lines.add(
        CartLine(
          product,
          qty: row['qty'] as int,
          note: '${row['note'] ?? ''}',
          toppings: [
            for (final t in asList(row['toppings']))
              if (menu[t['id']] != null && t['qty'] is int) {...menu[t['id']]!, 'qty': t['qty']},
          ],
        ),
      );
    }
  }
}

class _SellPageState extends State<SellPage>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  final barKey = GlobalKey();

  // Giỏ hàng xem trước, dính theo ngón tay khi vuốt thanh đơn lên. Mở trang mới sẽ hủy cử chỉ đang giữ,
  // nên lúc kéo dùng lớp phủ; nhả tay mới mở trang thật, tiếp đúng vị trí và vận tốc.
  late final AnimationController peek;
  OverlayEntry? peekEntry;

  void _peekDepth() {
    if (!mounted || peekEntry == null) return;
    for (final o in Navigator.of(context).widget.observers.whereType<DepthObserver>()) {
      o.depth.value = peek.value;
    }
  }

  void _peekStart(_OrderKey key, _OrderDraft draft, String tableName) {
    peek.stop();
    if (peekEntry != null) return; // nắm lại lúc đang trả về
    peekEntry = OverlayEntry(
      builder: (_) => IgnorePointer(
        child: AnimatedBuilder(
          animation: peek,
          builder: (_, child) => SheetFrame(t: peek.value, child: child!),
          child: _cartPage(key, draft, tableName),
        ),
      ),
    );
    Overlay.of(context).insert(peekEntry!);
  }

  void _peekRemove() {
    peekEntry?.remove();
    peekEntry?.dispose();
    peekEntry = null;
  }

  void _peekEnd(double velocity, _OrderKey key, _OrderDraft draft, String tableName) {
    if (peekEntry == null) return;
    final v = -velocity / SheetFrame.travel(context);
    if (project(peek.value, v) > .3) {
      final at = peek.value;
      openCart(key, draft, tableName, at: at, velocity: v);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _peekRemove();
        peek.value = 0;
      });
    } else {
      peek
          .animateBackWith(SpringSimulation(calmSpring, peek.value, 0, v, snapToEnd: true))
          .whenComplete(_peekRemove);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _peekRemove();
    peek.dispose();
    super.dispose();
  }

  /// Chấm bay từ món xuống thanh đơn. Chỉ để nhìn, món đã được thêm trước đó.
  void _fly(Rect? from) {
    if (from == null || !mounted) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final bar = barKey.currentContext;
      final to = bar == null ? null : globalRect(bar);
      if (to != null) flyDot(context, from.center, to.centerLeft + const Offset(34, 0));
    });
  }

  late PendingSale storage;
  DraftStore? draftStore;
  bool restored = false; // đã nạp đơn dở từ máy; chưa nạp thì không ghi đè
  List<RowData> counters = [], floors = [];
  RowData? counter;
  String error = '';
  bool busy = false;
  int part = 0; // 0 gọi món, 1 đơn hôm nay, 2 ca
  String category = 'all', query = '';
  final drafts = <_OrderKey, _OrderDraft>{};
  int? tableId;
  _OrderKey? pendingOrder;

  static const categories = {
    'all': 'Tất cả',
    'dish': 'Hủ tiếu',
    'drink': 'Đồ uống',
    'topping': 'Món thêm',
  };

  List<RowData> get products => asList(counter?['products']);
  List<RowData> get toppings =>
      products.where((p) => p['category'] == 'topping').toList();

  @override
  void initState() {
    super.initState();
    peek = AnimationController(vsync: this)..addListener(_peekDepth);
    WidgetsBinding.instance.addObserver(this);
    load();
  }

  /// Rời app (chuyển app, khóa máy) là lúc máy có thể tắt app: lưu lại mọi thay đổi, kể cả trong giỏ.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) saveDrafts();
  }

  Future<void> saveDrafts() async {
    if (!restored) return;
    await draftStore?.write([
      for (final e in drafts.entries)
        if (e.value.lines.isNotEmpty) e.value.toJson(e.key),
    ]);
  }

  /// Nạp đơn dở của những ca còn mở. Ca đã đóng thì đơn dở của ca đó bỏ đi.
  Future<void> restoreDrafts() async {
    if (restored) return;
    final saved = await draftStore?.read() ?? const <RowData>[];
    for (final row in saved) {
      final own = counters
          .where((c) => c['id'] == row['session_id'] && c['state'] == 'opened')
          .firstOrNull;
      if (own == null || own['id'] is! int) continue;
      final table = row['table_id'];
      final draft = _OrderDraft.restore(row, {
        for (final p in asList(own['products'])) p['id'] as int: p,
      });
      if (draft.lines.isEmpty) continue;
      drafts[(sessionId: own['id'] as int, tableId: table is int ? table : null)] = draft;
    }
    restored = true;
  }

  /// Đơn đã thanh toán: bỏ khỏi đơn dở trên máy để không tính tiền lần nữa.
  Future<void> forgetDraft(_OrderKey? key) async {
    drafts.remove(key);
    if (restored) return saveDrafts();
    final saved = await draftStore?.read();
    if (saved == null || key == null) return;
    await draftStore?.write([
      for (final row in saved)
        if (row['session_id'] != key.sessionId || row['table_id'] != key.tableId) row,
    ]);
  }

  Future<void> run(Future<void> Function() task) async {
    if (busy) return;
    setState(() {
      busy = true;
      error = '';
    });
    try {
      await task();
    } catch (e) {
      error = '$e';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> load() => run(() async {
    storage = widget.storage ?? await PendingSale.forUser(widget.api);
    draftStore ??= widget.draftStore ?? await DraftStore.forUser(widget.api);
    final pending = await storage.read();
    if (pending != null) await reconcile(pending);
    counters = asList(await widget.api.pos('counters'));
    final keep = counter == null ? null : counterKey(counter!);
    selectCounter(
      counters.where((c) => counterKey(c) == keep).firstOrNull ??
          (counters.length == 1 ? counters.first : null),
    );
    await restoreDrafts();
    await loadTables();
  });

  /// Quầy chưa có ca thì `id` (mã ca) là false, nên nhận quầy theo mã cấu hình quầy.
  static Object? counterKey(RowData c) => c['config_id'] ?? c['id'];

  void selectCounter(RowData? next) {
    if (counter?['id'] != next?['id']) {
      tableId = null;
      floors = [];
    }
    counter = next;
  }

  Future<void> loadTables() async {
    final sessionId = counter?['id'];
    if (counter?['state'] == 'opened' && counter?['error'] == null) {
      try {
        final result = asList(
          await widget.api.pos('tables', {'session_id': sessionId}),
        );
        if (counter?['id'] != sessionId) return;
        floors = result;
        final selectedTableExists = floors.any(
          (floor) => asList(floor['tables']).any((table) => table['id'] == tableId),
        );
        if (tableId != null && !selectedTableExists) {
          tableId = null;
        }
      } catch (_) {}
    }
  }

  /// Đơn đã gửi nhưng chưa nhận kết quả (mất mạng): gửi lại đúng mã để Odoo không tạo trùng.
  Future<void> reconcile(RowData pending) async {
    final checkout = pending['kind'] == 'checkout';
    final payload = checkout ? asMap(pending['payload']) : pending;
    final sessionId = payload['session_id'];
    final savedTableId = payload['table_id'];
    pendingOrder = checkout && sessionId is int
        ? (sessionId: sessionId, tableId: savedTableId is int ? savedTableId : null)
        : null;
    try {
      await widget.api.pos(checkout ? 'checkout' : 'pay', payload);
      await forgetDraft(pendingOrder);
      await storage.clear();
      pendingOrder = null;
    } on SaleRejected {
      await storage.clear();
      pendingOrder = null;
      rethrow;
    }
  }

  // ------------------------------------------------------------- gọi món
  Future<void> pickDish(_OrderDraft draft, RowData product, Rect? from) async {
    final cart = draft.lines;
    if (product['category'] != 'dish' || toppings.isEmpty) {
      setState(() {
        final same = cart
            .where((l) => l.product['id'] == product['id'] && l.toppings.isEmpty && l.note.isEmpty)
            .firstOrNull;
        if (same != null) {
          same.qty++;
        } else {
          cart.add(CartLine(product));
        }
      });
      saveDrafts();
      _fly(from);
      return;
    }
    final line = await showModalBottomSheet<CartLine>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _DishSheet(product: product, toppings: toppings),
    );
    if (mounted && line != null) {
      setState(() => cart.add(line));
      saveDrafts();
      _fly(from);
    }
  }

  Widget orderTab() {
    final q = query.toLowerCase();
    final shown = products
        .where((p) => category == 'all' || p['category'] == category)
        .where((p) => '${p['name']}'.toLowerCase().contains(q))
        .toList();
    final tables = [for (final f in floors) ...asList(f['tables'])];
    final key = (sessionId: counter!['id'] as int, tableId: tableId);
    final draft = drafts.putIfAbsent(key, _OrderDraft.new);
    final cart = draft.lines;
    final awaitingPayment = key == pendingOrder;
    final table = tables.where((table) => table['id'] == tableId).firstOrNull;
    final tableName = tableId == null ? 'Mang về' : '${table?['name'] ?? 'Bàn'}';
    return Column(
      children: [
        SizedBox(
          height: 48,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
            children: [
              ChoiceChip(
                showCheckmark: false,
                avatar: const Icon(Icons.takeout_dining_outlined, size: 18),
                label: const Text('Mang về'),
                selected: tableId == null,
                onSelected: (_) => setState(() => tableId = null),
              ),
              for (final t in tables)
                Padding(
                  padding: const EdgeInsets.only(left: 6),
                  child: ChoiceChip(
                    showCheckmark: false,
                    avatar: const Icon(Icons.table_restaurant_outlined, size: 18),
                    label: Text('${t['name']}'),
                    selected: tableId == t['id'],
                    onSelected: (_) => setState(() => tableId = t['id'] as int),
                  ),
                ),
              if (tableId != null) ...[
                const SizedBox(width: 10),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  onPressed: !awaitingPayment && draft.guests > 1
                      ? () => setState(() => draft.guests--)
                      : null,
                  icon: const Icon(Icons.remove_circle_outline),
                ),
                Center(child: Text('${draft.guests} khách')),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  onPressed: !awaitingPayment && draft.guests < 99
                      ? () => setState(() => draft.guests++)
                      : null,
                  icon: const Icon(Icons.add_circle_outline),
                ),
              ],
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
          child: TextField(
            onChanged: (v) => setState(() => query = v),
            decoration: const InputDecoration(
              isDense: true,
              prefixIcon: Icon(Icons.search),
              hintText: 'Tìm món',
            ),
          ),
        ),
        SizedBox(
          height: 46,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(12, 6, 12, 0),
            children: [
              for (final e in categories.entries)
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: FilterChip(
                    label: Text(e.value),
                    selected: category == e.key,
                    visualDensity: VisualDensity.compact,
                    onSelected: (_) => setState(() => category = e.key),
                  ),
                ),
            ],
          ),
        ),
        Expanded(
          child: GridView.builder(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
            gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
              maxCrossAxisExtent: 200,
              mainAxisExtent: 92,
              crossAxisSpacing: 8,
              mainAxisSpacing: 8,
            ),
            itemCount: shown.length,
            itemBuilder: (_, i) {
              final p = shown[i];
              final inCart = cart
                  .where((l) => l.product['id'] == p['id'])
                  .fold<int>(0, (s, l) => s + l.qty);
              return Builder(builder: (tile) => PressScale(enabled: !awaitingPayment, child: Material(
                color: brandSurface,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                  side: BorderSide(
                    color: inCart > 0 ? odooPrimary : brandBorder,
                    width: inCart > 0 ? 1.6 : 1,
                  ),
                ),
                child: InkWell(
                  borderRadius: BorderRadius.circular(14),
                  onTap: awaitingPayment ? null : () => pickDish(draft, p, globalRect(tile)),
                  child: Padding(
                    padding: const EdgeInsets.all(10),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Text(
                            '${p['name']}',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                        ),
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                money(p['price']),
                                style: TextStyle(color: odooPrimary),
                              ),
                            ),
                            if (inCart > 0)
                              Bump(
                                trigger: inCart,
                                amount: .12,
                                child: CircleAvatar(
                                  radius: 12,
                                  backgroundColor: brandFill,
                                  child: Text(
                                    '$inCart',
                                    style: const TextStyle(color: Colors.white, fontSize: 12),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              )));
            },
          ),
        ),
        if (cart.isNotEmpty || awaitingPayment)
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
              child: GestureDetector(
                key: barKey,
                onVerticalDragStart: busy || awaitingPayment || still(context)
                    ? null
                    : (_) => _peekStart(key, draft, tableName),
                onVerticalDragUpdate: (d) {
                  if (peekEntry != null) {
                    peek.value -= d.primaryDelta! / SheetFrame.travel(context);
                  }
                },
                onVerticalDragEnd: (d) => _peekEnd(d.primaryVelocity ?? 0, key, draft, tableName),
                onVerticalDragCancel: () => _peekEnd(0, key, draft, tableName),
                child: FadeIn(child: Bump(trigger: draft.count, child: FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: brandFill,
                  minimumSize: const Size.fromHeight(54),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                ),
                onPressed: busy
                    ? null
                    : awaitingPayment
                    ? load
                    : () => openCart(key, draft, tableName),
                child: Row(
                  children: [
                    CircleAvatar(
                      radius: 14,
                      backgroundColor: Colors.white,
                      child: Text('${draft.count}', style: const TextStyle(color: brandFill)),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(awaitingPayment ? 'Đối soát thanh toán' : 'Xem đơn & thanh toán'),
                    ),
                    RollingNumber(
                      draft.total,
                      format: money,
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(width: 6),
                    const Icon(Icons.keyboard_arrow_up, size: 20),
                  ],
                ),
              )))),
            ),
          ),
      ],
    );
  }

  Widget _cartPage(_OrderKey key, _OrderDraft draft, String tableName) => _CartPage(
    api: widget.api,
    storage: storage,
    counter: counter!,
    draft: draft,
    tableId: key.tableId,
    tableName: tableName,
    onPendingChanged: (pending) {
      if (mounted) setState(() => pendingOrder = pending ? key : null);
    },
    onPaid: () => forgetDraft(key),
  );

  Future<void> openCart(
    _OrderKey key,
    _OrderDraft draft,
    String tableName, {
    double at = 0,
    double velocity = 0,
  }) async {
    final page = _cartPage(key, draft, tableName);
    final paid = await Navigator.of(context).push<RowData>(
      SheetPageRoute(startValue: at, startVelocity: velocity, builder: (_) => page),
    );
    if (!mounted) return;
    setState(() {
      if (paid != null) drafts.remove(key);
    });
    saveDrafts();
    if (paid != null) await showReceipt(paid, fresh: true);
  }

  Future<void> showReceipt(RowData r, {bool fresh = false}) => showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (c) => DefaultTextStyle.merge(
      style: const TextStyle(
        fontFamily: 'ReceiptRoboto',
        height: 1.35,
        fontFeatures: [FontFeature.tabularFigures()],
      ),
      child: ReceiptSheet(receipt: r, fresh: fresh),
    ),
  );

  // ------------------------------------------------------------- đơn hôm nay
  Widget ordersTab() => _OrdersList(
    key: ValueKey(counter?['id']),
    api: widget.api,
    sessionId: counter?['id'],
    onOpen: showReceipt,
  );

  // ------------------------------------------------------------- ca
  Widget shiftTab() => _ShiftPanel(
    key: ValueKey('${counter?['config_id']}-${counter?['id']}-${counter?['state']}'),
    api: widget.api,
    counter: counter!,
    onChanged: load,
  );

  @override
  Widget build(BuildContext context) {
    final c = counter;
    Widget body;
    if (c == null && busy) {
      body = const SkeletonList();
    } else if (c == null) {
      body = counters.isEmpty
          ? ErrorBox(
              error.isNotEmpty ? error : 'Chi nhánh này chưa có quầy bán hàng. Quản lý tạo quầy trong mục Điểm bán hàng.',
              onRetry: load,
            )
          : ListView(
              padding: const EdgeInsets.all(12),
              children: [
                const Padding(
                  padding: EdgeInsets.all(8),
                  child: Text('Chọn quầy', style: TextStyle(fontWeight: FontWeight.bold)),
                ),
                for (final x in counters)
                  Panel(
                    onTap: () => setState(() {
                      selectCounter(x);
                      loadTables().then((_) => mounted ? setState(() {}) : null);
                    }),
                    child: Row(
                      children: [
                        Expanded(child: Text('${x['name']}')),
                        Text(
                          x['state'] == 'opened' ? 'Đang mở ca' : 'Chưa mở ca',
                          style: TextStyle(color: brandMuted, fontSize: 13),
                        ),
                      ],
                    ),
                  ),
              ],
            );
    } else if (c['state'] != 'opened' || c['error'] != null) {
      body = c['error'] != null
          ? ErrorBox('${c['error']}', onRetry: load)
          : shiftTab();
    } else {
      body = IndexedStack(
        index: part,
        children: [
          orderTab(),
          part == 1 ? ordersTab() : const SizedBox(),
          part == 2 ? shiftTab() : const SizedBox(),
        ],
      );
    }
    return Scaffold(
      appBar: MainTabAppBar(
        'Bán hàng',
        actions: [
          if (counters.length > 1)
            IconButton(
              tooltip: 'Đổi quầy',
              onPressed: () => setState(() => selectCounter(null)),
              icon: const Icon(Icons.storefront_outlined),
            ),
          IconButton(
            tooltip: 'Tải lại',
            onPressed: busy ? null : load,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: Column(
        children: [
          if (c != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 0),
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: Text(
                  '${c['name']} · ${c['state'] == 'opened' ? 'đang mở ca' : 'chưa mở ca'}',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
            ),
          if (c != null && c['state'] == 'opened' && c['error'] == null)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 6, 12, 0),
              child: SlidingSegments(
                labels: const ['Gọi món', 'Đơn hôm nay', 'Ca'],
                selected: part,
                onChanged: (i) => setState(() => part = i),
              ),
            ),
          if (error.isNotEmpty && c != null)
            MaterialBanner(
              content: Text(error),
              actions: [TextButton(onPressed: () => setState(() => error = ''), child: const Text('Đóng'))],
            ),
          Expanded(child: body),
        ],
      ),
    );
  }
}

// ============================================================ chọn món + topping
class _DishSheet extends StatefulWidget {
  final RowData product;
  final List<RowData> toppings;
  const _DishSheet({required this.product, required this.toppings});
  @override
  State<_DishSheet> createState() => _DishSheetState();
}

class _DishSheetState extends State<_DishSheet> {
  int qty = 1;
  final picked = <int, int>{};
  final note = TextEditingController();
  static const quickNotes = ['Ít hành', 'Không giá', 'Không hành', 'Nhiều ớt', 'Khô', 'Nước riêng'];

  @override
  void dispose() {
    note.dispose();
    super.dispose();
  }

  int get unit =>
      (widget.product['price'] as int) +
      widget.toppings.fold<int>(0, (s, t) => s + (t['price'] as int) * (picked[t['id']] ?? 0));

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
    child: SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(16, 0, 16, 12 + MediaQuery.paddingOf(context).bottom),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${widget.product['name']}',
            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
          ),
          Text(money(widget.product['price']), style: TextStyle(color: odooPrimary)),
          const SizedBox(height: 12),
          const Text('Topping', style: TextStyle(fontWeight: FontWeight.w600)),
          for (final t in widget.toppings)
            Row(
              children: [
                Expanded(child: Text('${t['name']}  ·  +${money(t['price'])}')),
                IconButton(
                  onPressed: (picked[t['id']] ?? 0) > 0
                      ? () => setState(() => picked[t['id']] = picked[t['id']]! - 1)
                      : null,
                  icon: const Icon(Icons.remove_circle_outline),
                ),
                Text('${picked[t['id']] ?? 0}'),
                IconButton(
                  onPressed: () => setState(() => picked[t['id']] = (picked[t['id']] ?? 0) + 1),
                  icon: Icon(Icons.add_circle_outline, color: odooPrimary),
                ),
              ],
            ),
          const SizedBox(height: 8),
          const Text('Ghi chú cho bếp', style: TextStyle(fontWeight: FontWeight.w600)),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 4,
            children: [
              for (final n in quickNotes)
                ActionChip(
                  visualDensity: VisualDensity.compact,
                  label: Text(n),
                  onPressed: () => setState(() {
                    note.text = note.text.isEmpty ? n : '${note.text}, $n';
                  }),
                ),
            ],
          ),
          const SizedBox(height: 8),
          TextField(
            controller: note,
            maxLength: 120,
            decoration: const InputDecoration(isDense: true, hintText: 'Ví dụ: ít hành, không giá'),
          ),
          Row(
            children: [
              IconButton.filledTonal(
                onPressed: qty > 1 ? () => setState(() => qty--) : null,
                icon: const Icon(Icons.remove),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14),
                child: Text('$qty', style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
              ),
              IconButton.filledTonal(
                onPressed: qty < 99 ? () => setState(() => qty++) : null,
                icon: const Icon(Icons.add),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: brandFill,
                    minimumSize: const Size.fromHeight(50),
                  ),
                  onPressed: () => Navigator.pop(
                    context,
                    CartLine(
                      widget.product,
                      qty: qty,
                      note: note.text.trim(),
                      toppings: [
                        for (final t in widget.toppings)
                          if ((picked[t['id']] ?? 0) > 0) {...t, 'qty': picked[t['id']]},
                      ],
                    ),
                  ),
                  child: RollingNumber(unit * qty, format: (v) => 'Thêm · ${money(v)}'),
                ),
              ),
            ],
          ),
        ],
      ),
    ),
  );
}

// ============================================================ giỏ hàng + thanh toán
class _CartPage extends StatefulWidget {
  final Odoo api;
  final PendingSale storage;
  final RowData counter;
  final _OrderDraft draft;
  final int? tableId;
  final String tableName;
  final ValueChanged<bool> onPendingChanged;
  final Future<void> Function() onPaid;
  const _CartPage({
    required this.api,
    required this.storage,
    required this.counter,
    required this.draft,
    required this.tableId,
    required this.tableName,
    required this.onPendingChanged,
    required this.onPaid,
  });
  @override
  State<_CartPage> createState() => _CartPageState();
}

class _CartPageState extends State<_CartPage> {
  RowData? method;
  final cash = TextEditingController();
  late final note = TextEditingController(text: widget.draft.note);
  bool busy = false;
  bool awaitingRecovery = false;
  String error = '';

  List<CartLine> get cart => widget.draft.lines;
  int get total => widget.draft.total;
  bool get locked => busy || awaitingRecovery;
  List<RowData> get methods => asList(widget.counter['methods']);
  int get received => method?['cash'] == true ? int.tryParse(cash.text) ?? 0 : total;

  @override
  void initState() {
    super.initState();
    method = methods.where((m) => m['cash'] == true).firstOrNull ?? methods.firstOrNull;
  }

  @override
  void dispose() {
    cash.dispose();
    note.dispose();
    super.dispose();
  }

  // Kênh thông báo riêng của giỏ, không hiện sang trang bán hàng phía sau.
  final messengerKey = GlobalKey<ScaffoldMessengerState>();
  ScaffoldFeatureController<SnackBar, SnackBarClosedReason>? undoBar;

  /// Xóa món, có nút hoàn tác đưa về đúng chỗ cũ.
  void removeLine(CartLine line) {
    final at = cart.indexOf(line);
    if (at < 0) return;
    setState(() => cart.removeAt(at));
    final messenger = messengerKey.currentState!..hideCurrentSnackBar();
    final bar = messenger.showSnackBar(
      SnackBar(
        content: Text('Đã xóa ${line.product['name']}'),
        duration: const Duration(seconds: 4),
        persist: false,
        action: SnackBarAction(
          label: 'Hoàn tác',
          textColor: const Color(0xff9cc8ff),
          onPressed: () {
            if (!mounted || locked) return;
            setState(() => cart.insert(at.clamp(0, cart.length), line));
          },
        ),
      ),
    );
    undoBar = bar;
    bar.closed.whenComplete(() {
      if (identical(undoBar, bar)) undoBar = null;
    });
  }

  /// Phần đầu giỏ: có tay nắm, kéo xuống để đóng.
  Widget _header(String title) {
    final bar = Column(
      children: [
        Container(
          width: 38,
          height: 5,
          margin: const EdgeInsets.only(top: 8),
          decoration: BoxDecoration(
            color: const Color(0xffb6c2d2),
            borderRadius: BorderRadius.circular(3),
          ),
        ),
        Expanded(
          child: AppBar(
            primary: false,
            automaticallyImplyLeading: false,
            leading: ActionIconTheme(
              data: ActionIconThemeData(
                backButtonIconBuilder: (_) => const Icon(Icons.keyboard_arrow_down, size: 30),
              ),
              child: const BackButton(),
            ),
            title: Text(title),
          ),
        ),
      ],
    );
    final route = ModalRoute.of(context);
    return ColoredBox(
      color: brandCanvas,
      child: route is SheetPageRoute
          ? DragToClose(route: route, axis: Axis.vertical, child: bar)
          : bar,
    );
  }

  Future<void> pay() async {
    if (locked || cart.isEmpty || method == null) return;
    undoBar?.close();
    if (received < total) {
      setState(() => error = 'Khách đưa chưa đủ tiền.');
      return;
    }
    setState(() {
      busy = true;
      error = '';
    });
    final payload = {
      'session_id': widget.counter['id'],
      'token': saleId(),
      'lines': [for (final l in cart) l.toJson()],
      'method_id': method!['id'],
      'received': received,
      'table_id': widget.tableId ?? false,
      'guests': widget.draft.guests,
      'note': note.text.trim(),
    };
    try {
      await widget.storage.save({'kind': 'checkout', 'payload': payload});
      awaitingRecovery = true;
      widget.onPendingChanged(true);
      final r = asMap(await widget.api.pos('checkout', payload));
      await widget.onPaid();
      await widget.storage.clear();
      widget.onPendingChanged(false);
      if (mounted) Navigator.of(context).pop(r);
    } on SaleRejected catch (e) {
      await widget.storage.clear();
      awaitingRecovery = false;
      widget.onPendingChanged(false);
      if (mounted) setState(() => error = e.message);
    } catch (e) {
      // Mất mạng: giữ đơn đã lưu, lần mở sau app gửi lại đúng mã để đối soát.
      if (mounted) {
        setState(() {
          error = awaitingRecovery
              ? '$e\nĐơn đã lưu. Quay lại bàn này và bấm Đối soát thanh toán.'
              : '$e';
        });
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isCash = method?['cash'] == true;
    final change = received - total;
    final quick = <int>{total, ((total + 49999) ~/ 50000) * 50000, ((total + 99999) ~/ 100000) * 100000, 200000, 500000}
        .where((v) => v >= total)
        .toList()
      ..sort();
    final guestsLabel = widget.tableId != null ? ' · ${widget.draft.guests} khách' : '';
    final page = Scaffold(
      appBar: PreferredSize(
        preferredSize: const Size.fromHeight(64),
        child: _header('Đơn · ${widget.tableName}$guestsLabel'),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 16),
        children: [
          for (final l in List.of(cart))
            Dismissible(
              key: ObjectKey(l),
              direction: locked ? DismissDirection.none : DismissDirection.endToStart,
              background: Container(
                alignment: Alignment.centerRight,
                margin: const EdgeInsets.symmetric(vertical: 5),
                padding: const EdgeInsets.only(right: 20),
                decoration: BoxDecoration(
                  color: errorFill,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.delete_outline, color: Colors.white),
                    SizedBox(width: 6),
                    Text('Xóa', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w600)),
                  ],
                ),
              ),
              onDismissed: (_) => removeLine(l),
              child: Panel(
              padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('${l.product['name']}', style: const TextStyle(fontWeight: FontWeight.w600)),
                        for (final t in l.toppings)
                          Text('+ ${t['qty']} ${t['name']}', style: TextStyle(fontSize: 13, color: brandMuted)),
                        if (l.note.isNotEmpty)
                          Text('“${l.note}”', style: TextStyle(fontSize: 13, fontStyle: FontStyle.italic, color: warnOrange)),
                        Text(money(l.total), style: TextStyle(color: odooPrimary)),
                      ],
                    ),
                  ),
                  IconButton(
                    onPressed: locked
                        ? null
                        : () => setState(() {
                            if (l.qty > 1) {
                              l.qty--;
                            } else {
                              removeLine(l);
                            }
                          }),
                    icon: Icon(l.qty > 1 ? Icons.remove_circle_outline : Icons.delete_outline),
                  ),
                  Text('${l.qty}', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                  IconButton(
                    onPressed: locked || l.qty >= 99 ? null : () => setState(() => l.qty++),
                    icon: Icon(Icons.add_circle_outline, color: odooPrimary),
                  ),
                ],
              ),
            )),
          if (cart.isEmpty)
            const Padding(padding: EdgeInsets.all(24), child: Text('Đơn trống.', textAlign: TextAlign.center)),
          const SizedBox(height: 6),
          TextField(
            controller: note,
            enabled: !locked,
            onChanged: (value) => widget.draft.note = value,
            maxLength: 200,
            decoration: const InputDecoration(isDense: true, labelText: 'Ghi chú đơn (không bắt buộc)'),
          ),
          const Text('Thanh toán', style: TextStyle(fontWeight: FontWeight.bold)),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            children: [
              for (final m in methods)
                ChoiceChip(
                  label: Text('${m['name']}'),
                  selected: method?['id'] == m['id'],
                  onSelected: locked ? null : (_) => setState(() => method = m),
                ),
            ],
          ),
          if (isCash) ...[
            const SizedBox(height: 10),
            TextField(
              controller: cash,
              enabled: !locked,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(10)],
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(labelText: 'Khách đưa', suffixText: '₫', isDense: true),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              children: [
                for (final v in quick)
                  ActionChip(
                    label: Text(v == total ? 'Vừa đủ' : money(v)),
                    onPressed: locked ? null : () => setState(() => cash.text = '$v'),
                  ),
              ],
            ),
            if (cash.text.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  change >= 0 ? 'Tiền thối: ${money(change)}' : 'Còn thiếu: ${money(-change)}',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                    color: change >= 0 ? successGreen : errorRed,
                  ),
                ),
              ),
          ],
          if (error.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Text(error, style: TextStyle(color: errorRed)),
            ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 6, 12, 10),
          child: FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: successFill,
              minimumSize: const Size.fromHeight(56),
            ),
            onPressed: locked || cart.isEmpty || method == null || (isCash && received < total) ? null : pay,
            child: Text(
              busy ? 'Đang thanh toán…' : 'Thanh toán ${money(total)}',
              style: const TextStyle(fontSize: 17),
            ),
          ),
        ),
      ),
    );
    return PopScope<RowData>(
      canPop: !busy,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) undoBar?.close(); // rời giỏ thì không còn hoàn tác
      },
      child: ScaffoldMessenger(key: messengerKey, child: page),
    );
  }
}

// ============================================================ đơn hôm nay
class _OrdersList extends StatefulWidget {
  final Odoo api;
  final int? sessionId;
  final Future<void> Function(RowData) onOpen;
  const _OrdersList({super.key, required this.api, required this.sessionId, required this.onOpen});
  @override
  State<_OrdersList> createState() => _OrdersListState();
}

class _OrdersListState extends State<_OrdersList> {
  late Future<RowData> future = load();
  bool mine = true;

  Future<RowData> load() async =>
      asMap(await widget.api.pos('orders', {'session_id': mine ? widget.sessionId ?? false : false}));

  @override
  Widget build(BuildContext context) => FutureBuilder<RowData>(
    future: future,
    builder: (context, s) {
      if (s.hasError) return ErrorBox('${s.error}', onRetry: () => setState(() => future = load()));
      if (!s.hasData) return const SkeletonList();
      final d = s.requireData;
      final orders = asList(d['orders']);
      return RefreshIndicator(
        onRefresh: () async {
          setState(() => future = load());
          await future;
        },
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 24),
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    '${d['count']} đơn · ${money(d['total'] ?? 0)}',
                    style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
                  ),
                ),
                FilterChip(
                  label: const Text('Chỉ ca này'),
                  selected: mine,
                  onSelected: (v) => setState(() {
                    mine = v;
                    future = load();
                  }),
                ),
              ],
            ),
            const SizedBox(height: 6),
            for (final o in orders)
              Panel(
                onTap: () => widget.onOpen(o),
                child: Row(
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('${o['time']}'.split(' ').first, style: const TextStyle(fontWeight: FontWeight.bold)),
                        Text('${o['table']}', style: TextStyle(fontSize: 12, color: brandMuted)),
                      ],
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Text(
                        asList(o['lines']).where((l) => !'${l['name']}'.startsWith('  +')).map((l) => '${fmtNum(l['qty'])} ${l['name']}').join(', '),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 13),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(money(o['total']), style: TextStyle(color: odooPrimary, fontWeight: FontWeight.bold)),
                  ],
                ),
              ),
            if (orders.isEmpty)
              const Padding(padding: EdgeInsets.all(24), child: Text('Chưa có đơn hôm nay.', textAlign: TextAlign.center)),
          ],
        ),
      );
    },
  );
}

// ============================================================ mở / đóng ca
class _ShiftPanel extends StatefulWidget {
  final Odoo api;
  final RowData counter;
  final Future<void> Function() onChanged;
  const _ShiftPanel({super.key, required this.api, required this.counter, required this.onChanged});
  @override
  State<_ShiftPanel> createState() => _ShiftPanelState();
}

class _ShiftPanelState extends State<_ShiftPanel> {
  final cash = TextEditingController();
  final note = TextEditingController();
  RowData? summary;
  String error = '';
  bool busy = false;

  bool get opened => widget.counter['state'] == 'opened';

  @override
  void initState() {
    super.initState();
    if (opened) loadSummary();
  }

  @override
  void dispose() {
    cash.dispose();
    note.dispose();
    super.dispose();
  }

  Future<void> loadSummary() async {
    try {
      final s = asMap(await widget.api.pos('closing', {'session_id': widget.counter['id']}));
      if (mounted) setState(() => summary = s);
    } catch (e) {
      if (mounted) setState(() => error = '$e');
    }
  }

  Future<void> act() async {
    final amount = int.tryParse(cash.text);
    if (amount == null) {
      setState(() => error = 'Nhập số tiền mặt.');
      return;
    }
    final ok = await confirmBox(
      context,
      opened ? 'Đóng ca?' : 'Mở ca?',
      '${widget.counter['name']}\n${opened ? 'Tiền mặt đếm được' : 'Tiền đầu ca'}: ${money(amount)}',
      opened ? 'Đóng ca' : 'Mở ca',
    );
    if (!ok || !mounted) return;
    setState(() {
      busy = true;
      error = '';
    });
    try {
      if (opened) {
        await widget.api.pos('close', {'session_id': widget.counter['id'], 'counted_cash': amount, 'note': note.text.trim()});
      } else {
        await widget.api.pos('open', {
          'session_id': widget.counter['id'],
          // quầy chưa có ca: Odoo tạo ca mới cho quầy này
          if (widget.counter['id'] is! int) 'config_id': widget.counter['config_id'],
          'cash': amount,
        });
      }
      if (mounted) toast(context, opened ? 'Đã đóng ca.' : 'Đã mở ca.');
      await widget.onChanged();
    } catch (e) {
      if (mounted) setState(() => error = '$e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = summary;
    final diff = s == null || cash.text.isEmpty ? null : (int.tryParse(cash.text) ?? 0) - (s['cash_expected'] as int);
    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 24),
      children: [
        if (opened && s != null)
          Panel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Tổng kết ca', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                const SizedBox(height: 6),
                _row('Số đơn', '${s['orders']}'),
                _row('Doanh thu', money(s['amount'])),
                _row('Tiền đầu ca', money(s['cash_opening'])),
                _row('Thu tiền mặt', money(s['cash_sales'])),
                for (final o in asList(s['others']))
                  if ((o['count'] ?? 0) > 0) _row('${o['name']} (${o['count']})', money(o['amount'])),
                const Divider(),
                _row('Tiền mặt phải có', money(s['cash_expected']), bold: true),
              ],
            ),
          ),
        if (!opened)
          const Padding(
            padding: EdgeInsets.all(8),
            child: Text('Quầy chưa mở ca. Đếm tiền trong két rồi mở ca để bắt đầu bán.'),
          ),
        const SizedBox(height: 8),
        TextField(
          controller: cash,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(10)],
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(
            labelText: opened ? 'Tiền mặt đếm được trong két' : 'Tiền đầu ca',
            suffixText: '₫',
          ),
        ),
        if (diff != null && diff != 0)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              diff > 0 ? 'Dư ${money(diff)}' : 'Thiếu ${money(-diff)}',
              style: TextStyle(color: diff > 0 ? successGreen : errorRed, fontWeight: FontWeight.bold),
            ),
          ),
        if (opened) ...[
          const SizedBox(height: 8),
          TextField(
            controller: note,
            maxLength: 300,
            decoration: const InputDecoration(labelText: 'Ghi chú đóng ca (không bắt buộc)', isDense: true),
          ),
        ],
        if (error.isNotEmpty) Text(error, style: TextStyle(color: errorRed)),
        const SizedBox(height: 8),
        FilledButton.icon(
          style: FilledButton.styleFrom(
            backgroundColor: opened ? warnFill : brandFill,
            minimumSize: const Size.fromHeight(54),
          ),
          onPressed: busy || (widget.counter['can_open'] != true && !opened) ? null : act,
          icon: Icon(opened ? Icons.lock_outline : Icons.lock_open),
          label: Text(busy ? 'Đang xử lý…' : opened ? 'Đóng ca' : 'Mở ca'),
        ),
      ],
    );
  }

  Widget _row(String a, String b, {bool bold = false}) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 2),
    child: Row(
      children: [
        Expanded(child: Text(a)),
        Text(b, style: TextStyle(fontWeight: bold ? FontWeight.bold : null)),
      ],
    ),
  );
}
