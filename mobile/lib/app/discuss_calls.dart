import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';

import '../generic/ui_api.dart';
import '../odoo.dart';
import 'discuss_peer.dart';
import 'push.dart';

enum DiscussCallPhase { incoming, preparing, waiting, connected, ended }

class DiscussCall {
  DiscussCall(this.channelId, this.name, this.phase);

  final int channelId;
  String name;
  DiscussCallPhase phase;
  String status = '';
  int? _id;
  int? _inviter;
  MediaStream? _media;
  MediaStream? remoteVideo;
  MediaStream? get localVideo => cameraOn ? _media : null;
  bool cameraOn = false;
  bool videoRequested = false;
  bool peerJoined = false;
  List<RowData> _ice = [];
  DiscussPeer? _peer;
  Timer? _deadline;
  Timer? _offer;
  bool muted = false;
}

class DiscussCalls extends ChangeNotifier {
  DiscussCalls._(this.api);

  static final _instances = Expando<DiscussCalls>();
  static DiscussCalls of(Odoo api) => _instances[api] ??= DiscussCalls._(api);

  final Odoo api;
  static const _ringtone = MethodChannel('hutieu/discuss_ringtone');
  DiscussCall? call;

  /// Có tin nhắn mới ở kênh này (mọi màn hình, khi app đang mở).
  void Function(int channel)? onMessage;

  /// iPhone đang tự đổ chuông cho kênh này: app không đổ chuông thêm lần nữa.
  int? _systemRing;
  Timer? _tick;
  bool _ringing = false;
  AppLifecycleListener? _lifecycle;
  WebSocket? _socket;
  bool _closed = false, _visible = true, _refreshing = false;
  bool _polling = false, _connecting = false, _firstPoll = true;
  int _last = 0;
  DateTime _socketRetry = DateTime(2000);
  DateTime _nextRefresh = DateTime(2000);
  Future<void> _signaling = Future.value();

  void start() {
    _lifecycle = AppLifecycleListener(
      onStateChange: (state) {
        if (state == AppLifecycleState.paused ||
            state == AppLifecycleState.detached) {
          _visible = false;
          _stopRinging();
        } else if (state == AppLifecycleState.resumed) {
          _visible = true;
          _refresh(force: true);
        }
      },
    );
    _tick = Timer.periodic(const Duration(seconds: 1), (_) => _advance());
    _advance();
  }

  void _advance() {
    if (_closed || (!_visible && call?._id == null)) return;
    if (_socket == null) {
      _connect();
      _pollBus();
    }
    _refresh();
  }

  Future<void> _connect() async {
    if (_connecting || DateTime.now().isBefore(_socketRetry)) return;
    _connecting = true;
    try {
      final socket = await api.connectBus().timeout(const Duration(seconds: 5));
      if (_closed) {
        await socket.close();
        return;
      }
      _socket = socket;
      socket.listen(
        (message) {
          try {
            _notifications(jsonDecode(message as String));
          } on FormatException {
            // Ignore non-notification frames.
          }
        },
        onDone: () => _socketClosed(socket),
        onError: (Object _) => _socketClosed(socket),
      );
      socket.add(
        jsonEncode({
          'event_name': 'subscribe',
          'data': {'channels': [], 'last': _last},
        }),
      );
    } catch (_) {
      _socketRetry = DateTime.now().add(const Duration(seconds: 40));
    } finally {
      _connecting = false;
    }
  }

  void _socketClosed(WebSocket socket) {
    if (!identical(_socket, socket)) return;
    _socket = null;
    _socketRetry = DateTime.now().add(const Duration(seconds: 30));
  }

  Future<void> _pollBus() async {
    if (_polling) return;
    _polling = true;
    try {
      bool hasMore;
      do {
        final data = asMap(
          await api.callRpc('/websocket/peek_notifications', {
            'channels': [],
            'last': _last,
            'is_first_poll': _firstPoll,
          }),
        );
        _firstPoll = false;
        _notifications(data['notifications']);
        hasMore = data['has_more'] == true;
      } while (hasMore && !_closed && _socket == null);
    } catch (_) {
      _firstPoll = true;
    } finally {
      _polling = false;
    }
  }

  void _notifications(dynamic notifications) {
    if (_closed) return;
    for (final notification in asList(notifications)) {
      final id = notification['id'];
      if (id is! int || id <= _last) continue;
      _last = id;
      final message = asMap(notification['message']);
      final type = message['type'];
      final payload = asMap(message['payload']);
      final current = call;
      if (type == 'discuss.channel/new_message' && payload['id'] is int) {
        onMessage?.call(payload['id'] as int);
      }
      if (type == 'mail.record/insert' &&
          asList(payload['discuss.channel']).any(
            (row) =>
                row.containsKey('invited_member_ids') ||
                (row['id'] == current?.channelId &&
                    row.containsKey('rtc_session_ids')),
          )) {
        _nextRefresh = DateTime(2000);
        _refresh();
      }
      if (current == null || current.phase == DiscussCallPhase.ended) continue;
      if (type == 'discuss.channel.rtc.session/ended' &&
          current._id != null &&
          payload['sessionId'] == current._id) {
        _finish(current, 'Cuộc gọi đã kết thúc.');
      } else if (type == 'discuss.channel.rtc.session/sfu_hot_swap' &&
          current._id != null) {
        _finish(current, 'Cuộc gọi đã chuyển sang chế độ họp.');
      } else if (type == 'discuss.channel.rtc.session/peer_notification') {
        final sender = payload['sender'];
        final events = payload['notifications'];
        if (sender is! int || events is! List) continue;
        _signaling = _signaling
            .then((_) => _handleSignals(current, sender, events))
            .catchError((Object _) {});
      }
    }
  }

  Future<void> _refresh({bool force = false}) async {
    if (_closed ||
        _refreshing ||
        (!_visible && call?._id == null) ||
        (!force && DateTime.now().isBefore(_nextRefresh))) {
      return;
    }
    _refreshing = true;
    _nextRefresh = DateTime.now().add(const Duration(seconds: 5));
    final current = call;
    try {
      if (current?._id != null && current!.phase != DiscussCallPhase.ended) {
        await _syncPeer(current);
      } else if (current == null ||
          current.phase == DiscussCallPhase.incoming) {
        await _readInvites(current);
      }
    } catch (_) {
      // Keep the last known state until the next successful request.
    } finally {
      _refreshing = false;
    }
  }

  Future<List<RowData>> _invites(int? channel) async => asList(
      await api.rpc('dataset/call_kw', {
        'model': 'discuss.channel.member',
        'method': 'search_read',
        'args': [
          [
            ['is_self', '=', true],
            ['channel_id.channel_type', '=', 'chat'],
            ['rtc_inviting_session_id', '!=', false],
            if (channel != null) ['channel_id', '=', channel],
          ],
        ],
        'kwargs': {
          'fields': ['channel_id', 'rtc_inviting_session_id'],
          'limit': 1,
          'load': false,
        },
      }),
    );

  Future<void> _readInvites(DiscussCall? current) async {
    if (!_visible || _systemRing != null) return;
    final invites = await _invites(current?.channelId);
    if (_closed || !_visible || _systemRing != null || !identical(current, call)) return;
    if (current != null) {
      if (current.phase != DiscussCallPhase.incoming) return;
      if (invites.isEmpty ||
          invites.first['rtc_inviting_session_id'] != current._inviter) {
        _finish(current, 'Người gọi đã kết thúc cuộc gọi.', leave: false);
      } else if (!_ringing) {
        _startRinging();
      }
      return;
    }
    if (invites.isEmpty) return;
    final channel = invites.first['channel_id'];
    final inviter = invites.first['rtc_inviting_session_id'];
    if (channel is! int || inviter is! int) return;
    final incoming = DiscussCall(
      channel,
      'Thảo luận',
      DiscussCallPhase.incoming,
    ).._inviter = inviter;
    call = incoming;
    _setDeadline(incoming);
    notifyListeners();
    _startRinging();
    try {
      final chats = asList(await api.ui('channels'));
      for (final chat in chats) {
        if (chat['id'] == channel && identical(call, incoming) && !_closed) {
          incoming.name = chat['name'].toString();
          notifyListeners();
          break;
        }
      }
    } catch (_) {
      // The user can still answer when lookup of the display name fails.
    }
  }

  void _startRinging() {
    if (!_visible || _ringing) return;
    _ringing = true;
    unawaited(_ringtone.invokeMethod<void>('start').catchError((Object _) {}));
  }

  void _stopRinging() {
    if (!_ringing) return;
    _ringing = false;
    unawaited(_ringtone.invokeMethod<void>('stop').catchError((Object _) {}));
  }

  void dial(int channel, String name, {bool video = false}) {
    if (call != null || _closed) return;
    final outgoing = DiscussCall(channel, name, DiscussCallPhase.preparing)
      ..videoRequested = video;
    call = outgoing;
    notifyListeners();
    unawaited(_join(outgoing));
  }

  void answer(DiscussCall current, {bool video = false}) {
    if (!_isCurrent(current) || current.phase != DiscussCallPhase.incoming) {
      return;
    }
    _stopRinging();
    current.videoRequested = video;
    current.phase = DiscussCallPhase.preparing;
    notifyListeners();
    unawaited(_join(current));
  }

  /// Bấm Nghe trên thông báo hoặc màn hình cuộc gọi của máy.
  Future<void> answerFromSystem(int channel, String name) async {
    _systemRing = null;
    final now = call;
    if (now != null && now.phase == DiscussCallPhase.incoming && now.channelId == channel) {
      return answer(now);
    }
    if (now != null && now.phase == DiscussCallPhase.ended) dismiss(now);
    if (call != null || _closed) return;
    final current = DiscussCall(channel, name, DiscussCallPhase.preparing);
    call = current;
    notifyListeners();
    try {
      // Người gọi có thể đã cúp: phải còn lời mời mới vào, nếu không sẽ thành gọi ngược lại.
      final invites = await _invites(channel);
      if (!_isCurrent(current)) return;
      final inviter = invites.isEmpty ? null : invites.first['rtc_inviting_session_id'];
      if (inviter is! int) {
        _finish(current, 'Người gọi đã kết thúc cuộc gọi.', leave: false);
        return;
      }
      current._inviter = inviter;
    } catch (_) {
      _finish(current, 'Không thể tham gia cuộc gọi trên Odoo.', leave: false);
      return;
    }
    await _join(current);
  }

  void systemRinging(int channel) {
    final now = call;
    if (now != null && now.phase != DiscussCallPhase.incoming) return;
    _systemRing = channel;
    if (now == null) return;
    _stopRinging();
    now._deadline?.cancel();
    call = null;
    notifyListeners();
  }

  void systemDone(int channel) {
    _systemRing = null;
    // máy chủ cần một chút để xóa lời mời vừa từ chối
    _nextRefresh = DateTime.now().add(const Duration(seconds: 5));
  }

  void hangUpFromSystem(int channel) {
    if (call case final now? when now.channelId == channel) hangUp(now);
  }

  void muteFromSystem(int channel, bool muted) {
    if (call case final now? when now.channelId == channel && now.muted != muted) toggleMute(now);
  }

  void checkNow() => unawaited(_refresh(force: true));

  Future<void> _join(DiscussCall current) async {
    _setDeadline(current);
    try {
      final media = await navigator.mediaDevices.getUserMedia({
        'audio': true,
        'video': current.videoRequested
            ? {'facingMode': 'user', 'width': 640, 'height': 480}
            : false,
      });
      if (!_isCurrent(current)) {
        await _releaseMedia(media);
        return;
      }
      current._media = media;
      current.cameraOn = media.getVideoTracks().isNotEmpty;
    } catch (_) {
      _finish(
        current,
        current.videoRequested
            ? 'Hãy cấp quyền camera và micrô để gọi video.'
            : 'Hãy cấp quyền micrô cho ứng dụng để gọi.',
        leave: false,
      );
      return;
    }
    try {
      if (current._inviter != null) {
        final peerIds = await _participants(current);
        if (!_isCurrent(current)) return;
        if (!peerIds.contains(current._inviter)) {
          _finish(current, 'Người gọi đã kết thúc cuộc gọi.', leave: false);
          return;
        }
      }
      final store = asMap(
        await api.callRpc('/mail/rtc/channel/join_call', {
          'channel_id': current.channelId,
          'camera': current.cameraOn,
        }),
      );
      final rtc = asMap(store['Rtc']);
      final id = rtc['localSession'];
      if (id is! int) throw StateError('Missing RTC session');
      if (!_isCurrent(current)) {
        await _leave(current.channelId, id);
        return;
      }
      current._id = id;
      if (rtc['serverInfo'] is Map) {
        _finish(current, 'Cuộc gọi này đang dùng chế độ họp.');
        return;
      }
      current._ice = asList(rtc['iceServers']);
      current.phase = DiscussCallPhase.waiting;
      notifyListeners();
      _applyParticipants(current, _sessionIds(store));
      unawaited(Helper.setSpeakerphoneOn(true).catchError((Object _) {}));
    } catch (_) {
      _finish(current, 'Không thể tham gia cuộc gọi trên Odoo.');
    }
  }

  void _setDeadline(DiscussCall current) {
    current._deadline?.cancel();
    current._deadline = Timer(const Duration(seconds: 55), () {
      final text = current.phase == DiscussCallPhase.incoming
          ? 'Đã lỡ cuộc gọi.'
          : current.peerJoined
          ? 'Hai thiết bị chưa kết nối được. Hãy kiểm tra mạng rồi gọi lại.'
          : 'Người bên kia chưa trả lời.';
      _finish(current, text);
    });
  }

  List<int> _sessionIds(RowData store) => asList(
    store['discuss.channel.rtc.session'],
  ).map((r) => r['id']).whereType<int>().toList();

  Future<List<int>> _participants(DiscussCall current) async => _sessionIds(
    asMap(
      await api.callRpc('/discuss/channel/ping', {
        'channel_id': current.channelId,
        if (current._id != null) 'rtc_session_id': current._id,
      }),
    ),
  );

  Future<void> _syncPeer(DiscussCall current) async {
    final ids = await _participants(current);
    if (_isCurrent(current)) _applyParticipants(current, ids);
  }

  void _applyParticipants(DiscussCall current, List<int> ids) {
    final local = current._id!;
    if (!ids.contains(local)) {
      _finish(current, 'Phiên gọi đã kết thúc.', leave: false);
      return;
    }
    final peers = ids.where((id) => id != local).toList();
    if (peers.length > 1) {
      _finish(current, 'Màn hình này hỗ trợ cuộc gọi giữa hai người.');
    } else if (current._peer case final peer?) {
      if (!peers.contains(peer.remoteId)) {
        _finish(current, 'Cuộc gọi đã kết thúc.');
      }
    } else if (peers.length == 1) {
      _createPeer(current, peers.single);
    }
  }

  void _createPeer(DiscussCall current, int target) {
    current.peerJoined = true;
    final peer =
        DiscussPeer(
            channel: current.channelId,
            localId: current._id!,
            remoteId: target,
            media: current._media!,
            iceServers: current._ice,
            onVideo: (stream) {
              if (!_isCurrent(current)) return;
              current.remoteVideo = stream;
              notifyListeners();
            },
            send: (messages) => _send(current, target, messages),
            onConnected: () {
              if (!_isCurrent(current)) return;
              current.phase = DiscussCallPhase.connected;
              current._deadline?.cancel();
              notifyListeners();
            },
            onFailure: () {
              if (!_isCurrent(current)) return;
              if (current.phase == DiscussCallPhase.connected) {
                current.phase = DiscussCallPhase.waiting;
                _setDeadline(current);
                notifyListeners();
              }
            },
          )
          ..muted = current.muted
          ..cameraOn = current.cameraOn;
    current._peer = peer;
    notifyListeners();
    // Give the browser the first chance to send an offer. Two mobile clients
    // can still establish a call, with the higher session ID offering first.
    final delay = current._id! > target ? 4000 : 6500;
    current._offer = Timer(Duration(milliseconds: delay), () {
      if (_isCurrent(current)) unawaited(peer.offer());
    });
  }

  Future<void> _send(
    DiscussCall current,
    int target,
    List<RowData> messages,
  ) async {
    if (!_isCurrent(current) || current._id == null) return;
    await api.callRpc('/mail/rtc/session/notify_call_members', {
      'peer_notifications': [
        for (final message in messages)
          [
            current._id,
            [target],
            jsonEncode(message),
          ],
      ],
    });
  }

  Future<void> _handleSignals(
    DiscussCall current,
    int sender,
    List events,
  ) async {
    if (!_isCurrent(current)) return;
    // A notification may arrive before the join response or participant update.
    for (
      var i = 0;
      i < 16 &&
          current._id == null &&
          current.phase == DiscussCallPhase.preparing;
      i++
    ) {
      await Future<void>.delayed(const Duration(milliseconds: 125));
    }
    if (!_isCurrent(current) || current._id == null || sender == current._id) {
      return;
    }
    if (current._peer == null) await _syncPeer(current);
    var peer = current._peer;
    if (!_isCurrent(current) || peer == null || peer.remoteId != sender) return;
    for (final raw in events.whereType<String>()) {
      final data = asMap(jsonDecode(raw));
      if (data['channelId'] != current.channelId) continue;
      final event = data['event'];
      if (event == 'disconnect') {
        // Web Discuss replaces the peer connection during recovery.
        current._offer?.cancel();
        current._peer = null;
        current.remoteVideo = null;
        notifyListeners();
        await peer?.close();
        await _syncPeer(current);
        peer = current._peer;
      } else if (event is String && peer != null) {
        await peer.handle(event, asMap(data['payload']));
      }
    }
  }

  void toggleMute(DiscussCall current) {
    if (!_isCurrent(current) || current._media == null) return;
    current.muted = !current.muted;
    for (final track in current._media!.getAudioTracks()) {
      track.enabled = !current.muted;
    }
    if (current._peer case final peer?) {
      peer.muted = current.muted;
      unawaited(peer.publishMedia().catchError((Object _) {}));
    }
    if (current._id case final id?) {
      unawaited(
        api
            .callRpc('/mail/rtc/session/update_and_broadcast', {
              'session_id': id,
              'values': {'is_muted': current.muted},
            })
            .then<void>((_) {})
            .catchError((Object _) {}),
      );
    }
    notifyListeners();
  }

  void toggleCamera(DiscussCall current) {
    if (!_isCurrent(current) ||
        !current.videoRequested ||
        current._media == null) {
      return;
    }
    current.cameraOn = !current.cameraOn;
    for (final track in current._media!.getVideoTracks()) {
      track.enabled = current.cameraOn;
    }
    if (current._peer case final peer?) {
      peer.cameraOn = current.cameraOn;
      unawaited(peer.publishMedia().catchError((Object _) {}));
    }
    if (current._id case final id?) {
      unawaited(
        api
            .callRpc('/mail/rtc/session/update_and_broadcast', {
              'session_id': id,
              'values': {'is_camera_on': current.cameraOn},
            })
            .then<void>((_) {})
            .catchError((Object _) {}),
      );
    }
    notifyListeners();
  }

  void hangUp(DiscussCall current) {
    if (!_isCurrent(current)) return;
    _finish(
      current,
      current.phase == DiscussCallPhase.incoming
          ? 'Đã từ chối.'
          : 'Đã kết thúc cuộc gọi.',
    );
    dismiss(current);
  }

  void dismiss(DiscussCall current) {
    if (!identical(current, call) || current.phase != DiscussCallPhase.ended) {
      return;
    }
    call = null;
    notifyListeners();
  }

  bool _isCurrent(DiscussCall current) =>
      !_closed &&
      identical(call, current) &&
      current.phase != DiscussCallPhase.ended;

  void _finish(DiscussCall current, String text, {bool leave = true}) {
    if (!_isCurrent(current)) return;
    final wasIncoming = current.phase == DiscussCallPhase.incoming;
    current.phase = DiscussCallPhase.ended;
    current.status = text;
    _stopRinging();
    Push.callEnded(current.channelId);
    unawaited(_release(current));
    if (leave && (wasIncoming || current._id != null)) {
      unawaited(_leave(current.channelId, current._id));
    }
    notifyListeners();
  }

  Future<void> _leave(int channel, int? id) async {
    try {
      await api.callRpc('/mail/rtc/channel/leave_call', {
        'channel_id': channel,
        'session_id': ?id,
      });
    } catch (_) {
      // Odoo expires abandoned RTC sessions.
    }
  }

  Future<void> _releaseMedia(MediaStream media) async {
    try {
      for (final track in media.getTracks()) {
        await track.stop();
      }
      await media.dispose();
    } catch (_) {
      // The native stream may already be stopped.
    }
  }

  Future<void> _release(DiscussCall current) async {
    current._offer?.cancel();
    current._deadline?.cancel();
    if (current._media case final media?) await _releaseMedia(media);
    try {
      await current._peer?.close();
    } catch (_) {
      // Local microphone has already been stopped.
    }
  }

  @override
  void dispose() {
    _closed = true;
    _instances[api] = null;
    _lifecycle?.dispose();
    _tick?.cancel();
    _stopRinging();
    _socket?.close();
    if (call case final current?) {
      unawaited(_release(current));
      if (current._id != null && current.phase != DiscussCallPhase.ended) {
        unawaited(_leave(current.channelId, current._id));
      }
    }
    super.dispose();
  }
}
