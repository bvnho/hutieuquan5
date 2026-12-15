import 'dart:async';
import 'package:flutter/material.dart';

/// Only poll the visible route. A modal form keeps its original revision.
mixin LivePage<T extends StatefulWidget> on State<T> {
  late final Timer _timer;
  late final AppLifecycleListener _listener;
  bool _running = false;
  Future<void> refreshVisible();

  Future<void> _tick() async {
    if (!mounted ||
        _running ||
        WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed ||
        ModalRoute.of(context)?.isCurrent != true) {
      return;
    }
    _running = true;
    try {
      await refreshVisible();
    } finally {
      _running = false;
    }
  }

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 15), (_) => _tick());
    _listener = AppLifecycleListener(onResume: _tick);
  }

  @override
  void dispose() {
    _listener.dispose();
    _timer.cancel();
    super.dispose();
  }
}
