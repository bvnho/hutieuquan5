import 'dart:ui' show ImageFilter, lerpDouble;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../style.dart';
import 'motion.dart';

/// Khung giao diện theo cấu trúc iOS, dùng chung cho iPhone và Android.
/// Màu, cỡ chữ, tương phản theo docs/QUY-DINH-UI.md. Màn hình mới dùng lại các thành phần ở đây.

TextStyle get largeTitleStyle => TextStyle(
  fontFamily: appFont,
  color: brandNavy,
  fontSize: 28,
  height: 1.25, // chữ Việt có dấu trên và dưới
  fontWeight: FontWeight.w700,
  letterSpacing: -.4,
);
TextStyle get _barTitleStyle => TextStyle(
  fontFamily: appFont,
  color: brandNavy,
  fontSize: 17,
  height: 1.25,
  fontWeight: FontWeight.w600,
  letterSpacing: -.2,
);
BorderSide get _hairline => BorderSide(color: brandBorder, width: .7);

/// Phông làm riêng cho tiếng Việt, trùng với menu in (giấy phép OFL).
const appFont = 'BeVietnamPro';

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
  const buttonText = TextStyle(fontFamily: appFont, fontSize: 16, fontWeight: FontWeight.w600);
  return ThemeData(
    colorScheme: scheme,
    fontFamily: appFont,
    cupertinoOverrideTheme: CupertinoThemeData(
      textTheme: CupertinoTextThemeData(
        textStyle: TextStyle(fontFamily: appFont, fontSize: 16, color: brandText),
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
      contentTextStyle: const TextStyle(color: Colors.white, fontFamily: appFont),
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
  final NavigationBar bar;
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

/// Trang chính có tiêu đề lớn: thu nhỏ và về giữa theo đúng quãng cuộn của ngón tay.
class LargeTitlePage extends StatelessWidget {
  final String title;
  final String? subtitle;
  final List<Widget> actions, slivers;
  final Future<void> Function()? onRefresh;

  /// Màu phớt ở đầu trang, tan dần vào nền.
  final Color? glow;
  const LargeTitlePage({
    super.key,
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
          delegate: _LargeTitle(title, actions, media.padding.top),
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
                  edgeOffset: media.padding.top + MainTabAppBar.barHeight,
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
  _LargeTitle(this.title, this.actions, this.top);

  static const _small = 46.0;
  @override
  double get maxExtent => top + MainTabAppBar.barHeight;
  @override
  double get minExtent => top + _small;
  @override
  bool shouldRebuild(_LargeTitle old) =>
      old.title != title || old.actions != actions || old.top != top;

  @override
  Widget build(BuildContext context, double shrink, bool overlaps) {
    final t = (shrink / (maxExtent - minExtent)).clamp(0.0, 1.0);
    return Glass(
      strength: t,
      border: Border(bottom: _hairline),
      child: Padding(
        padding: EdgeInsets.only(top: top),
        child: Stack(
          children: [
            Positioned.fill(
              left: lerpDouble(16, 56, t)!,
              right: actions.isEmpty ? lerpDouble(16, 56, t)! : 56,
              child: Align(
                alignment: Alignment.lerp(Alignment.centerLeft, Alignment.center, t)!,
                child: BarTitle(title, style: TextStyle.lerp(largeTitleStyle, _barTitleStyle, t)!),
              ),
            ),
            Positioned(
              right: 4,
              top: 0,
              bottom: 0,
              child: IconTheme.merge(
                data: IconThemeData(color: odooPrimary),
                child: Row(children: actions),
              ),
            ),
          ],
        ),
      ),
    );
  }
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

/// Tiêu đề lớn cố định, cho màn hình thao tác không cuộn cả trang (Bán hàng, Bếp).
class MainTabAppBar extends AppBar {
  static const barHeight = 60.0;
  MainTabAppBar(String label, {super.key, super.actions})
    : super(
        title: BarTitle(label, style: largeTitleStyle),
        toolbarHeight: barHeight,
        titleSpacing: 16,
        centerTitle: false,
        automaticallyImplyLeading: false,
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
