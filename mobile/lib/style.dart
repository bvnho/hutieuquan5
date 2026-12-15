import 'package:flutter/material.dart';

const green = Color(0xff104f42);
String money(num n) =>
    '${n.round().toString().replaceAllMapped(RegExp(r'\d(?=(\d{3})+$)'), (m) => "${m[0]}.")} ₫';
