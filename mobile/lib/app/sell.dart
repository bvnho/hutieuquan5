import 'dart:async';
import 'dart:convert';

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
import 'open_order.dart';
import 'receipt.dart';

/// Tab Bán hàng: POS native gọn cho điện thoại.
/// Gọi món (bàn, topping theo tô, ghi chú) · Đơn (chưa thanh toán, hôm nay) · Ca (mở/đóng ca).
/// Đơn chưa thanh toán dùng chung với web và máy khác, xem open_order.dart.
class SellPage extends StatefulWidget {
  final Odoo api;
  final PendingSale? storage;
  final DraftStore? draftStore;
  const SellPage({super.key, required this.api, this.storage, this.draftStore});
  @override
  State<SellPage> createState() => _SellPageState();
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

  void _peekStart(OpenOrder order) {
    peek.stop();
    if (peekEntry != null) return; // nắm lại lúc đang trả về
    peekEntry = OverlayEntry(
      builder: (_) => IgnorePointer(
        child: AnimatedBuilder(
          animation: peek,
          builder: (_, child) => SheetFrame(t: peek.value, child: child!),
          child: _cartPage(order),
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

  void _peekEnd(double velocity, OpenOrder order) {
    if (peekEntry == null) return;
    final v = -velocity / SheetFrame.travel(context);
    if (project(peek.value, v) > .3) {
      final at = peek.value;
      openCart(order, at: at, velocity: v);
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
    autosave?.cancel();
    polling?.cancel();
    _peekRemove();
    peek.dispose();
    current?.removeListener(_repaint);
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
  final orders = <OpenOrder>[]; // đơn chưa thanh toán của các ca đang mở, kể cả món chưa kịp lưu
  OpenOrder? current; // đơn đang gọi món
  String? pendingOrder; // uuid đơn đã gửi thu tiền mà chưa biết kết quả
  Timer? autosave, polling;
  bool visible = true;
  int saves = 0; // số lần lưu/thu tiền đã bắt đầu hoặc xong, để bỏ kết quả tải đã cũ

  static const autosaveAfter = Duration(milliseconds: 2500);
  static const pollEvery = Duration(seconds: 8);

  bool get opened => counter?['state'] == 'opened' && counter?['error'] == null;
  List<OpenOrder> get mine => [for (final o in orders) if (o.sessionId == counter?['id']) o];
  List<OpenOrder> get unpaid => [for (final o in mine) if (o.lines.isNotEmpty) o];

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
    polling = Timer.periodic(pollEvery, (_) {
      if (visible && !busy && WidgetsBinding.instance.lifecycleState != AppLifecycleState.paused) syncOrders();
    });
    load();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final now = Visibility.of(context);
    if (now && !visible) syncOrders();
    if (!now && visible) syncOrders(fetch: false); // sang mục khác: gửi nốt món vừa chọn
    visible = now;
  }

  /// Rời app (chuyển app, khóa máy) là lúc máy có thể tắt app: giữ lại mọi thay đổi và gửi ngay lên Odoo.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      syncOrders();
    } else {
      saveDrafts();
      if (state == AppLifecycleState.paused) syncOrders(fetch: false);
    }
  }

  /// Giữ trên máy những đơn Odoo chưa nhận đủ, để mất mạng hoặc app bị tắt vẫn còn.
  Future<void> saveDrafts() async {
    if (!restored) return;
    await draftStore?.write([
      for (final o in orders)
        if (o.dirty || (identical(o, current) && o.lines.isNotEmpty)) o.store(current: identical(o, current)),
    ]);
  }

  /// Nạp đơn giữ trên máy của những ca còn mở. Ca đã đóng thì đơn dở của ca đó bỏ đi.
  Future<void> restoreDrafts() async {
    if (restored) return;
    final saved = await draftStore?.read() ?? const <RowData>[];
    for (final row in saved) {
      final own = counters
          .where((c) => c['id'] == row['session_id'] && c['state'] == 'opened')
          .firstOrNull;
      if (own == null || own['id'] is! int) continue;
      final order = OpenOrder.restore(row, menuOf(own));
      if (order.blank) continue;
      orders.add(order);
      if (row['current'] == true && own['id'] == counter?['id']) _use(order);
    }
    restored = true;
  }

  static Map<int, RowData> menuOf(RowData counter) => {
    for (final p in asList(counter['products'])) p['id'] as int: p,
  };

  void _repaint() {
    if (mounted) setState(() {});
  }

  void _use(OpenOrder order) {
    if (identical(order, current)) return;
    current?.removeListener(_repaint);
    current = order..addListener(_repaint);
    if (!orders.contains(order)) orders.add(order);
    orders.removeWhere((o) => o.blank && !identical(o, order));
  }

  /// Chuyển sang đơn khác: lưu đơn đang gọi rồi mới rời.
  void open(OpenOrder order) {
    final left = current;
    setState(() => _use(order));
    if (left != null && !identical(left, order)) flush(left);
  }

  void openTable(int? id, String name) {
    if (id == null && current?.tableId == null && current?.saved == false) return;
    open(
      (id == null ? null : mine.where((o) => o.tableId == id).firstOrNull) ??
          OpenOrder(sessionId: counter!['id'] as int, tableId: id, name: name),
    );
  }

  /// Bỏ đơn khỏi máy (đã trả, đã hủy). Đang mở đơn đó thì chuyển sang đơn trống cùng bàn.
  void _drop(OpenOrder order) {
    orders.remove(order);
    if (identical(order, current)) {
      _use(OpenOrder(
        sessionId: order.sessionId,
        tableId: order.tableId,
        name: order.tableId == null ? 'Mang về' : order.name,
      ));
    }
    saveDrafts();
  }

  /// Món hoặc ghi chú vừa đổi: giữ trên máy ngay, ngừng tay vài giây thì lưu lên Odoo.
  void edited(OpenOrder order) {
    order.changed();
    saveDrafts();
    autosave?.cancel();
    autosave = Timer(autosaveAfter, () => flush(order));
  }

  /// Lưu đơn lên Odoo. Trả về false khi chưa lưu được; món vẫn giữ trên máy và tự gửi lại sau.
  Future<bool> flush(OpenOrder order) async {
    while (order.saving != null) {
      await order.saving;
    }
    if (order.settling || order.uuid == pendingOrder || !order.dirty) return !order.dirty;
    final sent = order.changes();
    if (order.rejected == jsonEncode(sent)) return false;
    final done = Completer<void>();
    order.saving = done.future;
    saves++;
    try {
      final reply = asMap(await widget.api.pos('save_order', {
        'session_id': order.sessionId,
        'uuid': order.uuid,
        'table_id': order.tableId ?? false,
        'changes': sent,
      }));
      if (!mounted) return true;
      if (reply['closed'] != null) {
        _closedElsewhere(order, '${reply['closed']}');
      } else {
        order.merge(asMap(reply['order']), sent: jsonDecode(jsonEncode(sent)) as RowData);
        _unite(order);
      }
      order.rejected = null;
      _repaint();
      return !order.dirty;
    } on SaleRejected catch (e) {
      order.rejected = jsonEncode(sent);
      if (mounted) setState(() => error = '${order.name}: ${e.message}');
      _restoreServer(order);
      return false;
    } catch (_) {
      return false; // mất mạng: lần tải định kỳ tới gửi lại
    } finally {
      saves++;
      order.saving = null;
      done.complete();
      saveDrafts();
    }
  }

  /// Odoo vừa từ chối: lấy lại món đã lưu theo Odoo, món mới thêm vẫn giữ.
  Future<void> _restoreServer(OpenOrder order) async {
    if (!order.saved) return;
    try {
      final rows = asList(await widget.api.pos('open_orders', {'session_id': order.sessionId}));
      final row = rows.where((r) => r['uuid'] == order.uuid).firstOrNull;
      if (mounted && row != null && !order.settling) order.dropEdits(row);
    } catch (_) {}
  }

  /// Hai đơn trên máy hóa ra là một (cùng bàn, Odoo đã gộp): giữ đơn vừa nhận bản mới.
  void _unite(OpenOrder order) {
    for (final o in List.of(orders)) {
      if (identical(o, order) || o.uuid != order.uuid) continue;
      orders.remove(o);
      if (identical(o, current)) _use(order);
    }
  }

  void _closedElsewhere(OpenOrder order, String how) {
    final what = how == 'paid' ? 'đã thanh toán' : how == 'cancel' ? 'đã hủy' : 'đã thanh toán hoặc hủy';
    final cancelledHere = how != 'paid' && order.cancelReason != null;
    final name = order.name;
    final wasSaved = order.saved;
    if (order.detach()) {
      error = '$name ${cancelledHere ? 'đã hủy' : '$what ở máy khác'}. Món vừa thêm được giữ thành đơn mới.';
    } else {
      if (wasSaved && identical(order, current) && order.uuid != pendingOrder) {
        if (!cancelledHere) error = '$name $what ở máy khác.';
      }
      _drop(order);
    }
  }

  /// Gửi món chưa lưu, rồi lấy đơn mới nhất của quầy: web và máy khác vừa thêm, trả hay hủy gì thì hiện ngay.
  Future<void> syncOrders({bool fetch = true}) async {
    if (!opened || !restored) return;
    final sessionId = counter!['id'];
    for (final o in List.of(mine)) {
      if (o.dirty) await flush(o);
    }
    if (!fetch || !mounted) return;
    final before = saves;
    final List<RowData> rows;
    try {
      rows = asList(await widget.api.pos('open_orders', {'session_id': sessionId}));
    } catch (_) {
      return; // mất mạng: giữ danh sách đang có
    }
    if (!mounted || counter?['id'] != sessionId || before != saves) return;
    setState(() {
      for (final row in rows) {
        final order = orders.where((o) => o.uuid == row['uuid']).firstOrNull ??
            orders.where((o) => !o.saved && o.tableId != null && o.tableId == row['table_id'] && !o.settling && o.uuid != pendingOrder).firstOrNull;
        if (order != null && (order.settling || order.uuid == pendingOrder)) continue;
        if (order != null) {
          order.merge(row);
        } else {
          orders.add(OpenOrder(sessionId: sessionId as int)..merge(row));
        }
      }
      for (final o in List.of(mine)) {
        if (o.saved && !o.settling && o.uuid != pendingOrder && !rows.any((r) => r['uuid'] == o.uuid)) {
          _closedElsewhere(o, '');
        }
      }
    });
    saveDrafts();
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
    for (final o in orders) {
      final own = counters.where((c) => c['id'] == o.sessionId).firstOrNull;
      if (own != null) o.reprice(menuOf(own));
    }
    await Future.wait([loadTables(), syncOrders()]);
  });

  /// Quầy chưa có ca thì `id` (mã ca) là false, nên nhận quầy theo mã cấu hình quầy.
  static Object? counterKey(RowData c) => c['config_id'] ?? c['id'];

  void selectCounter(RowData? next) {
    if (counter?['id'] != next?['id']) {
      current?.removeListener(_repaint);
      current = null;
      floors = [];
    }
    counter = next;
    if (opened && current == null) _use(OpenOrder(sessionId: next!['id'] as int));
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
        final table = current?.tableId;
        final known = floors.any((f) => asList(f['tables']).any((t) => t['id'] == table));
        if (table != null && !known && current!.blank) _use(OpenOrder(sessionId: sessionId as int));
      } catch (_) {}
    }
  }

  /// Đơn đã gửi nhưng chưa nhận kết quả (mất mạng): gửi lại đúng mã để Odoo không tạo trùng.
  Future<void> reconcile(RowData pending) async {
    final kind = pending['kind'];
    final payload = kind == null ? pending : asMap(pending['payload']);
    pendingOrder = kind == 'settle' ? '${payload['uuid']}' : null;
    try {
      await widget.api.pos('${kind ?? 'pay'}', payload);
      await forget(pendingOrder);
      await storage.clear();
      pendingOrder = null;
    } on SaleRejected {
      await storage.clear();
      pendingOrder = null;
      rethrow;
    }
  }

  /// Đơn đã thu tiền: bỏ khỏi máy để không tính lần nữa, kể cả khi app vừa mở lại chưa nạp đơn dở.
  Future<void> forget(String? uuid) async {
    final order = orders.where((o) => o.uuid == uuid).firstOrNull;
    if (order != null) _drop(order);
    if (restored || uuid == null) return;
    final saved = await draftStore?.read();
    await draftStore?.write([for (final row in saved ?? const <RowData>[]) if (row['uuid'] != uuid) row]);
  }

  // ------------------------------------------------------------- gọi món
  Future<void> pickDish(OpenOrder order, RowData product, Rect? from) async {
    final cart = order.lines;
    if (product['category'] != 'dish' || toppings.isEmpty) {
      setState(() {
        final same = cart
            .where((l) => l.product['id'] == product['id'] && l.product['price'] == product['price'] && l.toppings.isEmpty && l.note.isEmpty && !l.locked && l.sent <= 0)
            .firstOrNull;
        if (same != null) {
          same.qty++;
        } else {
          cart.add(CartLine(product));
        }
      });
      edited(order);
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
      edited(order);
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
    final order = current!;
    final cart = order.lines;
    final awaitingPayment = order.uuid == pendingOrder;
    final takeaways = [for (final o in unpaid) if (o.tableId == null && o.saved) o];
    Widget takeaway(OpenOrder o) => _OrderChip(
      icon: Icons.takeout_dining_outlined,
      name: o.name,
      total: o.total,
      selected: identical(o, order),
      onTap: () => open(o),
    );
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
                selected: order.tableId == null && !order.saved,
                onSelected: (_) => openTable(null, 'Mang về'),
              ),
              // đơn mang về đang mở nằm đầu hàng, các đơn khác nằm sau bàn để vị trí bàn không xê dịch
              for (final o in takeaways)
                if (identical(o, order)) takeaway(o),
              for (final t in tables)
                _OrderChip(
                  icon: Icons.table_restaurant_outlined,
                  name: '${t['name']}',
                  total: unpaid.where((o) => o.tableId == t['id']).fold(0, (s, o) => s + o.total),
                  selected: order.tableId == t['id'],
                  onTap: () => openTable(t['id'] as int, '${t['name']}'),
                ),
              for (final o in takeaways)
                if (!identical(o, order)) takeaway(o),
              if (order.tableId != null) ...[
                const SizedBox(width: 10),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  onPressed: !awaitingPayment && order.guests > 1
                      ? () {
                          order.guests--;
                          edited(order);
                        }
                      : null,
                  icon: const Icon(Icons.remove_circle_outline),
                ),
                Center(child: Text('${order.guests} khách')),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  onPressed: !awaitingPayment && order.guests < 99
                      ? () {
                          order.guests++;
                          edited(order);
                        }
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
              return Builder(builder: (tile) => PressScale(enabled: !awaitingPayment && !order.refund, child: Material(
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
                  onTap: awaitingPayment || order.refund ? null : () => pickDish(order, p, globalRect(tile)),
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
                    : (_) => _peekStart(order),
                onVerticalDragUpdate: (d) {
                  if (peekEntry != null) {
                    peek.value -= d.primaryDelta! / SheetFrame.travel(context);
                  }
                },
                onVerticalDragEnd: (d) => _peekEnd(d.primaryVelocity ?? 0, order),
                onVerticalDragCancel: () => _peekEnd(0, order),
                child: FadeIn(child: Bump(trigger: order.count, child: FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: brandFill,
                  minimumSize: const Size.fromHeight(54),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                ),
                onPressed: busy
                    ? null
                    : awaitingPayment
                    ? load
                    : () => openCart(order),
                child: Row(
                  children: [
                    CircleAvatar(
                      radius: 14,
                      backgroundColor: Colors.white,
                      child: Text('${order.count}', style: const TextStyle(color: brandFill)),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(awaitingPayment ? 'Đối soát thanh toán' : 'Xem đơn & thanh toán'),
                    ),
                    RollingNumber(
                      order.total,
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

  Widget _cartPage(OpenOrder order) => _CartPage(
    api: widget.api,
    storage: storage,
    counter: counter!,
    order: order,
    onEdited: () => edited(order),
    onSave: () => flush(order),
    onPendingChanged: (pending) {
      if (mounted) setState(() => pendingOrder = pending ? order.uuid : null);
    },
    onSettling: () => saves++,
    onPaid: () => forget(order.uuid),
    onRejected: syncOrders,
  );

  Future<void> openCart(OpenOrder order, {double at = 0, double velocity = 0}) async {
    final page = _cartPage(order);
    final result = await Navigator.of(context).push<RowData>(
      SheetPageRoute(startValue: at, startVelocity: velocity, builder: (_) => page),
    );
    if (!mounted) return;
    setState(() {});
    if (result == null) {
      saveDrafts();
    } else if (result['saved'] == true) {
      openTable(null, 'Mang về'); // đã lưu đơn: sẵn sàng cho khách tiếp theo
    } else {
      await showReceipt(result, fresh: true);
    }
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
    unpaid: unpaid,
    onOpenUnpaid: openUnpaid,
    onRefresh: syncOrders,
    onOpen: showReceipt,
  );

  Future<void> openUnpaid(OpenOrder order) async {
    open(order);
    setState(() => part = 0);
    if (order.uuid != pendingOrder) await openCart(order);
  }

  // ------------------------------------------------------------- ca
  Widget shiftTab() => _ShiftPanel(
    key: ValueKey('${counter?['config_id']}-${counter?['id']}-${counter?['state']}'),
    api: widget.api,
    counter: counter!,
    unpaid: unpaid,
    onOpenUnpaid: openUnpaid,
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
                      Future.wait([loadTables(), syncOrders()]).then((_) => _repaint());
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
                labels: ['Gọi món', unpaid.isEmpty ? 'Đơn' : 'Đơn (${unpaid.length})', 'Ca'],
                selected: part,
                onChanged: (i) {
                  setState(() => part = i);
                  syncOrders();
                },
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

/// Nút chọn bàn hoặc đơn mang về. Có khách thì đổi nền và hiện tiền tạm tính.
class _OrderChip extends StatelessWidget {
  final IconData icon;
  final String name;
  final int total;
  final bool selected;
  final VoidCallback onTap;
  const _OrderChip({
    required this.icon,
    required this.name,
    required this.total,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final busy = total > 0;
    return Padding(
      padding: const EdgeInsets.only(left: 6),
      child: ChoiceChip(
        showCheckmark: false,
        avatar: Icon(icon, size: 18, color: busy && !selected ? warnOrange : null),
        label: Text.rich(
          TextSpan(
            text: name,
            children: [
              if (busy)
                TextSpan(
                  text: '  ${money(total)}',
                  style: TextStyle(fontWeight: FontWeight.w700, color: selected ? null : warnOrange),
                ),
            ],
          ),
        ),
        backgroundColor: busy ? Color.alphaBlend(warnOrange.withValues(alpha: .10), brandSurface) : null,
        side: busy && !selected ? BorderSide(color: warnOrange) : null,
        selected: selected,
        onSelected: (_) => onTap(),
      ),
    );
  }
}

/// Một đơn trong danh sách: giờ và bàn, các món, tiền.
class _OrderRow extends StatelessWidget {
  final String time, table, dishes;
  final int total;
  final VoidCallback onTap;
  const _OrderRow({
    required this.time,
    required this.table,
    required this.dishes,
    required this.total,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) => Panel(
    onTap: onTap,
    child: Row(
      children: [
        SizedBox(
          width: 76,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (time.isNotEmpty) Text(time, style: const TextStyle(fontWeight: FontWeight.bold)),
              Text(table, style: TextStyle(fontSize: 12, color: brandMuted)),
            ],
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Text(dishes, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13)),
        ),
        const SizedBox(width: 8),
        Text(money(total), style: TextStyle(color: odooPrimary, fontWeight: FontWeight.bold)),
      ],
    ),
  );
}

/// Danh sách đơn chưa thanh toán, dùng ở mục Đơn và khi đóng ca.
class _UnpaidList extends StatelessWidget {
  final List<OpenOrder> orders;
  final ValueChanged<OpenOrder> onOpen;
  const _UnpaidList({required this.orders, required this.onOpen});

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text(
        'Chưa thanh toán · ${orders.length} đơn · ${money(orders.fold<int>(0, (s, o) => s + o.total))}',
        style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold, color: warnOrange),
      ),
      const SizedBox(height: 6),
      for (final o in orders)
        _OrderRow(
          time: o.time,
          table: o.name.startsWith('Mang về') ? 'Mang về' : o.name, // giờ đã ở dòng trên
          dishes: o.lines.map((l) => '${fmtNum(l.shownQty)} ${l.product['name']}').join(', '),
          total: o.total,
          onTap: () => onOpen(o),
        ),
    ],
  );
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
  final OpenOrder order;
  final VoidCallback onEdited;
  final Future<bool> Function() onSave;
  final ValueChanged<bool> onPendingChanged;
  final VoidCallback onSettling;
  final Future<void> Function() onPaid;
  final Future<void> Function() onRejected;
  const _CartPage({
    required this.api,
    required this.storage,
    required this.counter,
    required this.order,
    required this.onEdited,
    required this.onSave,
    required this.onPendingChanged,
    required this.onSettling,
    required this.onPaid,
    required this.onRejected,
  });
  @override
  State<_CartPage> createState() => _CartPageState();
}

class _CartPageState extends State<_CartPage> {
  RowData? method;
  final cash = TextEditingController();
  late final note = TextEditingController(text: order.note);
  bool busy = false;
  bool awaitingRecovery = false;
  String error = '';
  static const notSaved = 'Chưa lưu được lên Odoo. Đơn vẫn giữ trên máy này và sẽ tự gửi lại khi có mạng.';

  OpenOrder get order => widget.order;
  List<CartLine> get cart => order.lines;
  int get total => order.total;
  bool get locked => busy || awaitingRecovery || order.refund;
  List<RowData> get methods => asList(widget.counter['methods']);
  int get received => method?['cash'] == true ? int.tryParse(cash.text) ?? 0 : total;

  @override
  void initState() {
    super.initState();
    method = methods.where((m) => m['cash'] == true).firstOrNull ?? methods.firstOrNull;
    order.addListener(_changed);
  }

  /// Máy khác vừa thêm, bớt món hoặc đổi ghi chú.
  void _changed() {
    if (!mounted) return;
    if (note.text.trim() != order.note.trim()) note.text = order.note;
    setState(() {
      if (error == notSaved && !order.dirty) error = ''; // đã tự gửi lại xong
    });
  }

  @override
  void dispose() {
    order.removeListener(_changed);
    cash.dispose();
    note.dispose();
    super.dispose();
  }

  // Kênh thông báo riêng của giỏ, không hiện sang trang bán hàng phía sau.
  final messengerKey = GlobalKey<ScaffoldMessengerState>();
  ScaffoldFeatureController<SnackBar, SnackBarClosedReason>? undoBar;

  /// Đơn đã lưu mà bỏ nốt món cuối thì là hủy đơn, phải có lý do.
  bool isLast(CartLine line) => order.saved && cart.length == 1 && identical(cart.first, line);

  /// Xóa món, có nút hoàn tác đưa về đúng chỗ cũ.
  void removeLine(CartLine line) {
    final at = cart.indexOf(line);
    if (at < 0) return;
    if (isLast(line)) {
      cancel();
      return;
    }
    cart.removeAt(at);
    widget.onEdited();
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
            cart.insert(at.clamp(0, cart.length), line);
            widget.onEdited();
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
            actions: [
              if (order.canCancel && !locked)
                IconButton(tooltip: 'Hủy đơn', onPressed: cancel, icon: const Icon(Icons.delete_outline)),
            ],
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

  /// Lưu đơn để tính tiền sau, web và máy khác thấy ngay.
  Future<void> save() async {
    if (locked || cart.isEmpty) return;
    undoBar?.close();
    setState(() {
      busy = true;
      error = '';
    });
    final ok = await widget.onSave();
    if (!mounted) return;
    setState(() => busy = false);
    if (ok) {
      Navigator.of(context).pop({'saved': true});
    } else {
      setState(() => error = notSaved);
    }
  }

  Future<void> cancel() async {
    final reason = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => _CancelSheet(what: '${order.name} · ${money(total)}'),
    );
    if (reason == null || !mounted || locked) return;
    undoBar?.close();
    cart.clear();
    order.cancelReason = reason;
    widget.onEdited();
    setState(() => busy = true);
    await widget.onSave();
    if (mounted) {
      setState(() => busy = false);
      Navigator.of(context).pop();
    }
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
    order.settling = true; // từ đây không ghép, không tự lưu: gửi đúng những gì đang thấy
    final shown = jsonEncode(order.seen);
    await order.saving;
    widget.onSettling();
    if (!mounted || jsonEncode(order.seen) != shown) {
      order.settling = false;
      if (mounted) {
        setState(() {
          busy = false;
          error = 'Đơn vừa có thay đổi từ máy khác. Hãy xem lại món và số tiền.';
        });
      }
      return;
    }
    final payload = {
      'session_id': widget.counter['id'],
      'uuid': order.uuid,
      'table_id': order.tableId ?? false,
      'changes': {...order.changes(), 'seen': order.seen},
      'token': saleId(),
      'total': total,
      'method_id': method!['id'],
      'received': received,
    };
    try {
      await widget.storage.save({'kind': 'settle', 'payload': payload});
      awaitingRecovery = true;
      widget.onPendingChanged(true);
      final r = asMap(await widget.api.pos('settle', payload));
      await widget.onPaid();
      await widget.storage.clear();
      widget.onPendingChanged(false);
      if (mounted) Navigator.of(context).pop(r);
    } on SaleRejected catch (e) {
      await widget.storage.clear();
      awaitingRecovery = false;
      order.settling = false;
      widget.onPendingChanged(false);
      if (mounted) setState(() => error = e.message);
      await widget.onRejected();
    } catch (e) {
      // Mất mạng: giữ đơn đã lưu, lần mở sau app gửi lại đúng mã để đối soát.
      if (mounted) {
        setState(() {
          error = awaitingRecovery
              ? '$e\nĐơn đã lưu. Quay lại đơn này và bấm Đối soát thanh toán.'
              : '$e';
        });
      }
    } finally {
      order.settling = false;
      widget.onSettling();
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
    final guestsLabel = order.tableId != null ? ' · ${order.guests} khách' : '';
    final page = Scaffold(
      appBar: PreferredSize(
        preferredSize: const Size.fromHeight(64),
        child: _header('Đơn · ${order.name}$guestsLabel'),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 16),
        children: [
          if (order.refund)
            const Padding(
              padding: EdgeInsets.all(8),
              child: Text('Đơn trả hàng, hãy xử lý trên web.'),
            ),
          for (final l in List.of(cart))
            Dismissible(
              key: ValueKey(l.uuid),
              direction: locked || !l.canRemove ? DismissDirection.none : DismissDirection.endToStart,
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
              confirmDismiss: (_) async {
                if (!isLast(l)) return true;
                cancel();
                return false;
              },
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
                          Text('+ ${fmtNum(t['qty'] as num)} ${t['name']}', style: TextStyle(fontSize: 13, color: brandMuted)),
                        if (l.note.isNotEmpty)
                          Text('“${l.note}”', style: TextStyle(fontSize: 13, fontStyle: FontStyle.italic, color: warnOrange)),
                        if (l.locked)
                          Text('Giá riêng, sửa trên web', style: TextStyle(fontSize: 13, color: brandMuted))
                        else if (l.sent > 0)
                          Text('Đã gửi bếp ${fmtNum(l.sent)}', style: TextStyle(fontSize: 13, color: successGreen)),
                        Text(money(l.total), style: TextStyle(color: odooPrimary)),
                      ],
                    ),
                  ),
                  IconButton(
                    onPressed: locked || !l.canReduce
                        ? null
                        : () {
                            if (l.qty > 1) {
                              l.qty--;
                              widget.onEdited();
                            } else {
                              removeLine(l);
                            }
                          },
                    icon: Icon(l.qty > 1 ? Icons.remove_circle_outline : Icons.delete_outline),
                  ),
                  Text(fmtNum(l.shownQty), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                  IconButton(
                    onPressed: locked || l.locked || l.qty >= 99
                        ? null
                        : () {
                            l.qty++;
                            widget.onEdited();
                          },
                    color: odooPrimary,
                    icon: const Icon(Icons.add_circle_outline),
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
            onChanged: (value) {
              order.note = value;
              widget.onEdited();
            },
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
          child: Row(
            children: [
              OutlinedButton(
                style: OutlinedButton.styleFrom(minimumSize: const Size(0, 56)),
                onPressed: locked || cart.isEmpty ? null : save,
                child: const Text('Lưu đơn'),
              ),
              const SizedBox(width: 8),
              Expanded(child: FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: successFill,
              minimumSize: const Size.fromHeight(56),
            ),
            onPressed: locked || cart.isEmpty || method == null || (isCash && received < total) ? null : pay,
            child: Text(
              busy ? 'Đang thanh toán…' : 'Thanh toán ${money(total)}',
              style: const TextStyle(fontSize: 17),
            ),
          )),
            ],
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
  final List<OpenOrder> unpaid;
  final ValueChanged<OpenOrder> onOpenUnpaid;
  final Future<void> Function() onRefresh;
  final Future<void> Function(RowData) onOpen;
  const _OrdersList({
    super.key,
    required this.api,
    required this.sessionId,
    required this.unpaid,
    required this.onOpenUnpaid,
    required this.onRefresh,
    required this.onOpen,
  });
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
          await Future.wait([future, widget.onRefresh()]);
        },
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 24),
          children: [
            if (widget.unpaid.isNotEmpty) ...[
              _UnpaidList(orders: widget.unpaid, onOpen: widget.onOpenUnpaid),
              const SizedBox(height: 14),
            ],
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Đã trả hôm nay · ${d['count']} đơn · ${money(d['total'] ?? 0)}',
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
              _OrderRow(
                time: '${o['time']}'.split(' ').first,
                table: '${o['table']}',
                dishes: asList(o['lines'])
                    .where((l) => !'${l['name']}'.startsWith('  +'))
                    .map((l) => '${fmtNum(l['qty'])} ${l['name']}')
                    .join(', '),
                total: (o['total'] as num).toInt(),
                onTap: () => widget.onOpen(o),
              ),
            if (orders.isEmpty)
              const Padding(padding: EdgeInsets.all(24), child: Text('Chưa có đơn đã trả hôm nay.', textAlign: TextAlign.center)),
          ],
        ),
      );
    },
  );
}

// ============================================================ mở / đóng ca
class _CancelSheet extends StatefulWidget {
  final String what;
  const _CancelSheet({required this.what});
  @override
  State<_CancelSheet> createState() => _CancelSheetState();
}

/// Hỏi lý do hủy đơn: chạm một lý do có sẵn là đủ, chỉ "Khác" mới phải gõ.
class _CancelSheetState extends State<_CancelSheet> {
  static const reasons = ['Khách đổi ý', 'Khách về', 'Ghi nhầm', 'Hết món', other];
  static const other = 'Khác';
  final typed = TextEditingController();
  String? picked;

  String get reason => picked == other ? typed.text.trim() : picked ?? '';

  @override
  void dispose() {
    typed.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
    child: SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(16, 0, 16, 12 + MediaQuery.paddingOf(context).bottom),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Hủy đơn này?', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
          const SizedBox(height: 4),
          Text('${widget.what}\nĐơn sẽ bị hủy trên cả web và các máy khác.', style: TextStyle(color: brandMuted)),
          const SizedBox(height: 16),
          const Text('Lý do hủy', style: TextStyle(fontWeight: FontWeight.w600)),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              for (final r in reasons)
                ChoiceChip(label: Text(r), selected: picked == r, onSelected: (_) => setState(() => picked = r)),
            ],
          ),
          if (picked == other) ...[
            const SizedBox(height: 12),
            TextField(
              controller: typed,
              autofocus: true,
              maxLength: 120,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(labelText: 'Lý do khác', isDense: true),
            ),
          ],
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(50)),
                  onPressed: () => Navigator.pop(context),
                  child: const Text('Giữ đơn'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: FilledButton(
                  style: FilledButton.styleFrom(backgroundColor: errorFill, minimumSize: const Size.fromHeight(50)),
                  onPressed: reason.isEmpty ? null : () => Navigator.pop(context, reason),
                  child: const Text('Hủy đơn'),
                ),
              ),
            ],
          ),
        ],
      ),
    ),
  );
}

class _ShiftPanel extends StatefulWidget {
  final Odoo api;
  final RowData counter;
  final List<OpenOrder> unpaid;
  final ValueChanged<OpenOrder> onOpenUnpaid;
  final Future<void> Function() onChanged;
  const _ShiftPanel({
    super.key,
    required this.api,
    required this.counter,
    required this.unpaid,
    required this.onOpenUnpaid,
    required this.onChanged,
  });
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

  /// Tiền đếm được lệch với tiền phải có bao nhiêu; null khi chưa nhập hoặc chưa tải xong tổng kết.
  int? get diff {
    final counted = int.tryParse(cash.text), expected = summary?['cash_expected'] as int?;
    return !opened || counted == null || expected == null ? null : counted - expected;
  }

  bool get off => (diff ?? 0) != 0;

  Future<void> act() async {
    final amount = int.tryParse(cash.text);
    if (amount == null) {
      setState(() => error = 'Nhập số tiền mặt.');
      return;
    }
    if (off && note.text.trim().isEmpty) {
      setState(() => error = 'Két ${diff! > 0 ? 'thừa' : 'thiếu'} ${money(diff!.abs())}. Hãy ghi chú lý do rồi đóng ca.');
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
    final diff = this.diff;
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
        if (opened && widget.unpaid.isNotEmpty) ...[
          const SizedBox(height: 8),
          _UnpaidList(orders: widget.unpaid, onOpen: widget.onOpenUnpaid),
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 6, horizontal: 4),
            child: Text('Thu tiền hoặc hủy các đơn này rồi mới đóng ca được.'),
          ),
        ],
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
              diff > 0 ? 'Thừa ${money(diff)}' : 'Thiếu ${money(-diff)}',
              style: TextStyle(color: diff > 0 ? successGreen : errorRed, fontWeight: FontWeight.bold),
            ),
          ),
        if (opened) ...[
          const SizedBox(height: 8),
          TextField(
            controller: note,
            maxLength: 300,
            decoration: InputDecoration(
              labelText: off ? 'Ghi chú lý do lệch (bắt buộc)' : 'Ghi chú đóng ca (không bắt buộc)',
              isDense: true,
            ),
          ),
        ],
        if (error.isNotEmpty) Text(error, style: TextStyle(color: errorRed)),
        const SizedBox(height: 8),
        FilledButton.icon(
          style: FilledButton.styleFrom(
            backgroundColor: opened ? warnFill : brandFill,
            minimumSize: const Size.fromHeight(54),
          ),
          onPressed: busy || (widget.counter['can_open'] != true && !opened) || (opened && widget.unpaid.isNotEmpty) ? null : act,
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
