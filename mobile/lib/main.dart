import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'odoo.dart';
import 'prefs.dart';
import 'app/push.dart';
import 'app/shell.dart';

import 'style.dart';
import 'ui/appearance.dart';
import 'ui/ios.dart';
import 'ui/motion.dart';
import 'vault.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Prefs.load();
  runApp(
    const AppRoot(
      locale: Locale('vi'),
      localizations: GlobalMaterialLocalizations.delegates,
      home: Shop(),
    ),
  );
}

class Shop extends StatefulWidget {
  /// Thay được khi kiểm thử; mặc định là kho khóa của máy và Odoo thật.
  final LoginVault? vault;
  final Odoo Function(Uri server)? connect;
  const Shop({super.key, this.vault, this.connect});
  @override
  State<Shop> createState() => _ShopState();
}

class _ShopState extends State<Shop> {
  final inputs = [
    for (final s in [
      // Bản phát hành (TestFlight/APK): điền sẵn link HTTPS truyền lúc build
      // bằng --dart-define=ODOO_URL=https://... (link không ghi cứng trong code công khai).
      kDebugMode
          ? (Platform.isAndroid
                ? 'http://10.0.2.2:8069'
                : 'http://localhost:8069')
          : const String.fromEnvironment('ODOO_URL'),
      'hutieu',
      '',
      '',
    ])
      TextEditingController(text: s),
  ];
  Odoo? api;
  bool busy = false;
  String error = '';

  late final LoginVault vault = widget.vault ?? DeviceVault();
  late final connect = widget.connect ?? Odoo.new;
  bool starting = true; // đang xem máy có nhớ đăng nhập không
  bool lockable = false, remember = true;
  RowData? saved;
  Future<void> _writes = Future.value();

  @override
  void initState() {
    super.initState();
    start();
  }

  Future<void> start() async {
    lockable = await vault.canLock();
    final text = await vault.read();
    if (text != null && lockable) {
      try {
        saved = Map<String, dynamic>.from(jsonDecode(text) as Map);
      } catch (_) {
        await vault.clear();
      }
    } else if (text != null) {
      await vault.clear(); // máy đã gỡ khóa màn hình: không giữ phiên nữa
    }
    if (saved != null) {
      inputs[0].text = '${saved!['server']}';
      inputs[1].text = '${saved!['db']}';
      inputs[2].text = '${saved!['login']}';
      await reopen();
    }
    if (mounted) setState(() => starting = false);
  }

  /// Mở lại phiên đã nhớ sau khi người dùng mở khóa.
  Future<void> reopen() async {
    final data = saved;
    if (data == null || busy) return;
    setState(() {
      busy = true;
      error = '';
    });
    Odoo? client;
    try {
      if (!await vault.unlock()) return;
      client = connect(Uri.parse('${data['server']}'));
      await client.resume(
        '${data['db']}',
        '${data['login']}',
        '${data['session']}',
        company: data['company'],
      );
      if (!mounted) return;
      enter(client, keep: true);
    } on SessionExpired {
      saved = null;
      await forget();
      error = 'Phiên đã hết hạn. Nhập lại mật khẩu để vào.';
    } catch (e) {
      error = e is String ? e : 'Chưa mở lại được. Thử lại hoặc nhập mật khẩu.';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  void enter(Odoo client, {required bool keep}) {
    api = client;
    if (!keep) return;
    client.onSession = () => store(client);
    store(client);
  }

  /// Ghi lần lượt để bản mới nhất luôn là bản cuối. Không có mật khẩu.
  void store(Odoo client) {
    final session = client.cookie?.value;
    if (session == null || !identical(api, client)) return;
    final text = jsonEncode({
      'server': client.server.toString(),
      'db': inputs[1].text.trim(),
      'login': inputs[2].text.trim(),
      'session': session,
      'company': client.companyId,
    });
    _writes = _writes.then((_) => vault.write(text));
  }

  Future<void> forget() => _writes = _writes.then((_) => vault.clear());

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
      client = connect(Uri.parse(inputs.first.text.trim()));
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
      saved = null;
      if (!(lockable && remember)) await forget();
      enter(client, keep: lockable && remember);
    } catch (e) {
      client?.close();
      error = e is String ? e : 'Kiểm tra địa chỉ Odoo.';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  void logout() {
    final client = api;
    client?.onSession = null;
    saved = null;
    forget();
    setState(() => api = null);
    // gỡ máy khỏi danh sách nhận thông báo trước khi đóng kết nối
    if (client != null) unawaited(Push.stop(client).whenComplete(client.close));
  }

  /// Mở sẵn phần máy chủ khi chưa có địa chỉ (bản phát hành thường đã điền sẵn).
  late bool showServer = inputs[0].text.isEmpty || inputs[1].text.isEmpty;

  Widget field(int i, String label, IconData icon) => TextField(
    controller: inputs[i],
    enabled: !busy,
    autocorrect: false,
    enableSuggestions: false,
    obscureText: i == 3,
    keyboardType: i == 0 ? TextInputType.url : null,
    autofillHints: [
      if (i == 2) AutofillHints.username,
      if (i == 3) AutofillHints.password,
    ],
    textInputAction: i == 3 ? TextInputAction.done : TextInputAction.next,
    onSubmitted: i == 3 ? (_) => login() : null,
    style: const TextStyle(fontSize: 16),
    decoration: InputDecoration(
      labelText: label,
      prefixIcon: Icon(icon, color: odooPrimary),
      border: InputBorder.none,
      enabledBorder: InputBorder.none,
      disabledBorder: InputBorder.none,
      focusedBorder: UnderlineInputBorder(
        borderSide: BorderSide(color: odooPrimary, width: 2),
      ),
    ),
  );

  Widget signIn() => Center(
    child: SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 24, 16, 24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SteamLogo(height: 96),
            const SizedBox(height: 14),
            Text('Hủ tiếu Quận 5', textAlign: TextAlign.center, style: largeTitleStyle),
            Text(
              'Dành cho nhân viên',
              textAlign: TextAlign.center,
              style: TextStyle(color: brandMuted, fontSize: 15),
            ),
            const SizedBox(height: 22),
            AutofillGroup(
              child: GroupedSection(
                children: [
                  field(2, 'Tài khoản', Icons.person_outline),
                  field(3, 'Mật khẩu', Icons.lock_outline),
                ],
              ),
            ),
            GroupedSection(
              children: [
                GroupedRow(
                  icon: Icons.dns_outlined,
                  title: 'Máy chủ',
                  subtitle: showServer ? null : Uri.tryParse(inputs[0].text)?.authority,
                  trailing: Icon(
                    showServer ? Icons.expand_less : Icons.expand_more,
                    color: controlBorder,
                  ),
                  onTap: () => setState(() => showServer = !showServer),
                ),
                if (showServer) ...[
                  field(0, 'Địa chỉ Odoo', Icons.link),
                  field(1, 'Cơ sở dữ liệu', Icons.storage_outlined),
                ],
              ],
            ),
            if (lockable)
              GroupedSection(
                children: [
                  SwitchListTile.adaptive(
                    value: remember,
                    onChanged: busy ? null : (v) => setState(() => remember = v),
                    activeTrackColor: brandFill,
                    title: const Text('Nhớ đăng nhập', style: TextStyle(fontSize: 16)),
                    subtitle: Text(
                      'Lần sau mở bằng Face ID, vân tay hoặc mã khóa máy',
                      style: TextStyle(color: brandMuted, fontSize: 13),
                    ),
                  ),
                ],
              ),
            if (error.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
                child: Text(error, style: TextStyle(color: errorRed)),
              ),
            const SizedBox(height: 12),
            PressScale(
              enabled: !busy,
              child: FilledButton(
                onPressed: busy ? null : login,
                style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
                child: Text(busy ? 'Đang kết nối…' : 'Đăng nhập'),
              ),
            ),
            if (saved != null)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: OutlinedButton.icon(
                  onPressed: busy ? null : reopen,
                  style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(52)),
                  icon: const Icon(Icons.fingerprint),
                  label: const Text('Mở khóa để vào'),
                ),
              ),
          ],
        ),
      ),
    ),
  );
  @override
  Widget build(BuildContext context) {
    if (starting && api == null) {
      return const Scaffold(body: Center(child: SteamLogo(height: 96)));
    }
    if (api == null) return Scaffold(body: SafeArea(child: signIn()));
    return HomeShell(key: ValueKey(api), api: api!, onLogout: logout);
  }
}
