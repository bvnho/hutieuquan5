import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

/// Mở camera quét mã vạch/QR, trả về chuỗi mã (null nếu bỏ qua).
Future<String?> scanBarcode(BuildContext context) => Navigator.of(context, rootNavigator: true).push<String>(
  MaterialPageRoute(fullscreenDialog: true, builder: (_) => const _ScannerPage()),
);

class _ScannerPage extends StatefulWidget {
  const _ScannerPage();
  @override
  State<_ScannerPage> createState() => _ScannerPageState();
}

class _ScannerPageState extends State<_ScannerPage> {
  final controller = MobileScannerController(detectionSpeed: DetectionSpeed.noDuplicates);
  bool done = false;

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Colors.black,
    appBar: AppBar(
      title: const Text('Quét mã'),
      actions: [
        IconButton(onPressed: () => controller.toggleTorch(), icon: const Icon(Icons.flash_on)),
      ],
    ),
    body: Stack(
      children: [
        MobileScanner(
          controller: controller,
          errorBuilder: (_, error) => Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Text(
                'Không mở được camera (${error.errorCode.name}). Hãy cấp quyền camera cho app hoặc nhập mã bằng tay.',
                style: const TextStyle(color: Colors.white),
                textAlign: TextAlign.center,
              ),
            ),
          ),
          onDetect: (capture) {
            final code = capture.barcodes.map((b) => b.rawValue).whereType<String>().firstOrNull;
            if (code == null || done) return;
            done = true;
            Navigator.pop(context, code);
          },
        ),
        Center(
          child: Container(
            width: 260,
            height: 160,
            decoration: BoxDecoration(
              border: Border.all(color: Colors.white, width: 2),
              borderRadius: BorderRadius.circular(12),
            ),
          ),
        ),
      ],
    ),
  );
}

/// Ô nhập mã: gõ tay (hoặc máy quét bàn phím) + nút camera.
class ScanField extends StatefulWidget {
  final ValueChanged<String> onCode;
  final String hint;
  const ScanField({super.key, required this.onCode, this.hint = 'Quét hoặc nhập mã vạch'});
  @override
  State<ScanField> createState() => _ScanFieldState();
}

class _ScanFieldState extends State<ScanField> {
  final input = TextEditingController();
  @override
  void dispose() {
    input.dispose();
    super.dispose();
  }

  void submit(String v) {
    final code = v.trim();
    if (code.isEmpty) return;
    input.clear();
    widget.onCode(code);
  }

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(
        child: TextField(
          controller: input,
          textInputAction: TextInputAction.done,
          onSubmitted: submit,
          decoration: InputDecoration(isDense: true, prefixIcon: const Icon(Icons.qr_code), hintText: widget.hint),
        ),
      ),
      const SizedBox(width: 8),
      IconButton.filled(
        tooltip: 'Quét bằng camera',
        onPressed: () async {
          final code = await scanBarcode(context);
          if (code != null) submit(code);
        },
        icon: const Icon(Icons.camera_alt_outlined),
      ),
    ],
  );
}
