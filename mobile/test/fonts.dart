import 'dart:io';

import 'package:flutter/services.dart';
import 'package:hutieu_mobile/ui/ios.dart';

/// Nạp phông thật để đo tràn chữ và tương phản đúng như trên máy.
Future<void> loadAppFonts() async {
  for (final (family, file) in [(appFont, 'Inter'), ...appFontParts.map((f) => (f, f))]) {
    final loader = FontLoader(family)
      ..addFont(File('assets/fonts/$file.ttf').readAsBytes().then((b) => ByteData.sublistView(b)));
    await loader.load();
  }
}
