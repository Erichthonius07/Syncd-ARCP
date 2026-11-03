import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:provider/provider.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import '../widgets/dot_grid_background.dart';
import '../widgets/neo_card.dart';
import '../widgets/cyber_loader.dart';
import '../services/activity_service.dart';
import '../services/socket_service.dart';
import '../services/webrtc_service.dart';
import '../realtime/screen_regions.dart';
import '../theme.dart';

/// Guest view: joins the room, receives the host's screen, shows only this
/// player's corner of it, and sends touches back as normalized coordinates.
class GuestLobbyScreen extends StatefulWidget {
  final String lobbyCode;

  /// Slot the guest would like (2-4). null = let the server pick.
  final int? playerSlot;

  const GuestLobbyScreen({
    super.key,
    required this.lobbyCode,
    this.playerSlot,
  });

  @override
  State<GuestLobbyScreen> createState() => _GuestLobbyScreenState();
}

class _GuestLobbyScreenState extends State<GuestLobbyScreen> {
  late WebRtcService webRtcService;
  late SocketService socketService;
  final RTCVideoRenderer videoRenderer = RTCVideoRenderer();

  String get gameCode => widget.lobbyCode.trim().toUpperCase();

  // Room state from the server
  bool joined = false;
  int? mySlot;
  String? hostUsername;
  int playerCount = 2;
  bool cornersLayout = false;
  String statusText = "Connecting...";

  // Stream state
  bool rendererReady = false;
  bool isStreaming = false;
  bool dataChannelOpen = false;
  bool showFullScreen = false;
  bool _orientationSet = false;

  // Latency (data-channel round trip)
  Timer? _pingTimer;
  int? latencyMs;

  // Gesture tracking
  Offset? _panStart;
  Offset? _panLast;
  DateTime? _panStartTime;
  CropLayout? _layout;

  @override
  void initState() {
    super.initState();
    socketService = Provider.of<SocketService>(context, listen: false);

    webRtcService = WebRtcService(
      onSdpSignal: (peerId, type, sdp) => socketService.sendSdpSignal(peerId, type, sdp),
      onIceCandidate: (peerId, c, mid, idx) => socketService.sendIceCandidate(peerId, c, mid, idx),
      onDataChannel: (peerId, channel) {
        if (!mounted) return;
        setState(() => dataChannelOpen = true);
        _startPing();
      },
      onRemoteStream: (peerId, stream) {
        videoRenderer.srcObject = stream;
        if (mounted) setState(() => isStreaming = true);
      },
      onDataMessage: _onDataMessage,
      onPeerState: (peerId, state) {
        if (!mounted) return;
        if (state == RTCPeerConnectionState.RTCPeerConnectionStateDisconnected ||
            state == RTCPeerConnectionState.RTCPeerConnectionStateFailed) {
          setState(() {
            dataChannelOpen = false;
            statusText = "Connection lost, waiting for host...";
          });
        }
      },
    );

    // Only the host of this room may set up a call with us.
    socketService.onSdpSignal = (peerId, type, sdp) {
      if (peerId == hostUsername) webRtcService.handleRemoteSdp(peerId, type, sdp);
    };
    socketService.onIceCandidate = (peerId, c, mid, idx) {
      if (peerId == hostUsername) webRtcService.addIceCandidate(peerId, c, mid, idx);
    };
    socketService.onRoomEvent = _onRoomEvent;

    videoRenderer.initialize().then((_) {
      videoRenderer.onResize = () {
        if (mounted) setState(_lockOrientationToRegion);
      };
      if (mounted) setState(() => rendererReady = true);
    });

    _join();
  }

  Future<void> _join() async {
    if (!await socketService.waitUntilConnected()) {
      if (!mounted) return;
      setState(() => statusText = socketService.lastError ?? "Not connected to server");
      return;
    }
    final preferred = (widget.playerSlot ?? 0) >= 2 ? widget.playerSlot : null;
    socketService.joinRoom(gameCode, preferredSlot: preferred);
    if (mounted) setState(() => statusText = "Joining $gameCode...");
  }

  void _onRoomEvent(Map<String, dynamic> event) {
    if (!mounted) return;
    final type = event['event'];
    if (type == 'ERROR') {
      _exit(event['error']?.toString() ?? 'Could not join');
      return;
    }
    if ('${event['gameCode']}' != gameCode) return;
    if (type == 'CLOSED') {
      _exit('The host ended the game');
      return;
    }
    if (type != 'STATE') return;

    final me = socketService.currentUsername;
    final players = (event['players'] as List<dynamic>? ?? []);
    final mine = players.cast<Map<String, dynamic>>().where((p) => p['username'] == me).toList();
    if (mine.isEmpty) {
      if (joined) _exit('You were removed from the game');
      return;
    }
    final firstJoin = !joined;
    setState(() {
      joined = true;
      mySlot = (mine.first['slot'] as num).toInt();
      hostUsername = '${event['host']}';
      playerCount = (event['maxPlayers'] as num?)?.toInt() ?? playerCount;
      cornersLayout = event['layout'] == 'corners';
      // Corner-button party games happen in the middle of the screen, so
      // those guests see the whole screen by default (taps are still limited
      // to their own corner by the host).
      if (firstJoin && cornersLayout) showFullScreen = true;
      if (!isStreaming) statusText = "You are P$mySlot. Waiting for host to start...";
    });
    if (firstJoin) {
      Provider.of<ActivityService>(context, listen: false).log("Joined game $gameCode as P$mySlot");
    }
  }

  void _exit(String reason) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(reason)));
    Navigator.of(context).maybePop();
  }

  // ----------------------------------------------------------- latency
  void _startPing() {
    _pingTimer?.cancel();
    _pingTimer = Timer.periodic(const Duration(seconds: 2), (_) {
      final host = hostUsername;
      if (host == null) return;
      webRtcService.sendData(host, {'type': 'PING', 't': DateTime.now().millisecondsSinceEpoch});
    });
  }

  void _onDataMessage(String peerId, Map<String, dynamic> data) {
    if (data['type'] == 'PONG' && data['t'] is num) {
      final rtt = DateTime.now().millisecondsSinceEpoch - (data['t'] as num).toInt();
      if (mounted) setState(() => latencyMs = rtt);
    }
  }

  // ----------------------------------------------------------- geometry
  Size? get _videoSize {
    final w = videoRenderer.videoWidth, h = videoRenderer.videoHeight;
    if (w <= 0 || h <= 0) return null;
    return Size(w.toDouble(), h.toDouble());
  }

  ScreenRegion get _myRegion {
    final video = _videoSize;
    return ScreenRegion.forSlot(
      slot: mySlot ?? 2,
      playerCount: playerCount,
      landscape: video == null || video.width >= video.height,
      corners: cornersLayout,
    );
  }

  /// Rotate the guest phone to match the shape of its corner.
  void _lockOrientationToRegion() {
    final video = _videoSize;
    if (video == null || _orientationSet) return;
    _orientationSet = true;
    final r = _myRegion;
    final wide = r.width * video.width >= r.height * video.height;
    SystemChrome.setPreferredOrientations(wide
        ? [DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight]
        : [DeviceOrientation.portraitUp]);
  }

  // ----------------------------------------------------------- input
  void _sendTouch(Map<String, dynamic> msg) {
    final host = hostUsername;
    if (host == null) return;
    webRtcService.sendData(host, msg);
  }

  Offset? _normalized(Offset local) => _layout?.toNormalized(local);

  void _onTapUp(TapUpDetails d) {
    final n = _normalized(d.localPosition);
    if (n == null) return;
    _sendTouch({'type': 'TAP', 'x': n.dx, 'y': n.dy, 'slot': mySlot});
  }

  void _onLongPress(LongPressStartDetails d) {
    final n = _normalized(d.localPosition);
    if (n == null) return;
    _sendTouch({'type': 'TAP', 'x': n.dx, 'y': n.dy, 'long': true, 'slot': mySlot});
  }

  void _onPanStart(DragStartDetails d) {
    _panStart = d.localPosition;
    _panLast = d.localPosition;
    _panStartTime = DateTime.now();
  }

  void _onPanUpdate(DragUpdateDetails d) => _panLast = d.localPosition;

  void _onPanEnd(DragEndDetails d) {
    final a = _panStart != null ? _normalized(_panStart!) : null;
    final b = _panLast != null ? _normalized(_panLast!) : null;
    if (a == null || b == null || _panStartTime == null) return;
    final ms = DateTime.now().difference(_panStartTime!).inMilliseconds;
    _sendTouch({
      'type': 'SWIPE',
      'x': a.dx, 'y': a.dy,
      'x2': b.dx, 'y2': b.dy,
      'durationMs': ms.clamp(50, 2000),
      'slot': mySlot,
    });
    _panStart = null;
  }

  @override
  void dispose() {
    _pingTimer?.cancel();
    SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
    socketService.onRoomEvent = null;
    socketService.onSdpSignal = null;
    socketService.onIceCandidate = null;
    socketService.leaveRoom();
    videoRenderer.srcObject = null;
    videoRenderer.dispose();
    webRtcService.dispose();
    super.dispose();
  }

  // ----------------------------------------------------------- UI
  @override
  Widget build(BuildContext context) {
    final colors = AppTheme.c(context);
    final video = _videoSize;
    final live = isStreaming && rendererReady && video != null;

    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        children: [
          if (live)
            Positioned.fill(child: _buildCroppedStream(video))
          else
            DotGridBackground(
              child: Center(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    CyberLoader(size: 60, color: colors.success),
                    const SizedBox(height: 24),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 24),
                      child: Text(
                        statusText,
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.bodyMedium,
                      ).animate(onPlay: (c) => c.repeat(reverse: true)).fade(duration: 1000.ms),
                    ),
                  ],
                ),
              ),
            ),

          // HUD
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(12.0),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(mySlot != null ? "PLAYER $mySlot" : "ROOM $gameCode",
                          style: Theme.of(context).textTheme.labelSmall!.copyWith(color: Colors.white70)),
                      Text(
                        live ? "LIVE" : "WAITING",
                        style: Theme.of(context).textTheme.displaySmall!.copyWith(
                              color: live ? colors.success : Colors.grey,
                            ),
                      ),
                      if (latencyMs != null)
                        Text("${latencyMs}ms",
                            style: TextStyle(
                                fontSize: 10,
                                color: latencyMs! < 100 ? colors.success : Colors.orange)),
                    ],
                  ),
                  Row(
                    children: [
                      if (live)
                        Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: NeoCard(
                            onTap: () => setState(() => showFullScreen = !showFullScreen),
                            color: AppTheme.electricBlue,
                            child: Icon(showFullScreen ? Icons.crop : Icons.fullscreen),
                          ),
                        ),
                      NeoCard(
                        onTap: () => Navigator.pop(context),
                        color: AppTheme.hotPink,
                        child: const Icon(Icons.logout),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCroppedStream(Size video) {
    final region = _myRegion;
    // Players in a top corner sit at the "top" of the phone in this kind of
    // game, so turn their view upside down: their button ends up near them.
    // Touches are measured inside the RotatedBox, so mapping is unaffected.
    final flip = cornersLayout && region.isTopRow;
    return RotatedBox(quarterTurns: flip ? 2 : 0, child: LayoutBuilder(builder: (context, constraints) {
      final view = Size(constraints.maxWidth, constraints.maxHeight);
      final layout = CropLayout.compute(
        view: view,
        video: video,
        region: showFullScreen ? ScreenRegion.full : region,
      );
      _layout = layout;
      // Where MY region sits on screen (only differs in full-screen view).
      final mine = Rect.fromPoints(
        layout.fromNormalized(Offset(region.left, region.top)),
        layout.fromNormalized(Offset(region.right, region.bottom)),
      );

      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapUp: _onTapUp,
        onLongPressStart: _onLongPress,
        onPanStart: _onPanStart,
        onPanUpdate: _onPanUpdate,
        onPanEnd: _onPanEnd,
        child: ClipRect(
          child: Stack(
            children: [
              Positioned.fromRect(
                rect: layout.videoRect,
                child: RTCVideoView(
                  videoRenderer,
                  objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitContain,
                ),
              ),
              if (showFullScreen)
                Positioned.fromRect(
                  rect: mine,
                  child: IgnorePointer(
                    child: Container(
                      decoration: BoxDecoration(
                        border: Border.all(color: AppTheme.matrixGreen, width: 3),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      );
    }));
  }
}
