import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'odoo.dart';
import 'prefs.dart';
import 'app/shell.dart';

import 'style.dart';
import 'ui/appearance.dart';
import 'ui/ios.dart';
import 'ui/motion.dart';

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
  const Shop({super.key});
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
    } catch (e) {
      client?.close();
      error = e is String ? e : 'Kiểm tra địa chỉ Odoo.';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  void logout() {
    api?.close();
    setState(() => api = null);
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
          ],
        ),
      ),
    ),
  );
  @override
  Widget build(BuildContext context) {
    if (api == null) return Scaffold(body: SafeArea(child: signIn()));
    return HomeShell(key: ValueKey(api), api: api!, onLogout: logout);
  }
}
