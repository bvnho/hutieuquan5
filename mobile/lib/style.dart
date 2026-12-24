import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show SystemUiOverlayStyle;

// Bảng màu theo docs/QUY-DINH-UI.md (web: palette.scss, cả nền sáng và nền tối).
// Đổi màu thương hiệu ở đây, không ghi mã màu rải rác.

/// Đang ở nền tối. Chỉ AppRoot (lib/ui/appearance.dart) được đổi.
bool darkMode = false;
Color _pick(int light, int dark) => Color(darkMode ? dark : light);

// Chữ, biểu tượng, nền: tự đổi theo sáng / tối.
Color get odooPrimary => _pick(0xff1253cc, 0xff9bbdff); // --ht-blue: liên kết, mục đang chọn
Color get brandNavy => _pick(0xff0b2345, 0xffedf3ff); // tiêu đề
Color get brandText => _pick(0xff122746, 0xffedf3ff); // --ht-text
Color get brandMuted => _pick(0xff506480, 0xffb0c7e5); // --ht-muted
Color get brandSurface => _pick(0xffffffff, 0xff202b3c); // --ht-header: thẻ, thanh
Color get brandCanvas => _pick(0xfff4f7fb, 0xff141b28); // --ht-canvas
Color get brandSunken => _pick(0xffe3eaf3, 0xff0f1520); // rãnh thanh chọn
Color get brandTint => _pick(0xffeaf2ff, 0xff293f62); // --ht-hover
Color get brandBorder => _pick(0xffdfe6ef, 0xff36465d); // --ht-border
Color get controlBorder => _pick(0xff7285a1, 0xff8096b5); // --ht-control-border
Color get successGreen => _pick(0xff157347, 0xff7ddba8);
Color get warnOrange => _pick(0xffb54708, 0xfff6b26b);
Color get errorRed => _pick(0xffb3261e, 0xffffaaa3);

// Nền nút có chữ trắng và mảng màu cố định: giống nhau ở cả hai chế độ.
const brandFill = Color(0xff1253cc); // --ht-primary
const navyInk = Color(0xff0b2345); // --ht-navy
const successFill = Color(0xff157347);
const warnFill = Color(0xffb54708);
const errorFill = Color(0xffb3261e);

/// Màu giờ, pin, sóng trên cùng.
SystemUiOverlayStyle get barStyle =>
    darkMode ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark;

ButtonStyle get appBarTextButtonStyle => TextButton.styleFrom(
  foregroundColor: odooPrimary,
  disabledForegroundColor: brandMuted,
);

String money(num n) =>
    '${n.round().toString().replaceAllMapped(RegExp(r'\d(?=(\d{3})+$)'), (m) => "${m[0]}.")} ₫';
