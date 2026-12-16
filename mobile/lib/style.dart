import 'package:flutter/material.dart';

const odooPrimary = Color(0xff71639e);
const successGreen = Color(0xff198754);

final appBarTextButtonStyle = TextButton.styleFrom(
  foregroundColor: Colors.white,
  disabledForegroundColor: Colors.white70,
);

String money(num n) =>
    '${n.round().toString().replaceAllMapped(RegExp(r'\d(?=(\d{3})+$)'), (m) => "${m[0]}.")} ₫';
