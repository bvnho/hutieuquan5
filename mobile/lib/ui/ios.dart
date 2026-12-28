import 'dart:math' as math;
import 'dart:ui' show ImageFilter, lerpDouble;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../style.dart';
import 'motion.dart';

/// Khung giao diện theo cấu trúc iOS, dùng chung cho iPhone và Android.
/// Màu, cỡ chữ, tương phản theo docs/QUY-DINH-UI.md. Màn hình mới dùng lại các thành phần ở đây.

TextStyle get largeTitleStyle => TextStyle(
  fontFamily: appFont, fontFamilyFallback: appFontParts,
  color: brandNavy,
  fontSize: 24,
  height: 1.25, // chữ Việt có dấu trên và dưới
  fontWeight: FontWeight.w700,
  letterSpacing: -.4,
);
TextStyle get _barTitleStyle => TextStyle(
  fontFamily: appFont, fontFamilyFallback: appFontParts,
  color: brandNavy,
  fontSize: 17,
  height: 1.25,
  fontWeight: FontWeight.w600,
  letterSpacing: -.2,
);
BorderSide get _hairline => BorderSide(color: brandBorder, width: .7);

/// Phông Inter, cùng bộ với web (giấy phép OFL). Web chia phông thành ba phần, app cũng vậy:
/// chữ có dấu tiếng Việt và ký tự mở rộng nằm ở [appFontParts].
const appFont = 'Inter';
const appFontParts = ['InterViet', 'InterExt'];

/// Dựng theo [darkMode] hiện tại.
ThemeData buildAppTheme() {
  final scheme = ColorScheme.fromSeed(
    seedColor: brandFill,
    brightness: darkMode ? Brightness.dark : Brightness.light,
    primary: odooPrimary,
    onPrimary: darkMode ? navyInk : Colors.white,
    surface: brandSurface,
    onSurface: brandText,
    onSurfaceVariant: brandMuted,
    outline: controlBorder,
    outlineVariant: brandBorder,
    error: errorRed,
    secondaryContainer: brandTint,
    onSecondaryContainer: odooPrimary,
    surfaceTint: Colors.transparent,
  );
  final round = RoundedRectangleBorder(borderRadius: BorderRadius.circular(14));
  const buttonText = TextStyle(fontFamily: appFont, fontFamilyFallback: appFontParts, fontSize: 16, fontWeight: FontWeight.w600);
  return ThemeData(
    colorScheme: scheme,
    fontFamily: appFont, fontFamilyFallback: appFontParts,
    cupertinoOverrideTheme: CupertinoThemeData(
      textTheme: CupertinoTextThemeData(
        textStyle: TextStyle(fontFamily: appFont, fontFamilyFallback: appFontParts, fontSize: 16, color: brandText),
      ),
    ),
    scaffoldBackgroundColor: brandCanvas,
    // Sáng lên ngay khi chạm, không có vòng loang.
    splashFactory: NoSplash.splashFactory,
    highlightColor: darkMode ? const Color(0x1fffffff) : const Color(0x14122746),
    // Trang mới trượt từ phải sang; vuốt từ mép trái để quay lại.
    pageTransitionsTheme: const PageTransitionsTheme(
      builders: {
        TargetPlatform.android: AppPageTransitions(),
        TargetPlatform.iOS: AppPageTransitions(),
      },
    ),
    actionIconTheme: ActionIconThemeData(
      backButtonIconBuilder: (_) => const Icon(Icons.arrow_back_ios_new, size: 21),
    ),
    appBarTheme: AppBarTheme(
      backgroundColor: WidgetStateColor.resolveWith(
        (s) => s.contains(WidgetState.scrolledUnder) ? brandSurface : brandCanvas,
      ),
      foregroundColor: brandNavy,
      iconTheme: IconThemeData(color: odooPrimary),
      actionsIconTheme: IconThemeData(color: odooPrimary),
      titleTextStyle: _barTitleStyle,
      centerTitle: true,
      elevation: 0,
      scrolledUnderElevation: 0,
      surfaceTintColor: Colors.transparent,
      systemOverlayStyle: barStyle,
    ),
    navigationBarTheme: NavigationBarThemeData(
      height: 60,
      backgroundColor: Colors.transparent, // AppTabBar vẽ nền
      elevation: 0,
      indicatorColor: Colors.transparent,
      overlayColor: const WidgetStatePropertyAll(Colors.transparent),
      iconTheme: WidgetStateProperty.resolveWith(
        (s) => IconThemeData(
          size: 26,
          color: s.contains(WidgetState.selected) ? odooPrimary : brandMuted,
        ),
      ),
      labelTextStyle: WidgetStateProperty.resolveWith(
        (s) => TextStyle(
          fontSize: 12,
          overflow: TextOverflow.ellipsis, // tên mục dài vẫn một dòng, không đẩy lệch biểu tượng
          fontWeight: s.contains(WidgetState.selected) ? FontWeight.w700 : FontWeight.w500,
          color: s.contains(WidgetState.selected) ? odooPrimary : brandMuted,
        ),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        shape: round,
        textStyle: buttonText,
        backgroundColor: brandFill,
        foregroundColor: Colors.white,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        shape: round,
        textStyle: buttonText,
        side: BorderSide(color: controlBorder),
      ),
    ),
    floatingActionButtonTheme: const FloatingActionButtonThemeData(
      backgroundColor: brandFill,
      foregroundColor: Colors.white,
      elevation: 3,
    ),
    chipTheme: ChipThemeData(
      shape: StadiumBorder(),
      backgroundColor: brandSurface,
      selectedColor: brandTint,
      side: BorderSide(color: brandBorder),
    ),
    inputDecorationTheme: InputDecorationTheme(
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: controlBorder),
      ),
      filled: true,
      fillColor: brandSurface,
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: brandSurface,
      surfaceTintColor: Colors.transparent,
      showDragHandle: true,
      dragHandleColor: controlBorder,
      dragHandleSize: Size(38, 5),
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: brandSurface,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: navyInk,
      contentTextStyle: const TextStyle(color: Colors.white, fontFamily: appFont, fontFamilyFallback: appFontParts),
      behavior: SnackBarBehavior.floating,
      shape: round,
    ),
    dividerTheme: DividerThemeData(color: brandBorder, thickness: .7),
  );
}

/// Lớp mờ cho thanh nổi trên nội dung cuộn. Người dùng bật tương phản cao thì thành nền đặc.
class Glass extends StatelessWidget {
  final Widget child;
  final Border border;
  final double strength; // 0: trong suốt, 1: đủ mờ
  const Glass({super.key, required this.child, required this.border, this.strength = 1});

  @override
  Widget build(BuildContext context) {
    if (strength <= 0) return child;
    final solid = MediaQuery.highContrastOf(context);
    final box = DecoratedBox(
      decoration: BoxDecoration(
        color: brandSurface.withValues(alpha: solid ? 1 : .86 * strength),
        border: strength == 1 ? border : null,
      ),
      child: child,
    );
    if (solid) return box;
    return ClipRect(
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 18 * strength, sigmaY: 18 * strength),
        child: box,
      ),
    );
  }
}

/// Thanh tab dưới của module: nền đặc, sát đáy.
class AppTabBar extends StatelessWidget {
  final Widget bar;
  const AppTabBar(this.bar, {super.key});

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: brandSurface,
      border: Border(top: _hairline),
    ),
    child: bar,
  );
}

/// Thanh tab kính nổi của màn hình chính, thu gọn khi cuộn xuống (Scaffold phải bật extendBody).
/// Phần chỗ chiếm luôn cố định nên nội dung không nhảy khi thanh co giãn.
class FloatingTabBar extends StatelessWidget {
  final int selected;
  final bool compact;
  final ValueChanged<int> onSelected;
  final List<Widget> destinations;
  const FloatingTabBar({
    super.key,
    required this.selected,
    required this.compact,
    required this.onSelected,
    required this.destinations,
  });

  @override
  Widget build(BuildContext context) {
    final safe = MediaQuery.viewPaddingOf(context).bottom;
    final lift = safe > 14 ? safe - 6 : 12.0;
    final solid = MediaQuery.highContrastOf(context);
    return SizedBox(
      height: 62 + lift + 6,
      child: LayoutBuilder(
        builder: (context, box) => TweenAnimationBuilder<double>(
          tween: Tween(end: compact ? 1 : 0),
          duration: still(context) ? Duration.zero : const Duration(milliseconds: 260),
          curve: Curves.easeOutCubic,
          builder: (context, t, _) {
            final height = lerpDouble(62, 50, t)!;
            final full = box.maxWidth > 560 ? 536.0 : box.maxWidth - 24;
            final radius = BorderRadius.circular(height / 2);
            final bar = DecoratedBox(
              position: DecorationPosition.foreground,
              decoration: BoxDecoration(
                borderRadius: radius,
                border: Border.all(color: solid ? controlBorder : brandBorder, width: .8),
              ),
              child: ColoredBox(
                color: brandSurface.withValues(alpha: solid ? 1 : .84),
                child: MediaQuery.removePadding(
                  context: context,
                  removeBottom: true,
                  child: NavigationBar(
                    height: height,
                    labelBehavior: t > .5
                        ? NavigationDestinationLabelBehavior.alwaysHide
                        : NavigationDestinationLabelBehavior.alwaysShow,
                    selectedIndex: selected,
                    onDestinationSelected: onSelected,
                    destinations: destinations,
                  ),
                ),
              ),
            );
            return Align(
              alignment: Alignment.bottomCenter,
              child: Container(
                width: full * lerpDouble(1, .74, t)!,
                height: height,
                margin: EdgeInsets.only(bottom: lift),
                decoration: BoxDecoration(
                  borderRadius: radius,
                  boxShadow: const [
                    BoxShadow(color: Color(0x290b2345), blurRadius: 24, offset: Offset(0, 8)),
                  ],
                ),
                child: ClipRRect(
                  borderRadius: radius,
                  child: solid
                      ? bar
                      : BackdropFilter(
                          filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
                          child: bar,
                        ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

/// Nội dung thanh trên thay cho tiêu đề lớn (ô tìm ở Ứng dụng, hồ sơ ở Tôi).
/// Cao [max], cuộn thì thu về [min]; `t` chạy từ 0 tới 1 theo quãng cuộn.
class PageBar {
  final double max, min;
  final Widget Function(BuildContext context, double t) builder;
  const PageBar({required this.max, double? min, required this.builder}) : min = min ?? max;
}

/// Trang chính có tiêu đề lớn: thu nhỏ và về giữa theo đúng quãng cuộn của ngón tay.
class LargeTitlePage extends StatelessWidget {
  final String title;
  final String? subtitle;
  final List<Widget> actions, slivers;
  final Future<void> Function()? onRefresh;

  /// Màu phớt ở đầu trang, tan dần vào nền.
  final Color? glow;

  /// Có thì [title] chỉ để trình đọc màn hình đọc, không vẽ ra.
  final PageBar? bar;
  const LargeTitlePage({
    super.key,
    this.bar,
    required this.title,
    required this.slivers,
    this.subtitle,
    this.actions = const [],
    this.onRefresh,
    this.glow,
  });

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final scroll = CustomScrollView(
      physics: const AlwaysScrollableScrollPhysics(),
      slivers: [
        SliverPersistentHeader(
          pinned: true,
          delegate: _LargeTitle(title, actions, media.padding.top, bar),
        ),
        if (subtitle != null)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
              child: Text(
                subtitle!,
                style: TextStyle(color: brandMuted, fontSize: 14),
              ),
            ),
          ),
        ...slivers,
        // chừa chỗ cho thanh tab nổi
        SliverToBoxAdapter(child: SizedBox(height: media.padding.bottom + 20)),
      ],
    );
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: barStyle,
      child: Scaffold(
        body: AnimatedContainer(
          duration: const Duration(milliseconds: 600),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [glow ?? brandCanvas, brandCanvas],
              stops: const [0, .42],
            ),
          ),
          child: onRefresh == null
              ? scroll
              : RefreshIndicator.adaptive(
                  onRefresh: onRefresh!,
                  edgeOffset: media.padding.top + (bar?.max ?? MainTabAppBar.barHeight),
                  child: scroll,
                ),
        ),
      ),
    );
  }
}

class _LargeTitle extends SliverPersistentHeaderDelegate {
  final String title;
  final List<Widget> actions;
  final double top;
  final bool dark = darkMode; // màu chữ đọc từ darkMode, đổi sáng/tối phải vẽ lại
  final PageBar? bar;
  _LargeTitle(this.title, this.actions, this.top, this.bar);

  @override
  double get maxExtent => top + (bar?.max ?? MainTabAppBar.barHeight);
  @override
  double get minExtent => top + (bar?.min ?? MainTabAppBar.rowHeight);
  @override
  bool shouldRebuild(_LargeTitle old) =>
      old.title != title || old.bar != bar || old.actions != actions || old.top != top || old.dark != dark;

  @override
  Widget build(BuildContext context, double shrink, bool overlaps) {
    final room = maxExtent - minExtent;
    final t = (shrink / (room > 0 ? room : 24)).clamp(0.0, 1.0);
    return Glass(
      strength: t,
      border: Border(bottom: _hairline),
      child: Padding(
        padding: EdgeInsets.only(top: top),
        child: bar == null
            ? _HomeHeader(title: title, actions: actions, t: t)
            : Semantics(
                container: true,
                explicitChildNodes: true,
                label: title,
                child: SizedBox.expand(child: bar!.builder(context, t)),
              ),
      ),
    );
  }
}

/// Thông tin cho hàng trên của các tab chính: chi nhánh đang làm việc và người đăng nhập.
/// Đặt một lần ở khung app, mọi tab tự lấy.
class HomeBar extends InheritedWidget {
  final String branch, user;

  /// Có từ hai chi nhánh trở lên thì bấm để đổi.
  final VoidCallback? onBranch;
  final VoidCallback? onProfile;
  const HomeBar({
    super.key,
    this.branch = '',
    this.user = '',
    this.onBranch,
    this.onProfile,
    required super.child,
  });

  static HomeBar? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<HomeBar>();

  /// "Chi nhánh Quận 8" -> "Quận 8": có biểu tượng địa điểm nên không cần lặp chữ.
  String get shortBranch => shorten(branch);
  static String shorten(String branch) =>
      branch.replaceFirst(RegExp(r'^chi nhánh\s+', caseSensitive: false), '').trim();

  @override
  bool updateShouldNotify(HomeBar old) =>
      old.branch != branch ||
      old.user != user ||
      (old.onBranch == null) != (onBranch == null) ||
      (old.onProfile == null) != (onProfile == null);
}

/// Đầu trang của tab chính. [t] = 0: ô chi nhánh ở hàng trên, tiêu đề ngay dưới;
/// [t] = 1: tiêu đề nhỏ nằm giữa hàng trên, ô chi nhánh nhường chỗ.
class _HomeHeader extends StatelessWidget {
  final String title;
  final List<Widget> actions;
  final double t;
  const _HomeHeader({required this.title, required this.actions, this.t = 0});

  @override
  Widget build(BuildContext context) {
    final bar = HomeBar.of(context);
    final right = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        ...actions,
        if (bar != null && bar.onProfile != null)
          IconButton(
            tooltip: 'Tài khoản của tôi',
            onPressed: bar.onProfile,
            style: IconButton.styleFrom(backgroundColor: brandFill, foregroundColor: Colors.white),
            icon: Text(
              bar.user.isEmpty ? '?' : bar.user.characters.first.toUpperCase(),
              textScaler: TextScaler.noScaling,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 14,
                height: 1,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
      ],
    );
    final chip = (1 - t * 2).clamp(0.0, 1.0);
    return IconButtonTheme(
      data: IconButtonThemeData(
        style: IconButton.styleFrom(
          foregroundColor: odooPrimary,
          disabledForegroundColor: brandMuted,
          backgroundColor: brandTint,
          disabledBackgroundColor: brandTint,
          fixedSize: const Size.square(36),
          minimumSize: const Size.square(36),
          padding: EdgeInsets.zero,
          iconSize: 20,
        ),
      ),
      child: Stack(
        children: [
          Positioned(
            left: 12,
            right: 8,
            top: 0,
            height: MainTabAppBar.rowHeight,
            child: Row(
              children: [
                Expanded(
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: bar == null || bar.shortBranch.isEmpty || chip == 0
                        ? null
                        : Opacity(
                            opacity: chip,
                            child: _BranchChip(bar.shortBranch, onTap: bar.onBranch),
                          ),
                  ),
                ),
                right,
              ],
            ),
          ),
          Positioned(
            left: lerpDouble(16, 104, t)!,
            right: lerpDouble(16, 104, t)!,
            top: lerpDouble(MainTabAppBar.rowHeight, 0, t)!,
            height: lerpDouble(MainTabAppBar.titleHeight, MainTabAppBar.rowHeight, t)!,
            child: IgnorePointer(
              child: Align(
                alignment: Alignment.lerp(Alignment.centerLeft, Alignment.center, t)!,
                child: BarTitle(title, style: TextStyle.lerp(largeTitleStyle, _barTitleStyle, t)!),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Thanh trên của Ứng dụng: ô tìm và chi nhánh chung một hàng, luôn ở lại khi cuộn.
class SearchBarRow extends StatelessWidget {
  static const height = 56.0;
  final String hint;
  final ValueChanged<String> onChanged;
  const SearchBarRow({super.key, required this.hint, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final bar = HomeBar.of(context);
    OutlineInputBorder edge(Color color, double width) => OutlineInputBorder(
      borderRadius: BorderRadius.circular(22),
      borderSide: BorderSide(color: color, width: width),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Row(
        children: [
          Expanded(
            child: SizedBox(
              height: 44,
              child: MediaQuery.withClampedTextScaling(
                maxScaleFactor: 1.4,
                child: TextField(
                  onChanged: onChanged,
                  textInputAction: TextInputAction.search,
                  textAlignVertical: TextAlignVertical.center,
                  decoration: InputDecoration(
                    hintText: hint,
                    prefixIcon: const Icon(Icons.search, size: 22),
                    filled: true,
                    fillColor: brandSurface,
                    contentPadding: const EdgeInsets.only(right: 14),
                    border: edge(controlBorder, 1),
                    enabledBorder: edge(controlBorder, 1),
                    focusedBorder: edge(odooPrimary, 1.6),
                  ),
                ),
              ),
            ),
          ),
          if (bar != null && bar.shortBranch.isNotEmpty) ...[
            const SizedBox(width: 8),
            ConstrainedBox(
              constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * .4),
              child: _BranchChip(bar.shortBranch, onTap: bar.onBranch),
            ),
          ],
        ],
      ),
    );
  }
}

/// Thanh trên của Tôi: ảnh chữ, tên, vai trò; cuộn thì còn ảnh chữ nhỏ và tên.
class ProfileBar extends StatelessWidget {
  final String name, detail;
  final double t;
  const ProfileBar({super.key, required this.name, required this.detail, this.t = 0});

  static TextScaler _scaler(BuildContext context) =>
      MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.6);

  /// Đủ cao cho hai dòng chữ theo cỡ chữ của máy.
  static double heightOf(BuildContext context) {
    final scaler = _scaler(context);
    return math.max(68, 16 + scaler.scale(20) * 1.3 + scaler.scale(14) * 1.4);
  }

  @override
  Widget build(BuildContext context) {
    final scaler = _scaler(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Row(
        children: [
          CircleAvatar(
            radius: lerpDouble(24, 15, t),
            backgroundColor: brandFill,
            child: Text(
              name.isEmpty ? '?' : name.characters.first.toUpperCase(),
              textScaler: TextScaler.noScaling,
              style: TextStyle(
                color: Colors.white,
                fontSize: lerpDouble(20, 14, t),
                height: 1,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          SizedBox(width: lerpDouble(12, 10, t)),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Semantics(
                  header: true,
                  child: Text(
                    name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textScaler: TextScaler.linear(
                      math.min(scaler.scale(1), lerpDouble(1.6, 1.25, t)!),
                    ),
                    style: TextStyle.lerp(
                      largeTitleStyle.copyWith(fontSize: 20, height: 1.3),
                      _barTitleStyle.copyWith(height: 1.3),
                      t,
                    ),
                  ),
                ),
                if (t < 1)
                  ClipRect(
                    child: Align(
                      alignment: Alignment.topLeft,
                      heightFactor: 1 - t,
                      child: Opacity(
                        opacity: (1 - t * 2).clamp(0, 1),
                        child: Text(
                          detail,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textScaler: scaler,
                          style: TextStyle(
                            color: brandMuted,
                            fontSize: 14,
                            height: 1.4,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _BranchChip extends StatelessWidget {
  final String name;
  final VoidCallback? onTap;
  const _BranchChip(this.name, {this.onTap});

  @override
  Widget build(BuildContext context) => Semantics(
    button: onTap != null,
    label: onTap == null ? 'Chi nhánh $name' : 'Chi nhánh $name, bấm để đổi',
    excludeSemantics: true,
    onTap: onTap,
    child: PressScale(
      enabled: onTap != null,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: SizedBox(
          height: MainTabAppBar.rowHeight, // vùng chạm đủ 48 dù ô chỉ cao 34
          child: Center(
            widthFactor: 1,
            child: Container(
              constraints: const BoxConstraints(minHeight: 34),
              padding: const EdgeInsets.symmetric(horizontal: 11),
              decoration: BoxDecoration(
                color: brandTint,
                borderRadius: BorderRadius.circular(17),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.location_on_outlined, size: 17, color: odooPrimary),
                  const SizedBox(width: 5),
                  Flexible(
                    child: Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.25),
                      style: TextStyle(color: odooPrimary, fontSize: 14, fontWeight: FontWeight.w600),
                    ),
                  ),
                  if (onTap != null) Icon(Icons.expand_more, size: 18, color: odooPrimary),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

/// Chữ tiêu đề: vẫn lớn theo cỡ chữ hệ thống nhưng có trần để không tràn thanh.
class BarTitle extends StatelessWidget {
  final String text;
  final TextStyle style;
  const BarTitle(this.text, {super.key, required this.style});
  @override
  Widget build(BuildContext context) => Semantics(
    header: true,
    child: Text(
      text,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.25),
      style: style,
    ),
  );
}

/// Đầu trang cố định, cho màn hình thao tác không cuộn cả trang (Bán hàng, Bếp).
class MainTabAppBar extends StatelessWidget implements PreferredSizeWidget {
  static const rowHeight = 48.0, titleHeight = 40.0;
  static const barHeight = rowHeight + titleHeight;
  final String label;
  final List<Widget> actions;
  const MainTabAppBar(this.label, {super.key, this.actions = const []});

  @override
  Size get preferredSize => const Size.fromHeight(barHeight);

  @override
  Widget build(BuildContext context) => AnnotatedRegion<SystemUiOverlayStyle>(
    value: barStyle,
    child: ColoredBox(
      color: brandCanvas,
      child: SafeArea(
        bottom: false,
        child: _HomeHeader(title: label, actions: actions),
      ),
    ),
  );
}

/// Nhóm dòng kiểu Cài đặt: thẻ trắng bo góc, vạch ngăn thụt vào.
class GroupedSection extends StatelessWidget {
  final String? header;
  final List<Widget> children;
  final double indent;
  const GroupedSection({super.key, this.header, required this.children, this.indent = 56});

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (header != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 7),
            child: Text(
              header!,
              style: TextStyle(color: brandMuted, fontSize: 14, fontWeight: FontWeight.w600),
            ),
          ),
        Material(
          color: brandSurface,
          clipBehavior: Clip.antiAlias,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: _hairline,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (int i = 0; i < children.length; i++) ...[
                if (i > 0) Divider(height: .7, indent: indent),
                children[i],
              ],
            ],
          ),
        ),
      ],
    ),
  );
}

/// Một dòng trong [GroupedSection], cao tối thiểu 48 để dễ chạm.
class GroupedRow extends StatelessWidget {
  final IconData? icon;
  final String title;
  final String? subtitle;
  final Widget? trailing;
  final Color? color;
  final VoidCallback? onTap;
  const GroupedRow({
    super.key,
    this.icon,
    required this.title,
    this.subtitle,
    this.trailing,
    this.color,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    child: ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 50),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
        child: Row(
          children: [
            if (icon != null) ...[
              Icon(icon, color: color ?? odooPrimary, size: 24),
              const SizedBox(width: 16),
            ],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: TextStyle(fontSize: 16, color: color ?? brandText)),
                  if (subtitle != null)
                    Text(subtitle!, style: TextStyle(fontSize: 13, color: brandMuted)),
                ],
              ),
            ),
            if (trailing != null)
              trailing!
            else if (onTap != null && color == null)
              Icon(Icons.chevron_right, color: controlBorder, size: 22),
          ],
        ),
      ),
    ),
  );
}

/// Thanh chọn phần có con trượt kéo được.
class SlidingSegments extends StatelessWidget {
  final List<String> labels;
  final int selected;
  final ValueChanged<int> onChanged;
  const SlidingSegments({
    super.key,
    required this.labels,
    required this.selected,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) => SizedBox(
    width: double.infinity,
    child: CupertinoSlidingSegmentedControl<int>(
      groupValue: selected,
      backgroundColor: brandSunken,
      thumbColor: darkMode ? brandTint : Colors.white,
      padding: const EdgeInsets.all(3),
      onValueChanged: (v) {
        if (v != null) onChanged(v);
      },
      children: {
        for (int i = 0; i < labels.length; i++)
          i: Padding(
            padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 4),
            child: Text(
              labels[i],
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 14,
                fontWeight: i == selected ? FontWeight.w700 : FontWeight.w500,
                color: i == selected ? odooPrimary : brandText,
              ),
            ),
          ),
      },
    ),
  );
}

/// Thu nhẹ ngay khi chạm; kéo đi (cuộn) thì trả về. Không giữ cử chỉ nên không làm chậm thao tác bấm.
class PressScale extends StatefulWidget {
  final Widget child;
  final bool enabled;
  const PressScale({super.key, required this.child, this.enabled = true});
  @override
  State<PressScale> createState() => _PressScaleState();
}

class _PressScaleState extends State<PressScale> {
  Offset? start;
  void _set(Offset? at) {
    if ((start == null) != (at == null)) setState(() => start = at);
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled || MediaQuery.disableAnimationsOf(context)) return widget.child;
    return Listener(
      onPointerDown: (e) => _set(e.position),
      onPointerMove: (e) {
        if (start != null && (e.position - start!).distance > 10) _set(null);
      },
      onPointerUp: (_) => _set(null),
      onPointerCancel: (_) => _set(null),
      child: AnimatedScale(
        scale: start == null ? 1 : .97,
        duration: const Duration(milliseconds: 100),
        curve: Curves.easeOut,
        child: widget.child,
      ),
    );
  }
}
