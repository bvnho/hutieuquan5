import 'dart:async';
import 'dart:convert';

import 'package:flutter_webrtc/flutter_webrtc.dart';

import '../generic/ui_api.dart';
import '../odoo.dart';

/// One peer in the Odoo Discuss peer-to-peer protocol.
class DiscussPeer {
  DiscussPeer({
    required this.channel,
    required this.localId,
    required this.remoteId,
    required this.media,
    required this.iceServers,
    required this.send,
    required this.onConnected,
    required this.onFailure,
    required this.onVideo,
  });

  final int channel, localId, remoteId;
  final MediaStream media;
  final List<RowData> iceServers;
  final Future<void> Function(List<RowData>) send;
  final void Function() onConnected, onFailure;
  final void Function(MediaStream?) onVideo;

  RTCPeerConnection? _connection;
  RTCDataChannel? _data;
  MediaStream? _receivedVideo;
  RTCDataChannel? get _openData =>
      _data?.state == RTCDataChannelState.RTCDataChannelOpen ? _data : null;
  final _candidates = <RTCIceCandidate>[];
  final _localCandidates = <RTCIceCandidate>[];
  Timer? _candidateFlush;
  int _sequence = 1;
  Future<void> _operations = Future.value();
  bool _remoteDescription = false;
  bool _localDescriptionSent = false;
  bool _transportConnected = false;
  bool _remoteAudio = false;
  bool _closed = false;
  bool muted = false;
  bool cameraOn = false;

  bool get _hasOnlyTurn {
    final urls = iceServers
        .expand(
          (server) => switch (server['urls']) {
            final String url => [url],
            final List urls => urls.whereType<String>(),
            _ => const <String>[],
          },
        )
        .toList();
    return urls.isNotEmpty &&
        urls.every(
          (url) => url.startsWith('turn:') || url.startsWith('turns:'),
        );
  }

  Future<void> _run(Future<void> Function() operation) {
    return _operations = _operations
        .then((_) async {
          if (!_closed) await operation();
        })
        .catchError((Object error) {
          if (!_closed) onFailure();
        });
  }

  Future<RTCPeerConnection> _open() async {
    if (_connection case final connection?) return connection;
    final connection = await createPeerConnection({
      'sdpSemantics': 'unified-plan',
      'bundlePolicy': 'max-bundle',
      'iceServers': iceServers,
      if (_hasOnlyTurn) 'iceTransportPolicy': 'relay',
    });
    _connection = connection;
    connection.onConnectionState = (state) {
      if (_closed) return;
      if (state == RTCPeerConnectionState.RTCPeerConnectionStateConnected) {
        _transportConnected = true;
        if (_remoteAudio) onConnected();
      } else if (state == RTCPeerConnectionState.RTCPeerConnectionStateFailed) {
        _transportConnected = false;
        onFailure();
      }
    };
    connection.onTrack = (event) {
      if (_closed) return;
      if (event.track.kind == 'audio') {
        _remoteAudio = true;
        if (_transportConnected) onConnected();
      } else if (event.track.kind == 'video') {
        unawaited(_displayVideo(event).catchError((Object _) {}));
      }
    };
    connection.onIceCandidate = (candidate) {
      if (_closed || candidate.candidate?.isNotEmpty != true) return;
      _localCandidates.add(candidate);
      if (_localDescriptionSent) _scheduleCandidateFlush();
    };
    final config = RTCDataChannelInit()
      ..negotiated = true
      ..id = 1;
    final data = await connection.createDataChannel('notifications', config);
    _data = data;
    data.onMessage = (message) {
      if (message.isBinary || _closed) return;
      try {
        final info = asMap(jsonDecode(message.text));
        final camera = asMap(info['payload'])['isCameraOn'];
        if (info['channelId'] == channel &&
            info['event'] == 'info' &&
            camera is bool) {
          onVideo(camera ? _receivedVideo : null);
        }
      } on FormatException {
        // Ignore unknown data channel messages.
      }
    };
    data.onDataChannelState = (state) {
      if (state != RTCDataChannelState.RTCDataChannelOpen || _closed) return;
      unawaited(_announce());
    };
    return connection;
  }

  Future<void> _announce() async {
    try {
      await _sendData('broadcast', {'sequence': _sequence});
      await publishMedia();
    } catch (_) {
      // The channel may close between the state event and the write.
    }
  }

  Future<void> publishMedia() => _sendData('info', {
    'isMuted': muted,
    'isTalking': false,
    'isCameraOn': cameraOn,
    'isScreenSharingOn': false,
  });

  Future<void> _displayVideo(RTCTrackEvent event) async {
    if (_receivedVideo != null) return;
    // Odoo's browser client uses replaceTrack(), so the track can arrive
    // without an associated stream. Wrap it for the native video renderer.
    final stream = await createLocalMediaStream('discuss-remote-video');
    try {
      await stream.addTrack(event.track);
      if (_closed || _receivedVideo != null) {
        await stream.dispose();
        return;
      }
      _receivedVideo = stream;
      onVideo(stream);
    } catch (_) {
      await stream.dispose();
    }
  }

  Future<void> _sendData(String event, RowData payload) async {
    await _openData?.send(
      RTCDataChannelMessage(
        jsonEncode({'event': event, 'channelId': channel, 'payload': payload}),
      ),
    );
  }

  Future<void> offer() => _run(() async {
    if (_remoteDescription || _connection != null) return;
    final connection = await _open();
    await _addMedia(connection);
    await _sendDescription(connection, await connection.createOffer({}));
  });

  Future<void> _addMedia(RTCPeerConnection connection) async {
    await connection.addTrack(media.getAudioTracks().single, media);
    // Discuss assigns media by the order of the audio, camera and screen slots.
    final camera = media.getVideoTracks().firstOrNull;
    if (camera != null) {
      await connection.addTrack(camera, media);
    } else {
      await connection.addTransceiver(
        kind: RTCRtpMediaType.RTCRtpMediaTypeVideo,
        init: RTCRtpTransceiverInit(direction: TransceiverDirection.RecvOnly),
      );
    }
    await connection.addTransceiver(
      kind: RTCRtpMediaType.RTCRtpMediaTypeVideo,
      init: RTCRtpTransceiverInit(direction: TransceiverDirection.Inactive),
    );
  }

  Future<void> handle(String event, RowData payload) => _run(() async {
    switch (event) {
      case 'offer':
        final connection = await _open();
        if (await connection.getSignalingState() ==
            RTCSignalingState.RTCSignalingStateHaveLocalOffer) {
          if (localId > remoteId) return;
          await connection.setLocalDescription(
            RTCSessionDescription('', 'rollback'),
          );
        }
        // The browser associates its received track with this offer sequence.
        if (payload['sequence'] case final int sequence) {
          _sequence = sequence;
        }
        await _setRemote(connection, payload);
        final remoteSdp = asMap(payload['sdp'])['sdp'] as String;
        final hasAudio = RegExp(
          r'^m=audio ',
          multiLine: true,
        ).hasMatch(remoteSdp);
        final sentKinds = (await connection.getSenders())
            .map((sender) => sender.track?.kind)
            .toSet();
        for (final track in media.getTracks()) {
          if (!sentKinds.contains(track.kind) &&
              RegExp(
                '^m=${track.kind} ',
                multiLine: true,
              ).hasMatch(remoteSdp)) {
            await connection.addTrack(track, media);
          }
        }
        await _sendDescription(connection, await connection.createAnswer({}));
        if (!hasAudio && !sentKinds.contains('audio')) {
          // Discuss can start with an SCTP-only offer. Only an offer can add
          // new media sections, so advertise audio after accepting SCTP.
          await _addMedia(connection);
          await _sendDescription(connection, await connection.createOffer({}));
        }
      case 'answer':
        final connection = _connection;
        if (connection != null &&
            await connection.getSignalingState() ==
                RTCSignalingState.RTCSignalingStateHaveLocalOffer) {
          await _setRemote(connection, payload);
        }
      case 'ice-candidate':
        final data = asMap(payload['candidate']);
        if (data['candidate'] is! String) return;
        final candidate = RTCIceCandidate(
          data['candidate'],
          data['sdpMid'],
          data['sdpMLineIndex'],
        );
        if (_remoteDescription && _connection != null) {
          await _connection!.addCandidate(candidate);
        } else if (_candidates.length < 64) {
          _candidates.add(candidate);
        }
    }
  });

  Future<void> _setRemote(RTCPeerConnection connection, RowData payload) async {
    final sdp = asMap(payload['sdp']);
    await connection.setRemoteDescription(
      RTCSessionDescription(sdp['sdp'], sdp['type']),
    );
    _remoteDescription = true;
    for (final candidate in _candidates) {
      await connection.addCandidate(candidate);
    }
    _candidates.clear();
  }

  Future<void> _sendDescription(
    RTCPeerConnection connection,
    RTCSessionDescription description,
  ) async {
    _localDescriptionSent = false;
    _candidateFlush?.cancel();
    _candidateFlush = null;
    await connection.setLocalDescription(description);
    await send([
      _message(description.type!, {
        'sdp': description.toMap(),
        if (description.type == 'offer') 'sequence': _sequence,
      }),
      ..._takeCandidates(),
    ]);
    _localDescriptionSent = true;
    if (_localCandidates.isNotEmpty) _scheduleCandidateFlush();
  }

  RowData _message(String event, RowData payload) => {
    'event': event,
    'channelId': channel,
    'payload': payload,
  };

  List<RowData> _takeCandidates() {
    final messages = [
      for (final candidate in _localCandidates)
        _message('ice-candidate', {'candidate': candidate.toMap()}),
    ];
    _localCandidates.clear();
    return messages;
  }

  void _scheduleCandidateFlush() {
    _candidateFlush ??= Timer(const Duration(milliseconds: 75), () {
      _candidateFlush = null;
      if (_closed || !_localDescriptionSent || _localCandidates.isEmpty) return;
      unawaited(send(_takeCandidates()).catchError((Object _) {}));
    });
  }

  Future<void> close() async {
    _closed = true;
    _candidateFlush?.cancel();
    await _operations;
    final connection = _connection;
    if (connection != null) {
      await connection.close();
      await connection.dispose();
    }
    await _receivedVideo?.dispose();
  }
}
