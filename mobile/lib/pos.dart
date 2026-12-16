import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'odoo.dart';
import 'style.dart';
import 'sale.dart';
import 'live.dart';

class PosPage extends StatefulWidget {
  final Odoo api;
  final PendingSale? storage;
  const PosPage({super.key, required this.api, this.storage});
  @override
  State<PosPage> createState() => _PosPageState();
}

class _PosPageState extends State<PosPage> with LivePage<PosPage> {
  @override
  Future<void> refreshVisible() async {
    bool idle() =>
        !busy &&
        pending == null &&
        receipt == null &&
        cart.count == 0 &&
        counter?['state'] == 'opened' &&
        error.isEmpty;
    if (!idle()) return;
    final current = counter;
    try {
      final updated = (await widget.api.pos('counters') as List)
          .cast<RowData>();
      if (!mounted || !idle() || current != counter) return;
      setState(() {
        counters = updated;
        counter = updated.where((c) => c['id'] == current!['id']).firstOrNull;
      });
    } catch (_) {
      // Server revalidates prices and session state at checkout.
    }
  }

  final cart = Basket();
  final cash = TextEditingController();
  final search = TextEditingController();
  late PendingSale storage;
  List<RowData> counters = [];
  RowData? counter, method, pending, receipt;
  bool busy = false, checkout = false, confirmed = false;
  String error = '', category = 'all';
  static const categories = {
    'all': 'Tất cả',
    'dish': 'Hủ tiếu',
    'topping': 'Món thêm',
    'drink': 'Đồ uống',
  };
  @override
  void initState() {
    super.initState();
    load();
  }

  @override
  void dispose() {
    cash.dispose();
    search.dispose();
    super.dispose();
  }

  Future<void> run(Future<void> Function() action) async {
    if (busy) return;
    setState(() {
      busy = true;
      error = '';
    });
    try {
      await action();
    } catch (e) {
      error = e.toString();
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> load() => run(() async {
    storage = widget.storage ?? await PendingSale.forUser(widget.api);
    pending = await storage.read();
    if (pending != null) return;
    counters = [];
    choose(null);
    final list = (await widget.api.pos('counters') as List).cast<RowData>();
    counters = list;
    choose(list.length == 1 ? list.first : null);
  });

  void choose(RowData? value) {
    counter = value;
    method = null;
    checkout = false;
    confirmed = false;
    category = 'all';
    cart.items.clear();
    cash.clear();
    search.clear();
    error = '';
  }

  Future<void> open() async {
    final amount = int.tryParse(cash.text);
    if (amount == null) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Xác nhận mở ca'),
        content: Text('${counter!["name"]}\nTiền đầu ca ${money(amount)}'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Quay lại'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Mở ca'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    await run(() async {
      await widget.api.pos('open', {
        'session_id': counter!['id'],
        'cash': amount,
      });
      counter!['state'] = 'opened';
      cash.clear();
    });
  }

  Future<void> pay() => run(() async {
    if (pending == null) {
      final data = cart.freeze(
        counter!,
        method!,
        method!['cash'] ? int.parse(cash.text) : cart.total,
      );
      await storage.save(data);
      pending = data;
    }
    try {
      final result = await widget.api.pos('pay', pending!) as RowData;
      await storage.clear();
      receipt = result;
      pending = null;
      checkout = false;
      cart.items.clear();
    } on SaleRejected {
      await storage.clear();
      pending = null;
      confirmed = false;
      rethrow;
    }
  });

  Widget action(String text, VoidCallback? onTap) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 8),
    child: FilledButton(
      style: FilledButton.styleFrom(
        backgroundColor: odooPrimary,
        minimumSize: const Size.fromHeight(54),
      ),
      onPressed: onTap,
      child: Text(text),
    ),
  );

  Widget input(String title) => TextField(
    controller: cash,
    keyboardType: TextInputType.number,
    inputFormatters: [
      FilteringTextInputFormatter.digitsOnly,
      LengthLimitingTextInputFormatter(12),
    ],
    onChanged: (_) => setState(() {}),
    decoration: InputDecoration(labelText: title, suffixText: '₫'),
  );

  Widget row(RowData product) {
    final qty = cart.items[product['id']]?['qty'] ?? 0;
    return Card(
      elevation: 0,
      color: Colors.white,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    product['name'],
                    style: const TextStyle(
                      fontWeight: FontWeight.w600,
                      fontSize: 16,
                    ),
                  ),
                  Text(
                    money(product['price'] * (checkout ? qty : 1)),
                    style: const TextStyle(color: odooPrimary),
                  ),
                ],
              ),
            ),
            if (qty > 0) ...[
              IconButton(
                tooltip: 'Bớt món',
                onPressed: () => adjust(product, -1),
                icon: const Icon(Icons.remove_circle_outline),
              ),
              Text(
                '$qty',
                style: const TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 17,
                ),
              ),
            ],
            IconButton.filledTonal(
              tooltip: 'Thêm món',
              onPressed: qty >= 999 ? null : () => adjust(product, 1),
              icon: const Icon(Icons.add),
            ),
          ],
        ),
      ),
    );
  }

  void adjust(RowData product, int delta) => setState(() {
    cart.change(product, delta);
    confirmed = false;
    cash.clear();
    if (cart.count == 0) checkout = false;
  });

  Widget catalog() {
    final products = (counter!['products'] as List)
        .cast<RowData>()
        .where(
          (p) =>
              (category == 'all' || p['category'] == category) &&
              p['name'].toString().toLowerCase().contains(
                search.text.trim().toLowerCase(),
              ),
        )
        .toList();
    return Column(
      children: [
        TextField(
          controller: search,
          onChanged: (_) => setState(() {}),
          decoration: const InputDecoration(
            hintText: 'Tìm món',
            prefixIcon: Icon(Icons.search),
          ),
        ),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (final entry in categories.entries)
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: ChoiceChip(
                    showCheckmark: false,
                    label: Text(entry.value),
                    selected: category == entry.key,
                    onSelected: (_) => setState(() => category = entry.key),
                  ),
                ),
            ],
          ),
        ),
        Expanded(
          child: products.isEmpty
              ? const Center(child: Text('Không có món phù hợp'))
              : ListView.builder(
                  itemCount: products.length,
                  itemBuilder: (_, i) => row(products[i]),
                ),
        ),
        action(
          'Xem đơn · ${cart.count} món     ${money(cart.total)}',
          cart.count == 0
              ? null
              : () {
                  FocusScope.of(context).unfocus();
                  setState(() {
                    checkout = true;
                    final methods = (counter!['methods'] as List)
                        .cast<RowData>();
                    method = methods.firstWhere(
                      (m) => m['cash'],
                      orElse: () => methods.first,
                    );
                    cash.text = cart.total.toString();
                    confirmed = false;
                  });
                },
        ),
      ],
    );
  }

  Widget payment() {
    final isCash = method!['cash'] as bool;
    final change = (int.tryParse(cash.text) ?? 0) - cart.total;
    return ListView(
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: () => setState(() => checkout = false),
            icon: const Icon(Icons.edit),
            label: const Text('Chọn thêm món'),
          ),
        ),
        ...cart.items.values.map(row),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 16),
          child: Text(
            'Tổng cộng   ${money(cart.total)}',
            style: const TextStyle(
              fontSize: 23,
              fontWeight: FontWeight.bold,
              color: odooPrimary,
            ),
          ),
        ),
        Wrap(
          spacing: 8,
          children: [
            for (final m in counter!['methods'])
              ChoiceChip(
                label: Text(m['name']),
                selected: method == m,
                onSelected: (_) => setState(() {
                  method = m;
                  confirmed = false;
                  cash.text = cart.total.toString();
                }),
              ),
          ],
        ),
        const SizedBox(height: 12),
        if (isCash) ...[
          input('Khách đưa'),
          Wrap(
            spacing: 6,
            children: [
              for (final n in {
                cart.total,
                50000,
                100000,
                200000,
                500000,
              }.where((n) => n >= cart.total))
                ActionChip(
                  label: Text(n == cart.total ? 'Vừa đủ' : money(n)),
                  onPressed: () => setState(() => cash.text = n.toString()),
                ),
            ],
          ),
          Text(
            change < 0
                ? 'Còn thiếu ${money(-change)}'
                : 'Trả khách ${money(change)}',
            style: TextStyle(
              fontSize: 18,
              color: change < 0 ? Colors.red : successGreen,
            ),
          ),
        ] else
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            value: confirmed,
            onChanged: (v) => setState(() => confirmed = v!),
            title: const Text(
              'Đã xác nhận giao dịch thành công bên ngoài ứng dụng',
            ),
            subtitle: const Text('Ứng dụng chỉ ghi nhận thanh toán trên Odoo.'),
          ),
        action(
          'Đã nhận tiền · Hoàn tất đơn',
          (isCash ? change >= 0 : confirmed) ? pay : null,
        ),
      ],
    );
  }

  Widget screen() {
    if (busy) return const Center(child: CircularProgressIndicator());
    if (receipt != null) {
      final r = receipt!;
      return ListView(
        children: [
          const SizedBox(height: 32),
          const Icon(Icons.check_circle, size: 70, color: successGreen),
          Text(
            'Đã thanh toán\n${r["number"]}',
            textAlign: TextAlign.center,
            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 24),
          ),
          ListTile(
            title: const Text('Tổng tiền'),
            trailing: Text(money(r['total'])),
          ),
          ListTile(
            title: const Text('Tiền thừa'),
            trailing: Text(money(r['change'])),
          ),
          ListTile(
            title: const Text('Đã xuất kho'),
            subtitle: Text((r['pickings'] as List).join(', ')),
          ),
          action('Đơn mới', () {
            receipt = null;
            load();
          }),
        ],
      );
    }
    if (pending != null) {
      final p = pending!;
      return ListView(
        children: [
          const Icon(Icons.sync_problem, size: 58, color: Colors.orange),
          const Text(
            'Đang chờ xác nhận từ Odoo',
            style: TextStyle(fontSize: 21, fontWeight: FontWeight.bold),
          ),
          Text('Ca #${p["session_id"]} · Đã nhận ${money(p["received"])}'),
          SelectableText(p['token']),
          const Text(
            'Không thu tiền lần nữa. Gửi lại đúng mã để nhận kết quả. Nếu phiên hết hạn, đăng nhập lại cùng tài khoản.',
          ),
          action('Đồng bộ lại', pay),
        ],
      );
    }
    if (counter == null) {
      return ListView(
        children: [
          if (counters.isEmpty) ...[
            const Text('Chưa có ca khả dụng. Hãy bắt đầu ca trong Odoo POS.'),
            action('Tải lại', load),
          ],
          for (final c in counters)
            Card(
              child: ListTile(
                title: Text(c['name']),
                subtitle: Text(
                  c['state'] == 'opened' ? 'Đang mở' : 'Chờ mở ca',
                ),
                onTap: () => setState(() => choose(c)),
              ),
            ),
        ],
      );
    }
    final c = counter!;
    if (c['error'] != null) return Text(c['error']);
    if (c['state'] == 'opening_control') {
      return ListView(
        children: [
          if (c['can_open']) ...[
            const Text('Đếm tiền trong két trước khi mở ca.'),
            const SizedBox(height: 16),
            input('Tiền đầu ca'),
            action(
              'Xác nhận số dư',
              int.tryParse(cash.text) == null ? null : open,
            ),
          ] else
            const Text('Chờ người phụ trách mở ca.'),
          action('Tải lại', load),
        ],
      );
    }
    if ((c['methods'] as List).isEmpty) {
      return const Text('Quầy chưa có phương thức thanh toán thủ công.');
    }
    return checkout ? payment() : catalog();
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !busy && (!checkout || pending != null),
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop && !busy && checkout) setState(() => checkout = false);
    },
    child: Scaffold(
      appBar: AppBar(
        title: Text(checkout ? 'Thanh toán' : 'Bán hàng'),
        actions: [
          if (!busy && cart.count == 0 && pending == null && receipt == null)
            IconButton(onPressed: load, icon: const Icon(Icons.refresh)),
        ],
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (counter != null && receipt == null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Text(
                    counter!['name'],
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      color: odooPrimary,
                    ),
                  ),
                ),
              if (error.isNotEmpty)
                Container(
                  constraints: const BoxConstraints(maxHeight: 96),
                  padding: const EdgeInsets.all(8),
                  color: Colors.red.shade50,
                  child: SingleChildScrollView(child: Text(error)),
                ),
              Expanded(child: screen()),
            ],
          ),
        ),
      ),
    ),
  );
}
