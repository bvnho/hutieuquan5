import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/cupertino.dart' show CupertinoPageTransitionsBuilder;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';

import '../style.dart';

/// Chuyển động dùng chung. Mọi hiệu ứng: ngắt được, không chặn thao tác bấm,
/// và tự đổi thành mờ dần / đứng yên khi máy bật "giảm chuyển động".

bool still(BuildContext context) => MediaQuery.disableAnimationsOf(context);

/// Lò xo không nảy, về chỗ trong khoảng 0,35 giây.
final calmSpring = SpringDescription.withDampingRatio(
  mass: 1,
  stiffness: math.pow(2 * math.pi / .35, 2).toDouble(),
  ratio: 1,
);

/// Vị trí theo đà sau khi nhả tay (đơn vị: phần chiều dài / giây).
double project(double value, double velocity) => value + velocity * .18;

/// Cuộn chạm biên thì cản dần rồi đàn hồi, giống nhau trên hai nền tảng.
class AppScroll extends MaterialScrollBehavior {
  const AppScroll();
  @override
  ScrollPhysics getScrollPhysics(BuildContext context) => const BouncingScrollPhysics();
  @override
  Widget buildOverscrollIndicator(BuildContext context, Widget child, ScrollableDetails details) =>
      child;
}

// ------------------------------------------------------------------ khung chờ
/// Khung xám đúng hình các thẻ trong lúc chờ dữ liệu.
class SkeletonList extends StatelessWidget {
  final int count;
  final EdgeInsets padding;
  const SkeletonList({
    super.key,
    this.count = 6,
    this.padding = const EdgeInsets.fromLTRB(12, 8, 12, 8),
  });

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Đang tải',
    child: _Pulse(
      child: ListView.builder(
        physics: const NeverScrollableScrollPhysics(),
        padding: padding,
        itemCount: count,
        itemBuilder: (_, i) => Container(
          height: 84,
          margin: const EdgeInsets.symmetric(vertical: 5),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(color: brandSurface, borderRadius: BorderRadius.circular(16)),
          child: Row(
            children: [
              const _Bone(width: 40, height: 40, radius: 20),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    FractionallySizedBox(
                      widthFactor: .35 + (i % 3) * .1,
                      child: const _Bone(height: 11),
                    ),
                    const SizedBox(height: 10),
                    FractionallySizedBox(
                      widthFactor: .8 - (i % 3) * .12,
                      child: const _Bone(height: 15),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

/// Khung chờ cho lưới biểu tượng.
class SkeletonGrid extends StatelessWidget {
  const SkeletonGrid({super.key});
  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Đang tải',
    child: _Pulse(
      child: GridView.builder(
        physics: const NeverScrollableScrollPhysics(),
        padding: const EdgeInsets.all(8),
        gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
          maxCrossAxisExtent: 110,
          mainAxisExtent: 112,
        ),
        itemCount: 20,
        itemBuilder: (_, _) => const Column(
          children: [
            SizedBox(height: 6),
            _Bone(width: 52, height: 52, radius: 14),
            SizedBox(height: 10),
            _Bone(width: 56, height: 10),
          ],
        ),
      ),
    ),
  );
}

class _Bone extends StatelessWidget {
  final double? width;
  final double height, radius;
  const _Bone({this.width, required this.height, this.radius = 6});
  @override
  Widget build(BuildContext context) => Container(
    width: width,
    height: height,
    decoration: BoxDecoration(
      color: darkMode ? const Color(0xff33425a) : const Color(0xffdde5ef),
      borderRadius: BorderRadius.circular(radius),
    ),
  );
}

class _Pulse extends StatefulWidget {
  final Widget child;
  const _Pulse({required this.child});
  @override
  State<_Pulse> createState() => _PulseState();
}

class _PulseState extends State<_Pulse> with SingleTickerProviderStateMixin {
  late final c = AnimationController(vsync: this, duration: const Duration(milliseconds: 850));
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (still(context)) {
      c.stop();
    } else if (!c.isAnimating) {
      c.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FadeTransition(
    opacity: Tween(begin: 1.0, end: .55).animate(CurvedAnimation(parent: c, curve: Curves.easeInOut)),
    child: widget.child,
  );
}

/// Nội dung vừa về thì hiện dần, nhích lên rất nhẹ.
class FadeIn extends StatelessWidget {
  final Widget child;
  const FadeIn({super.key, required this.child});
  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(begin: 0, end: 1),
    duration: const Duration(milliseconds: 220),
    curve: Curves.easeOut,
    builder: (context, t, child) => Opacity(
      opacity: t,
      child: Transform.translate(
        offset: Offset(0, still(context) ? 0 : 8 * (1 - t)),
        child: child,
      ),
    ),
    child: child,
  );
}

// ------------------------------------------------------------------ tab, số, nhún
/// Đổi tab: mờ chuyển rất ngắn. Tab mới bấm được ngay, không chờ hiệu ứng.
class FadeIndexedStack extends StatefulWidget {
  final int index;
  final List<Widget> children;
  const FadeIndexedStack({super.key, required this.index, required this.children});
  @override
  State<FadeIndexedStack> createState() => _FadeIndexedStackState();
}

class _FadeIndexedStackState extends State<FadeIndexedStack> with SingleTickerProviderStateMixin {
  late final c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 170),
    value: 1,
  );
  @override
  void didUpdateWidget(FadeIndexedStack old) {
    super.didUpdateWidget(old);
    if (old.index != widget.index) c.forward(from: 0);
  }

  @override
  void dispose() {
    c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FadeTransition(
    opacity: Tween(begin: .35, end: 1.0).animate(CurvedAnimation(parent: c, curve: Curves.easeOut)),
    child: IndexedStack(index: widget.index, children: widget.children),
  );
}

/// Số lăn sang giá trị mới, bắt đầu từ số đang hiện nên đổi liên tục không giật.
class RollingNumber extends StatelessWidget {
  final num value;
  final String Function(num) format;
  final TextStyle? style;
  const RollingNumber(this.value, {super.key, required this.format, this.style});

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(end: value.toDouble()),
    duration: still(context) ? Duration.zero : const Duration(milliseconds: 280),
    curve: Curves.easeOutCubic,
    builder: (_, v, _) => Text(
      format(v == value ? value : v),
      semanticsLabel: format(value),
      style: (style ?? const TextStyle()).copyWith(
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
    ),
  );
}

/// Nhún nhẹ mỗi khi [trigger] đổi.
class Bump extends StatefulWidget {
  final Object trigger;
  final Widget child;
  final double amount;
  const Bump({super.key, required this.trigger, required this.child, this.amount = .035});
  @override
  State<Bump> createState() => _BumpState();
}

class _BumpState extends State<Bump> with SingleTickerProviderStateMixin {
  late final c = AnimationController.unbounded(vsync: this, value: 0);
  static final spring = SpringDescription.withDampingRatio(mass: 1, stiffness: 420, ratio: .5);

  @override
  void didUpdateWidget(Bump old) {
    super.didUpdateWidget(old);
    if (old.trigger != widget.trigger && !still(context)) {
      c.animateWith(SpringSimulation(spring, c.value, 0, 14));
    }
  }

  @override
  void dispose() {
    c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: c,
    builder: (_, child) => Transform.scale(scale: 1 + widget.amount * c.value * 2.4, child: child),
    child: widget.child,
  );
}

/// Biểu tượng tab vừa chọn nảy lên một lần.
class PopIn extends StatelessWidget {
  final Widget child;
  const PopIn({super.key, required this.child});
  @override
  Widget build(BuildContext context) => still(context)
      ? child
      : TweenAnimationBuilder<double>(
          tween: Tween(begin: .78, end: 1),
          duration: const Duration(milliseconds: 320),
          curve: Curves.easeOutBack,
          builder: (_, v, child) => Transform.scale(scale: v, child: child),
          child: child,
        );
}

/// Chấm bay từ [from] tới [to]. Vẽ ở lớp trên, không nhận chạm; bấm liên tục thì nhiều chấm cùng bay.
void flyDot(BuildContext context, Offset from, Offset to) {
  if (still(context)) return;
  final overlay = Overlay.of(context, rootOverlay: true);
  late final OverlayEntry entry;
  entry = OverlayEntry(
    builder: (_) => IgnorePointer(
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: 1),
        duration: const Duration(milliseconds: 430),
        onEnd: () => entry.remove(),
        builder: (_, t, _) {
          final x = Curves.easeIn.transform(t);
          final lift = -70 * math.sin(math.pi * t);
          return Stack(
            children: [
              Positioned(
                left: lerpDouble(from.dx, to.dx, x)! - 9,
                top: lerpDouble(from.dy, to.dy, x)! + lift - 9,
                child: Transform.scale(
                  scale: 1 - .45 * t,
                  child: const DecoratedBox(
                    decoration: BoxDecoration(color: brandFill, shape: BoxShape.circle),
                    child: SizedBox.square(dimension: 18),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    ),
  );
  overlay.insert(entry);
}

/// Dấu tích vẽ dần khi thanh toán xong; máy rung đúng lúc nét vẽ khép lại.
class DrawnCheck extends StatefulWidget {
  final double size;
  const DrawnCheck({super.key, this.size = 64});
  @override
  State<DrawnCheck> createState() => _DrawnCheckState();
}

class _DrawnCheckState extends State<DrawnCheck> with SingleTickerProviderStateMixin {
  late final c = AnimationController(vsync: this, duration: const Duration(milliseconds: 480));
  bool started = false;
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (started) return;
    started = true;
    c.addStatusListener((s) {
      if (s.isCompleted) HapticFeedback.mediumImpact();
    });
    if (still(context)) {
      c.value = 1;
      HapticFeedback.mediumImpact();
    } else {
      c.forward();
    }
  }

  @override
  void dispose() {
    c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Thành công',
    child: Center(
      child: CustomPaint(size: Size.square(widget.size), painter: _CheckPainter(c)),
    ),
  );
}

class _CheckPainter extends CustomPainter {
  final Animation<double> t;
  _CheckPainter(this.t) : super(repaint: t);
  @override
  void paint(Canvas canvas, Size size) {
    final r = size.width / 2, center = size.center(Offset.zero);
    final disc = Curves.easeOutBack.transform((t.value / .5).clamp(0, 1));
    canvas.drawCircle(center, r * disc, Paint()..color = successFill);
    final stroke = Curves.easeOut.transform(((t.value - .35) / .65).clamp(0, 1));
    if (stroke <= 0) return;
    final path = Path()
      ..moveTo(size.width * .29, size.height * .52)
      ..lineTo(size.width * .44, size.height * .67)
      ..lineTo(size.width * .72, size.height * .36);
    final metric = path.computeMetrics().first;
    canvas.drawPath(
      metric.extractPath(0, metric.length * stroke),
      Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = size.width * .09
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(_CheckPainter old) => old.t != t;
}

// ------------------------------------------------------------------ logo
/// Tô hủ tiếu, khói bay lên một lần rồi đứng yên. Hình khớp mobile/tool/tao_bieu_tuong.py.
class SteamLogo extends StatefulWidget {
  final double height;

  /// In trên giấy: đứng yên, luôn màu của nền sáng.
  final bool onPaper;
  const SteamLogo({super.key, this.height = 96, this.onPaper = false});
  @override
  State<SteamLogo> createState() => _SteamLogoState();
}

class _SteamLogoState extends State<SteamLogo> with SingleTickerProviderStateMixin {
  late final c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1500));
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (widget.onPaper || still(context)) {
      c.value = 1;
    } else if (c.value == 0) {
      c.forward();
    }
  }

  @override
  void dispose() {
    c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: Center(
      child: CustomPaint(
        size: Size(widget.height * 260 / 228, widget.height),
        painter: _BowlPainter(c, darkMode && !widget.onPaper),
      ),
    ),
  );
}

class _BowlPainter extends CustomPainter {
  final Animation<double> t;
  final bool dark;
  Color get _edge => dark ? const Color(0xffcfe0f7) : navyInk;
  Color get _steam => dark ? const Color(0xff9bbdff) : brandFill;
  _BowlPainter(this.t, this.dark) : super(repaint: t);

  @override
  void paint(Canvas canvas, Size size) {
    // khung gốc: x 50..310, y 18..246
    canvas.scale(size.width / 260);
    canvas.translate(-50, -18);
    Paint line(Color color, double width) => Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = width
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    for (int i = 0; i < 3; i++) {
      final own = ((t.value - i * .12) / .7).clamp(0.0, 1.0);
      final grow = Curves.easeOutCubic.transform(own);
      if (grow == 0) continue;
      final x = 136.0 + i * 44, top = 100 - 78 * grow;
      final path = Path();
      for (double y = 100; y >= top; y -= 1.5) {
        final sway = 9 * math.sin((y - 22) / 78 * 3 * math.pi + .6 + (1 - own) * 3);
        y == 100 ? path.moveTo(x + sway, y) : path.lineTo(x + sway, y);
      }
      canvas.drawPath(path, line(_steam.withValues(alpha: .25 + .75 * grow), 8));
    }
    canvas.drawArc(const Rect.fromLTRB(62, 52, 298, 238), 0, math.pi, true, Paint()..color = _edge);
    canvas.drawArc(const Rect.fromLTRB(68, 58, 292, 232), 0, math.pi, true, Paint()..color = brandFill);
    for (final y in const [166.0, 184.0, 202.0]) {
      final w = 76 - (y - 166) * .45;
      canvas.drawPath(
        Path()
          ..moveTo(180 - w, y)
          ..quadraticBezierTo(180, y + 18, 180 + w, y),
        line(Colors.white, 6),
      );
    }
    void bar(Rect r, double radius) => canvas.drawRRect(
      RRect.fromRectAndRadius(r, Radius.circular(radius)),
      Paint()..color = _edge,
    );
    bar(const Rect.fromLTRB(140, 230, 220, 246), 6);
    bar(const Rect.fromLTRB(50, 130, 310, 148), 9);
  }

  @override
  bool shouldRepaint(_BowlPainter old) => old.t != t || old.dark != dark;
}

// ------------------------------------------------------------------ chiều sâu
/// Theo dõi sheet đang mở trong một Navigator để trang phía sau lùi lại đúng theo tay kéo.
class DepthObserver extends NavigatorObserver {
  final depth = ValueNotifier<double>(0);
  final _open = <ModalRoute>[];
  Animation<double>? _source;

  void _read() => depth.value = _source?.value ?? 0;
  void _follow() {
    _source?.removeListener(_read);
    _source = _open.lastOrNull?.animation;
    _source?.addListener(_read);
    // đang dựng khung hình thì đợi xong mới báo
    WidgetsBinding.instance.addPostFrameCallback((_) => _read());
  }

  static bool _isSheet(Route? r) => r is ModalBottomSheetRoute || r is SheetPageRoute;

  @override
  void didPush(Route route, Route? previousRoute) {
    if (!_isSheet(route)) return;
    final r = route as ModalRoute;
    _open.add(r);
    _follow();
    // giữ tới khi sheet chạy hết đường về, không cắt giữa chừng
    r.completed.whenComplete(() {
      _open.remove(r);
      _follow();
    });
  }
}

class _Depth extends StatelessWidget {
  final Widget child;
  const _Depth({required this.child});
  @override
  Widget build(BuildContext context) {
    final observer = Navigator.of(context).widget.observers.whereType<DepthObserver>().firstOrNull;
    if (observer == null) return child;
    return ValueListenableBuilder<double>(
      valueListenable: observer.depth,
      child: child,
      builder: (context, v, child) {
        final d = still(context) ? 0.0 : v.clamp(0.0, 1.0);
        return ColoredBox(
          color: navyInk,
          child: Stack(
            fit: StackFit.passthrough,
            children: [
              Transform.scale(
                scale: 1 - .06 * d,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(26 * d),
                  clipBehavior: d == 0 ? Clip.none : Clip.antiAlias,
                  child: child,
                ),
              ),
              // nền trên cùng thành tối: đổi giờ, pin, sóng sang màu trắng
              if (d > .5)
                const Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  height: 60,
                  child: IgnorePointer(
                    child: AnnotatedRegion<SystemUiOverlayStyle>(
                      value: SystemUiOverlayStyle.light,
                      child: SizedBox.expand(),
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

/// Trang trượt ngang kiểu iOS, kèm chiều sâu khi có sheet mở phía trên.
class AppPageTransitions extends CupertinoPageTransitionsBuilder {
  const AppPageTransitions();
  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) => still(context)
      ? FadeTransition(opacity: animation, child: _Depth(child: child))
      : super.buildTransitions(route, context, animation, secondaryAnimation, _Depth(child: child));
}

// ------------------------------------------------------------------ trang điều khiển bằng tay
/// Trang chạy bằng lò xo: nắm lại, đảo chiều lúc nào cũng được, nhả tay thì đi tiếp theo vận tốc ngón tay.
abstract class SpringPageRoute<T> extends PageRoute<T> {
  final double startValue, startVelocity;
  double? _release;
  SpringPageRoute({this.startValue = 0, this.startVelocity = 0});

  @override
  Color? get barrierColor => null;
  @override
  String? get barrierLabel => null;
  @override
  bool get maintainState => true;
  @override
  Duration get transitionDuration => const Duration(milliseconds: 350);
  @override
  bool canTransitionTo(TransitionRoute nextRoute) => nextRoute is PageRoute && nextRoute.opaque;

  @override
  Simulation createSimulation({required bool forward}) {
    final v = _release ?? (forward ? startVelocity : 0);
    _release = null;
    return SpringSimulation(calmSpring, controller!.value, forward ? 1 : 0, v, snapToEnd: true);
  }

  @override
  TickerFuture didPush() {
    controller!.value = startValue;
    return super.didPush();
  }

  bool get canDrag =>
      isCurrent && !isFirst && popDisposition == RoutePopDisposition.pop && !willHandlePopInternally;

  void grab() => controller!.stop();
  void dragBy(double fraction) =>
      controller!.value = (controller!.value + fraction).clamp(0.0, 1.0);

  /// [velocity] dương là mở ra, âm là đóng lại.
  void release(double velocity) {
    _release = velocity;
    if (project(controller!.value, velocity) < .5 && canDrag) {
      navigator!.pop();
    } else {
      controller!.animateWith(createSimulation(forward: true));
    }
  }
}

/// Bắt cử chỉ kéo để đóng một [SpringPageRoute].
class DragToClose extends StatefulWidget {
  final SpringPageRoute route;
  final Axis axis;
  final Widget child;
  const DragToClose({super.key, required this.route, required this.axis, required this.child});
  @override
  State<DragToClose> createState() => _DragToCloseState();
}

class _DragToCloseState extends State<DragToClose> {
  late final DragGestureRecognizer drag;
  bool on = false;
  bool get vertical => widget.axis == Axis.vertical;
  double get extent => vertical ? SheetFrame.travel(context) : MediaQuery.sizeOf(context).width;

  @override
  void initState() {
    super.initState();
    drag = (vertical ? VerticalDragGestureRecognizer() : HorizontalDragGestureRecognizer())
      ..onStart = (_) {
        on = widget.route.canDrag;
        if (on) widget.route.grab();
      }
      ..onUpdate = (d) {
        if (on) widget.route.dragBy(-d.primaryDelta! / extent);
      }
      ..onEnd = ((d) => end(d.primaryVelocity ?? 0))
      ..onCancel = () => end(0);
  }

  void end(double velocity) {
    if (!on) return;
    on = false;
    widget.route.release(-velocity / extent);
  }

  @override
  void dispose() {
    drag.dispose();
    super.dispose();
  }

  // Không được đóng (đang ở trang sâu, đang gửi đơn) thì không tham gia, nhường cử chỉ cho bên dưới.
  @override
  Widget build(BuildContext context) => Listener(
    behavior: HitTestBehavior.translucent,
    onPointerDown: (e) {
      if (widget.route.canDrag) drag.addPointer(e);
    },
    child: widget.child,
  );
}

/// Khung trang dạng sheet cao gần hết màn hình, ở vị trí [t] (0 đóng, 1 mở hết).
class SheetFrame extends StatelessWidget {
  final double t;
  final Widget child;
  const SheetFrame({super.key, required this.t, required this.child});

  static double _gap(BuildContext context) {
    final view = View.of(context);
    return view.padding.top / view.devicePixelRatio + 10;
  }

  /// Quãng đường từ đóng tới mở hết, để sheet dính đúng ngón tay.
  static double travel(BuildContext context) => MediaQuery.sizeOf(context).height - _gap(context);

  @override
  Widget build(BuildContext context) {
    final gap = _gap(context);
    final fade = still(context);
    return Stack(
      children: [
        Positioned.fill(
          child: IgnorePointer(
            child: ColoredBox(color: Colors.black.withValues(alpha: .38 * t.clamp(0, 1))),
          ),
        ),
        Positioned.fill(
          top: gap,
          child: Opacity(
            opacity: fade ? t.clamp(0, 1) : 1,
            child: FractionalTranslation(
              translation: Offset(0, fade ? 0 : 1 - t),
              child: ClipRRect(
                borderRadius: const BorderRadius.vertical(top: Radius.circular(22)),
                child: MediaQuery.removePadding(context: context, removeTop: true, child: child),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Trang kéo lên từ đáy, kéo phần đầu xuống để đóng.
class SheetPageRoute<T> extends SpringPageRoute<T> {
  final WidgetBuilder builder;
  SheetPageRoute({required this.builder, super.startValue, super.startVelocity});
  @override
  bool get opaque => false;
  @override
  Widget buildPage(BuildContext context, Animation<double> a, Animation<double> b) =>
      builder(context);
  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) => AnimatedBuilder(
    animation: animation,
    child: child,
    builder: (_, child) => SheetFrame(t: animation.value, child: child!),
  );
}

/// Trang phóng ra từ biểu tượng vừa bấm; đóng hoặc vuốt mép trái thì thu về đúng chỗ đó.
class ZoomPageRoute<T> extends SpringPageRoute<T> {
  final WidgetBuilder builder;
  final Rect? from;
  final Widget? icon;
  ZoomPageRoute({required this.builder, this.from, this.icon});
  @override
  bool get opaque => true;
  @override
  Widget buildPage(BuildContext context, Animation<double> a, Animation<double> b) =>
      builder(context);

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    final page = Stack(
      children: [
        _Depth(child: child),
        PositionedDirectional(
          start: 0,
          top: 0,
          bottom: 0,
          width: math.max(20, MediaQuery.paddingOf(context).left),
          child: DragToClose(route: this, axis: Axis.horizontal, child: const SizedBox.expand()),
        ),
      ],
    );
    if (still(context)) return FadeTransition(opacity: animation, child: page);
    return LayoutBuilder(
      builder: (context, box) {
        final full = Offset.zero & box.biggest;
        final start =
            from ?? Rect.fromCenter(center: full.center, width: full.width * .86, height: full.height * .86);
        return AnimatedBuilder(
          animation: animation,
          child: page,
          builder: (_, child) {
            final t = animation.value.clamp(0.0, 1.0);
            final r = Rect.lerp(start, full, t)!;
            final shown = (t / .35).clamp(0.0, 1.0);
            return Stack(
              children: [
                Positioned.fill(
                  child: IgnorePointer(
                    child: ColoredBox(color: Colors.black.withValues(alpha: .25 * t)),
                  ),
                ),
                Positioned.fromRect(
                  rect: r,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(14 + 14 * math.sin(math.pi * t) - 14 * t),
                    clipBehavior: t == 1 ? Clip.none : Clip.antiAlias,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        Opacity(
                          opacity: shown,
                          child: OverflowBox(
                            alignment: Alignment.topLeft,
                            minWidth: full.width,
                            maxWidth: full.width,
                            minHeight: full.height,
                            maxHeight: full.height,
                            child: Transform.scale(
                              scale: r.width / full.width,
                              alignment: Alignment.topLeft,
                              child: child,
                            ),
                          ),
                        ),
                        if (icon != null && shown < 1)
                          IgnorePointer(
                            child: Opacity(opacity: 1 - shown, child: FittedBox(child: icon)),
                          ),
                      ],
                    ),
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }
}

/// Khung chữ nhật của một widget trên màn hình.
Rect? globalRect(BuildContext context) {
  final box = context.findRenderObject();
  return box is RenderBox && box.hasSize ? box.localToGlobal(Offset.zero) & box.size : null;
}
