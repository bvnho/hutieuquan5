import 'dart:async';

import 'package:flutter/material.dart';

import '../style.dart';
import 'motion.dart';

OverlayEntry? _shown;

/// Thông báo nhỏ phía trên khi đang ở màn hình khác. Bấm để mở, vuốt lên để bỏ, tự ẩn sau 5 giây.
void showNotice(
  OverlayState overlay, {
  required String title,
  required String body,
  required VoidCallback onTap,
}) {
  _shown?.remove();
  late final OverlayEntry entry;
  void close() {
    if (!identical(_shown, entry)) return;
    _shown = null;
    entry.remove();
  }

  entry = OverlayEntry(
    builder: (_) => _Notice(
      key: UniqueKey(),
      title: title,
      body: body,
      onClose: close,
      onTap: () {
        close();
        onTap();
      },
    ),
  );
  _shown = entry;
  overlay.insert(entry);
}

class _Notice extends StatefulWidget {
  final String title, body;
  final VoidCallback onTap, onClose;
  const _Notice({
    super.key,
    required this.title,
    required this.body,
    required this.onTap,
    required this.onClose,
  });
  @override
  State<_Notice> createState() => _NoticeState();
}

class _NoticeState extends State<_Notice> with SingleTickerProviderStateMixin {
  late final move = AnimationController(vsync: this, duration: const Duration(milliseconds: 260))
    ..forward();
  late final Timer timer = Timer(const Duration(seconds: 5), hide);

  @override
  void initState() {
    super.initState();
    timer;
  }

  Future<void> hide() async {
    await move.reverse().orCancel.catchError((Object _) {});
    if (mounted) widget.onClose();
  }

  @override
  void dispose() {
    timer.cancel();
    move.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final curve = CurvedAnimation(parent: move, curve: Curves.easeOutCubic);
    final card = Dismissible(
      key: const ValueKey('notice'),
      direction: DismissDirection.up,
      onDismissed: (_) => widget.onClose(),
      child: Material(
        color: brandSurface,
        elevation: 6,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: widget.onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
            child: Row(
              children: [
                Icon(Icons.chat_bubble_outline, color: odooPrimary),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        widget.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
                      ),
                      Text(
                        widget.body,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 15, color: brandMuted),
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
    return Positioned(
      top: 0,
      left: 0,
      right: 0,
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 6, 12, 0),
          child: Semantics(
            liveRegion: true,
            child: FadeTransition(
              opacity: curve,
              child: still(context)
                  ? card
                  : SlideTransition(
                      position: Tween(begin: const Offset(0, -.6), end: Offset.zero).animate(curve),
                      child: card,
                    ),
            ),
          ),
        ),
      ),
    );
  }
}
