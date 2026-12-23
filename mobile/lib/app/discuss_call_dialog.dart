import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';

import 'discuss_calls.dart';

class DiscussCallDialog extends StatefulWidget {
  const DiscussCallDialog({super.key, required this.calls, required this.call});

  final DiscussCalls calls;
  final DiscussCall call;

  @override
  State<DiscussCallDialog> createState() => _DiscussCallDialogState();
}

class _DiscussCallDialogState extends State<DiscussCallDialog> {
  bool _showFullScreen = false;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.calls,
    builder: (context, _) {
      final calls = widget.calls;
      final call = widget.call;
      if (call.phase == DiscussCallPhase.incoming) {
        return PopScope(
          canPop: false,
          child: SafeArea(
            child: _IncomingCallDialog(
              name: call.name,
              onDecline: () => calls.hangUp(call),
              onAnswer: () => calls.answer(call),
              onAnswerVideo: () => calls.answer(call, video: true),
            ),
          ),
        );
      }
      final (heading, message) = switch (call.phase) {
        DiscussCallPhase.incoming => ('Cuộc gọi đến', ''),
        DiscussCallPhase.preparing => (
          'Đang chuẩn bị',
          call.videoRequested ? 'Đang mở camera và micrô' : 'Đang mở micrô',
        ),
        DiscussCallPhase.waiting => (
          call.peerJoined ? 'Đang kết nối' : 'Đang gọi…',
          call.peerJoined ? 'Đang kết nối hai thiết bị' : 'Đang chờ trả lời',
        ),
        DiscussCallPhase.connected => ('Đang gọi', 'Thảo luận'),
        DiscussCallPhase.ended => ('Cuộc gọi đã kết thúc', call.status),
      };
      final local = call.localVideo;
      final remote = call.remoteVideo;
      if (call.phase == DiscussCallPhase.connected &&
          (call.videoRequested || local != null || remote != null)) {
        _showFullScreen = true;
      }
      final showVideo = _showFullScreen && call.phase != DiscussCallPhase.ended;
      final actions = [
        if (call.phase == DiscussCallPhase.ended)
          TextButton(
            onPressed: () => calls.dismiss(call),
            child: const Text('Đóng'),
          )
        else ...[
          if (call.phase == DiscussCallPhase.connected)
            IconButton.outlined(
              style: showVideo ? _videoControlStyle : null,
              tooltip: call.muted ? 'Bật micrô' : 'Tắt micrô',
              onPressed: () => calls.toggleMute(call),
              icon: Icon(call.muted ? Icons.mic_off : Icons.mic),
            ),
          if (call.phase == DiscussCallPhase.connected && call.videoRequested)
            IconButton.outlined(
              style: showVideo ? _videoControlStyle : null,
              tooltip: call.cameraOn ? 'Tắt camera' : 'Bật camera',
              onPressed: () => calls.toggleCamera(call),
              icon: Icon(call.cameraOn ? Icons.videocam : Icons.videocam_off),
            ),
          FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.error,
              foregroundColor: Theme.of(context).colorScheme.onError,
            ),
            onPressed: () => calls.hangUp(call),
            icon: const Icon(Icons.call_end),
            label: const Text('Kết thúc'),
          ),
        ],
      ];
      return PopScope(
        canPop: call.phase == DiscussCallPhase.ended,
        child: showVideo
            ? _FullScreenVideo(
                name: call.name,
                status: heading,
                waiting: call.phase == DiscussCallPhase.waiting,
                local: local,
                remote: remote,
                actions: actions,
              )
            : SafeArea(
                child: AlertDialog(
                  icon: const Icon(Icons.call_outlined),
                  title: Text(heading),
                  content: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        call.name,
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                      const SizedBox(height: 8),
                      Text(message, textAlign: TextAlign.center),
                      if (call.phase == DiscussCallPhase.preparing ||
                          call.phase == DiscussCallPhase.waiting) ...[
                        const SizedBox(height: 20),
                        const LinearProgressIndicator(
                          borderRadius: BorderRadius.all(Radius.circular(8)),
                        ),
                      ],
                    ],
                  ),
                  actionsAlignment: MainAxisAlignment.center,
                  actions: actions,
                ),
              ),
      );
    },
  );
}

final _videoControlStyle = IconButton.styleFrom(
  foregroundColor: Colors.white,
  backgroundColor: Colors.black54,
  side: const BorderSide(color: Colors.white54),
  minimumSize: const Size.square(48),
);

class _IncomingCallDialog extends StatelessWidget {
  const _IncomingCallDialog({
    required this.name,
    required this.onDecline,
    required this.onAnswer,
    required this.onAnswerVideo,
  });

  final String name;
  final VoidCallback onDecline, onAnswer, onAnswerVideo;

  String get initials {
    final parts = name.split(RegExp(r'\s+')).where((part) => part.isNotEmpty);
    return parts
        .skip(parts.length > 1 ? parts.length - 2 : 0)
        .map((part) => part.characters.first.toUpperCase())
        .join();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Dialog(
      backgroundColor: colors.surface,
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 360),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 26, 16, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Cuộc gọi đến',
                style: theme.textTheme.labelLarge?.copyWith(
                  color: colors.primary,
                ),
              ),
              const SizedBox(height: 18),
              CircleAvatar(
                radius: 38,
                backgroundColor: colors.primaryContainer,
                foregroundColor: colors.onPrimaryContainer,
                child: Text(
                  initials,
                  style: theme.textTheme.headlineSmall?.copyWith(
                    color: colors.onPrimaryContainer,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Text(
                name,
                textAlign: TextAlign.center,
                style: theme.textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Thảo luận',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 28),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: _IncomingAction(
                      label: 'Từ chối',
                      icon: Icons.call_end,
                      background: colors.errorContainer,
                      foreground: colors.onErrorContainer,
                      onPressed: onDecline,
                    ),
                  ),
                  Expanded(
                    child: _IncomingAction(
                      label: 'Nghe máy',
                      icon: Icons.call,
                      background: colors.primary,
                      foreground: colors.onPrimary,
                      onPressed: onAnswer,
                    ),
                  ),
                  Expanded(
                    child: _IncomingAction(
                      label: 'Nhận video',
                      icon: Icons.videocam,
                      background: colors.primaryContainer,
                      foreground: colors.onPrimaryContainer,
                      onPressed: onAnswerVideo,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _IncomingAction extends StatelessWidget {
  const _IncomingAction({
    required this.label,
    required this.icon,
    required this.background,
    required this.foreground,
    required this.onPressed,
  });

  final String label;
  final IconData icon;
  final Color background, foreground;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => Semantics(
    label: label,
    button: true,
    onTap: onPressed,
    excludeSemantics: true,
    child: TextButton(
      onPressed: onPressed,
      style: TextButton.styleFrom(
        foregroundColor: Theme.of(context).colorScheme.onSurface,
        padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 4),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          CircleAvatar(
            radius: 27,
            backgroundColor: background,
            foregroundColor: foreground,
            child: Icon(icon),
          ),
          const SizedBox(height: 8),
          Text(label, textAlign: TextAlign.center),
        ],
      ),
    ),
  );
}

class _FullScreenVideo extends StatelessWidget {
  const _FullScreenVideo({
    required this.name,
    required this.status,
    required this.waiting,
    required this.local,
    required this.remote,
    required this.actions,
  });

  final String name, status;
  final bool waiting;
  final MediaStream? local, remote;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Dialog.fullscreen(
        backgroundColor: Colors.black,
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (remote case final stream?)
              _VideoTile(stream: stream, local: false, key: ValueKey(stream.id))
            else
              Center(
                child: waiting
                    ? const CircularProgressIndicator(color: Colors.white)
                    : const Text(
                        'Đang chờ hình ảnh từ người bên kia',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: Colors.white70),
                      ),
              ),
            const IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Colors.black87,
                      Colors.transparent,
                      Colors.transparent,
                      Colors.black87,
                    ],
                    stops: [0, .24, .72, 1],
                  ),
                ),
              ),
            ),
            SafeArea(
              minimum: const EdgeInsets.fromLTRB(16, 12, 16, 18),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  Align(
                    alignment: Alignment.topLeft,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: textTheme.titleLarge?.copyWith(
                            color: Colors.white,
                          ),
                        ),
                        Text(
                          status,
                          style: const TextStyle(color: Colors.white70),
                        ),
                      ],
                    ),
                  ),
                  if (local case final preview?)
                    Positioned(
                      top: 64,
                      right: 0,
                      width: 104,
                      height: 136,
                      child: ColoredBox(
                        color: Colors.black54,
                        child: _VideoTile(stream: preview, local: true),
                      ),
                    ),
                  Align(
                    alignment: Alignment.bottomCenter,
                    child: Wrap(
                      alignment: WrapAlignment.center,
                      spacing: 12,
                      runSpacing: 8,
                      children: actions,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _VideoTile extends StatefulWidget {
  const _VideoTile({super.key, required this.stream, required this.local});

  final MediaStream stream;
  final bool local;

  @override
  State<_VideoTile> createState() => _VideoTileState();
}

class _VideoTileState extends State<_VideoTile> {
  final _renderer = RTCVideoRenderer();
  late final _initializing = _renderer.initialize();

  @override
  void dispose() {
    _initializing.then((_) => _renderer.dispose()).catchError((Object _) {});
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<void>(
    future: _initializing,
    builder: (context, snapshot) {
      if (snapshot.hasError) {
        return const Center(child: Text('Không hiển thị được video.'));
      }
      if (snapshot.connectionState != ConnectionState.done) {
        return const Center(child: CircularProgressIndicator());
      }
      if (!identical(_renderer.srcObject, widget.stream)) {
        _renderer.srcObject = widget.stream;
      }
      return Semantics(
        label: widget.local ? 'Camera của bạn' : 'Video người bên kia',
        child: RTCVideoView(
          _renderer,
          mirror: widget.local,
          objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitCover,
        ),
      );
    },
  );
}
