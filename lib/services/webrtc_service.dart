import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/foundation.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import '../config/app_config.dart';
import 'accessibility_service.dart';

typedef LocalSdpCallback = void Function(String peerId, String type, String sdp);
typedef LocalIceCallback = void Function(
    String peerId, String candidate, String? sdpMid, int? sdpMLineIndex);
typedef DataChannelCallback = void Function(String peerId, RTCDataChannel channel);
typedef RemoteStreamCallback = void Function(String peerId, MediaStream stream);
typedef DataMessageCallback = void Function(String peerId, Map<String, dynamic> data);
typedef PeerStateCallback = void Function(String peerId, RTCPeerConnectionState state);

/// Multi-peer WebRTC, star topology: the host has one connection per guest.
///
/// Host:  startScreenShare() once, then createOfferForPeer(guestUsername)
///        for every guest. The host also creates the "game-input" data channel.
/// Guest: handleRemoteSdp(hostUsername, 'offer', sdp) answers automatically;
///        the video arrives via onRemoteStream and the data channel via
///        onDataChannel.
///
/// peerId is always the other side's real USERNAME.
class WebRtcService with ChangeNotifier {
  final Map<String, RTCPeerConnection> _peerConnections = {};
  final Map<String, RTCDataChannel> _dataChannels = {};
  final Map<String, MediaStream> _remoteStreams = {};
  final Map<String, RTCPeerConnectionState> _states = {};
  final Map<String, List<RTCIceCandidate>> _pendingIce = {};
  final Set<String> _hasRemoteDescription = {};

  MediaStream? _localStream;
  bool _captureServiceRunning = false;

  final LocalSdpCallback onSdpSignal;
  final LocalIceCallback onIceCandidate;
  final DataChannelCallback onDataChannel;
  final RemoteStreamCallback onRemoteStream;
  final DataMessageCallback? onDataMessage;
  final PeerStateCallback? onPeerState;

  bool isInitialized = false;
  bool get isSharingScreen => _localStream != null;

  WebRtcService({
    required this.onSdpSignal,
    required this.onIceCandidate,
    required this.onDataChannel,
    required this.onRemoteStream,
    this.onDataMessage,
    this.onPeerState,
  });

  Future<void> initialize() async {
    isInitialized = true;
    notifyListeners();
  }

  // ------------------------------------------------------------------ host
  /// Asks the user for screen-capture permission and starts capturing the
  /// whole screen (not the camera).
  Future<void> startScreenShare() async {
    if (_localStream != null) return;
    if (defaultTargetPlatform == TargetPlatform.android) {
      // 1) consent dialog, 2) mediaProjection foreground service, 3) capture.
      final granted = await Helper.requestCapturePermission();
      if (!granted) throw Exception('Screen capture permission denied');
      await AccessibilityService.startCaptureService();
      _captureServiceRunning = true;
    }
    _localStream = await navigator.mediaDevices.getDisplayMedia({
      'audio': false,
      'video': {
        'frameRate': 30,
      },
    });
    notifyListeners();
  }

  Future<void> createOfferForPeer(String peerId) async {
    // Re-offer from scratch if a previous attempt failed or the guest rejoined.
    if (_peerConnections.containsKey(peerId)) await closePeerConnection(peerId);

    final pc = await _newPeerConnection(peerId);

    if (_localStream != null) {
      for (final track in _localStream!.getTracks()) {
        await pc.addTrack(track, _localStream!);
      }
    }

    final channel = await pc.createDataChannel(
      'game-input',
      RTCDataChannelInit()..ordered = true,
    );
    _registerDataChannel(peerId, channel);

    final offer = await pc.createOffer({
      'offerToReceiveVideo': false,
      'offerToReceiveAudio': false,
    });
    await pc.setLocalDescription(offer);
    onSdpSignal(peerId, 'offer', offer.sdp ?? '');
  }

  // ------------------------------------------------------------- signaling
  Future<void> handleRemoteSdp(String peerId, String type, String sdp) async {
    try {
      if (type == 'offer') {
        // Guest side: a (re)offer always starts a fresh connection.
        if (_peerConnections.containsKey(peerId)) await closePeerConnection(peerId);
        final pc = await _newPeerConnection(peerId);
        await pc.setRemoteDescription(RTCSessionDescription(sdp, 'offer'));
        _hasRemoteDescription.add(peerId);
        await _flushIce(peerId);
        final answer = await pc.createAnswer({});
        await pc.setLocalDescription(answer);
        onSdpSignal(peerId, 'answer', answer.sdp ?? '');
      } else if (type == 'answer') {
        final pc = _peerConnections[peerId];
        if (pc == null) {
          debugPrint('❌ Answer from $peerId but no connection');
          return;
        }
        await pc.setRemoteDescription(RTCSessionDescription(sdp, 'answer'));
        _hasRemoteDescription.add(peerId);
        await _flushIce(peerId);
        await _tuneVideoSender(pc);
      } else {
        debugPrint('❌ Unknown SDP type "$type" from $peerId');
      }
    } catch (e) {
      debugPrint('Error handling $type from $peerId: $e');
    }
  }

  /// Screen capture runs at the phone's full resolution (e.g. 1080x2400).
  /// Sending that much over Wi-Fi/internet smears and breaks up, so the
  /// encoder is capped: long side about 1024 px, 30 fps, 2 Mbps, and it may
  /// lower sharpness (not smoothness) when the network is slow.
  Future<void> _tuneVideoSender(RTCPeerConnection pc) async {
    try {
      final screen = ui.PlatformDispatcher.instance.views.first.physicalSize;
      final longSide = math.max(screen.width, screen.height);
      final scale = longSide > 1024 ? longSide / 1024 : 1.0;
      for (final sender in await pc.getSenders()) {
        if (sender.track?.kind != 'video') continue;
        final params = sender.parameters;
        final encodings = (params.encodings == null || params.encodings!.isEmpty)
            ? [RTCRtpEncoding()]
            : params.encodings!;
        for (final e in encodings) {
          e.maxBitrate = 2000000;
          e.maxFramerate = 30;
          e.scaleResolutionDownBy = scale;
        }
        params.encodings = encodings;
        params.degradationPreference = RTCDegradationPreference.MAINTAIN_FRAMERATE;
        final ok = await sender.setParameters(params);
        debugPrint('🎥 Video sender tuned (scale ${scale.toStringAsFixed(2)}): $ok');
      }
    } catch (e) {
      debugPrint('Could not tune video sender: $e');
    }
  }

  /// ICE can arrive before the offer/answer; queue it until then.
  Future<void> addIceCandidate(
      String peerId, String candidate, String? sdpMid, int? sdpMLineIndex) async {
    final c = RTCIceCandidate(candidate, sdpMid, sdpMLineIndex);
    final pc = _peerConnections[peerId];
    if (pc == null || !_hasRemoteDescription.contains(peerId)) {
      _pendingIce.putIfAbsent(peerId, () => []).add(c);
      return;
    }
    try {
      await pc.addCandidate(c);
    } catch (e) {
      debugPrint('Error adding ICE candidate for $peerId: $e');
    }
  }

  Future<void> _flushIce(String peerId) async {
    final pc = _peerConnections[peerId];
    final queued = _pendingIce.remove(peerId);
    if (pc == null || queued == null) return;
    for (final c in queued) {
      try {
        await pc.addCandidate(c);
      } catch (e) {
        debugPrint('Error adding queued ICE for $peerId: $e');
      }
    }
  }

  Future<RTCPeerConnection> _newPeerConnection(String peerId) async {
    await AppConfig.loadIceServers();
    final pc = await createPeerConnection({
      'iceServers': AppConfig.iceServers,
      'sdpSemantics': 'unified-plan',
    });
    _peerConnections[peerId] = pc;

    pc.onIceCandidate = (candidate) {
      final c = candidate.candidate;
      if (c != null && c.isNotEmpty) {
        onIceCandidate(peerId, c, candidate.sdpMid, candidate.sdpMLineIndex);
      }
    };

    pc.onTrack = (RTCTrackEvent event) {
      if (event.streams.isEmpty) return;
      final stream = event.streams.first;
      _remoteStreams[peerId] = stream;
      onRemoteStream(peerId, stream);
      notifyListeners();
    };

    pc.onDataChannel = (channel) => _registerDataChannel(peerId, channel);

    pc.onConnectionState = (state) {
      _states[peerId] = state;
      debugPrint('🔗 $peerId: $state');
      onPeerState?.call(peerId, state);
      notifyListeners();
    };

    return pc;
  }

  // --------------------------------------------------------- data channel
  void _registerDataChannel(String peerId, RTCDataChannel channel) {
    _dataChannels[peerId] = channel;
    channel.onMessage = (RTCDataChannelMessage message) {
      if (message.isBinary) return;
      try {
        final data = jsonDecode(message.text);
        if (data is Map<String, dynamic>) onDataMessage?.call(peerId, data);
      } catch (e) {
        debugPrint('Bad data-channel message from $peerId: $e');
      }
    };
    channel.onDataChannelState = (state) {
      debugPrint('🔌 Data channel $peerId: $state');
      if (state == RTCDataChannelState.RTCDataChannelOpen) onDataChannel(peerId, channel);
      notifyListeners();
    };
    if (channel.state == RTCDataChannelState.RTCDataChannelOpen) onDataChannel(peerId, channel);
  }

  /// Sends a JSON message over the data channel to one peer.
  bool sendData(String peerId, Map<String, dynamic> message) {
    final channel = _dataChannels[peerId];
    if (channel == null || channel.state != RTCDataChannelState.RTCDataChannelOpen) return false;
    channel.send(RTCDataChannelMessage(jsonEncode(message)));
    return true;
  }

  void broadcastData(Map<String, dynamic> message) {
    for (final peerId in _dataChannels.keys.toList()) {
      sendData(peerId, message);
    }
  }

  // ------------------------------------------------------------- queries
  MediaStream? getLocalStream() => _localStream;
  MediaStream? getRemoteStream(String peerId) => _remoteStreams[peerId];
  bool isDataChannelOpen(String peerId) =>
      _dataChannels[peerId]?.state == RTCDataChannelState.RTCDataChannelOpen;
  RTCPeerConnectionState? stateOf(String peerId) => _states[peerId];
  bool hasPeer(String peerId) => _peerConnections.containsKey(peerId);
  List<String> getConnectedPeers() => _peerConnections.keys.toList();
  int getConnectedPeerCount() => _peerConnections.length;

  /// Round-trip time to a peer in ms (from WebRTC stats), for the test log.
  Future<double?> roundTripMs(String peerId) async {
    final pc = _peerConnections[peerId];
    if (pc == null) return null;
    try {
      for (final report in await pc.getStats()) {
        final v = report.values;
        if (report.type == 'candidate-pair' &&
            (v['state'] == 'succeeded' || v['nominated'] == true) &&
            v['currentRoundTripTime'] != null) {
          return (v['currentRoundTripTime'] as num).toDouble() * 1000;
        }
      }
    } catch (_) {}
    return null;
  }

  // ------------------------------------------------------------- cleanup
  Future<void> closePeerConnection(String peerId) async {
    final pc = _peerConnections.remove(peerId);
    _dataChannels.remove(peerId);
    _remoteStreams.remove(peerId);
    _states.remove(peerId);
    _pendingIce.remove(peerId);
    _hasRemoteDescription.remove(peerId);
    await pc?.close();
    notifyListeners();
  }

  Future<void> stopScreenShare() async {
    for (final t in _localStream?.getTracks() ?? <MediaStreamTrack>[]) {
      await t.stop();
    }
    await _localStream?.dispose();
    _localStream = null;
    if (_captureServiceRunning) {
      await AccessibilityService.stopCaptureService();
      _captureServiceRunning = false;
    }
  }

  @override
  Future<void> dispose() async {
    for (final peerId in _peerConnections.keys.toList()) {
      await closePeerConnection(peerId);
    }
    await stopScreenShare();
    isInitialized = false;
    super.dispose();
  }
}
