import 'package:flutter/material.dart';

import '../prefs.dart';
import '../style.dart';
import 'ios.dart';
import 'motion.dart';

/// Gốc của app: chọn sáng / tối theo máy hoặc theo người dùng, đổi ngay mà không mất màn hình đang mở.
class AppRoot extends StatefulWidget {
  final Widget home;
  final Iterable<LocalizationsDelegate<dynamic>>? localizations;
  final Locale? locale;
  const AppRoot({super.key, required this.home, this.localizations, this.locale});

  /// 'system', 'light', 'dark'
  static void choose(String mode) {
    Prefs.instance.appearance = mode;
    _changed.value++;
  }

  static final _changed = ValueNotifier(0);

  @override
  State<AppRoot> createState() => _AppRootState();
}

class _AppRootState extends State<AppRoot> with WidgetsBindingObserver {
  final depth = DepthObserver();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    AppRoot._changed.addListener(update);
    darkMode = wanted;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    AppRoot._changed.removeListener(update);
    super.dispose();
  }

  bool get wanted => switch (Prefs.instance.appearance) {
    'dark' => true,
    'light' => false,
    _ => WidgetsBinding.instance.platformDispatcher.platformBrightness == Brightness.dark,
  };

  @override
  void didChangePlatformBrightness() => update();

  void update() {
    if (!mounted || darkMode == wanted) return;
    darkMode = wanted;
    // Màu đọc trực tiếp từ style.dart nên phải vẽ lại mọi widget; trạng thái màn hình vẫn giữ nguyên.
    void redraw(Element e) {
      e.markNeedsBuild();
      e.visitChildren(redraw);
    }

    setState(() {});
    context.visitChildElements(redraw);
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    debugShowCheckedModeBanner: false,
    locale: widget.locale,
    supportedLocales: [widget.locale ?? const Locale('en', 'US')],
    localizationsDelegates: widget.localizations,
    theme: buildAppTheme(),
    themeAnimationDuration: Duration.zero,
    scrollBehavior: const AppScroll(),
    navigatorObservers: [depth],
    home: widget.home,
  );
}
