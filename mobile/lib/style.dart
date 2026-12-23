import 'package:flutter/material.dart';

const odooPrimary = Color(0xff71639e);
const successGreen = Color(0xff198754);

class MainTabAppBar extends AppBar {
  MainTabAppBar(String label, {super.key, super.actions})
    : super(
        title: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
        toolbarHeight: kToolbarHeight,
        titleSpacing: 16,
        centerTitle: false,
        backgroundColor: odooPrimary,
        foregroundColor: Colors.white,
        titleTextStyle: const TextStyle(color: Colors.white, fontSize: 22),
        elevation: 0,
        scrolledUnderElevation: 0,
        surfaceTintColor: Colors.transparent,
      );
}

final appBarTextButtonStyle = TextButton.styleFrom(
  foregroundColor: Colors.white,
  disabledForegroundColor: Colors.white70,
);

String money(num n) =>
    '${n.round().toString().replaceAllMapped(RegExp(r'\d(?=(\d{3})+$)'), (m) => "${m[0]}.")} ₫';
