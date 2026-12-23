import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'odoo.dart';
import 'app/shell.dart';

import 'style.dart';

void main() => runApp(
  MaterialApp(
    debugShowCheckedModeBanner: false,
    locale: const Locale('vi'),
    supportedLocales: const [Locale('vi')],
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    theme: ThemeData(
      colorScheme: ColorScheme.fromSeed(
        seedColor: odooPrimary,
        primary: odooPrimary,
        surface: Colors.white,
      ),
      scaffoldBackgroundColor: const Color(0xfff6f7f9),
      appBarTheme: const AppBarTheme(
        backgroundColor: odooPrimary,
        foregroundColor: Colors.white,
      ),
      inputDecorationTheme: InputDecorationTheme(
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(6)),
        filled: true,
        fillColor: Colors.white,
      ),
    ),
    home: const Shop(),
  ),
);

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

  Widget signIn() => Center(
    child: SingleChildScrollView(
      padding: const EdgeInsets.all(26),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 400),
        child: Column(
          children: [
            Image.asset('logo.png', height: 108),
            const Text(
              'Hủ tiếu Quận 5',
              style: TextStyle(
                fontSize: 29,
                fontWeight: FontWeight.bold,
                color: odooPrimary,
              ),
            ),
            const Padding(
              padding: EdgeInsets.only(bottom: 26),
              child: Text('Dành cho nhân viên'),
            ),
            for (int i = 0; i < 4; i++)
              Padding(
                padding: const EdgeInsets.only(bottom: 14),
                child: TextField(
                  controller: inputs[i],
                  enabled: !busy,
                  autocorrect: false,
                  obscureText: i == 3,
                  textInputAction: i == 3
                      ? TextInputAction.done
                      : TextInputAction.next,
                  onSubmitted: i == 3 ? (_) => login() : null,
                  decoration: InputDecoration(
                    labelText: [
                      'Máy chủ Odoo',
                      'Cơ sở dữ liệu',
                      'Tài khoản',
                      'Mật khẩu',
                    ][i],
                  ),
                ),
              ),
            if (error.isNotEmpty)
              Text(error, style: const TextStyle(color: Colors.red)),
            FilledButton(
              onPressed: busy ? null : login,
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(52),
                backgroundColor: odooPrimary,
              ),
              child: Text(busy ? 'Đang kết nối…' : 'Đăng nhập'),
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
