import 'dart:async';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:google_fonts/google_fonts.dart';
import '../widgets/dot_grid_background.dart';
import '../widgets/neo_card.dart';
import '../services/activity_service.dart';
import '../services/api_client.dart';
import '../services/auth_service.dart';
import '../services/friend_service.dart';
import '../services/game_service.dart';
import '../services/socket_service.dart';
import '../services/webrtc_service.dart';
import '../services/accessibility_service.dart';
import '../realtime/screen_regions.dart';
import '../theme.dart';

class HostScreen extends StatefulWidget {
  /// Friends to invite straight away (e.g. starting from a squad).
  final List<String>? initialPlayers;
  final String? gameCode;

  /// Game picked from the library; opened on this phone once streaming starts.
  final String? gamePackage;
  final String? gameName;

  const HostScreen({super.key, this.initialPlayers, this.gameCode, this.gamePackage, this.gameName});

  @override
  State<HostScreen> createState() => _HostScreenState();
}

/// Live status of one guest, keyed by USERNAME.
class GuestStatus {
  final String username;
  int playerSlot;
  bool isConnected; // WebRTC data channel open
  bool isStreaming; // video track sent / connection established
  int tapCount = 0;

  GuestStatus({
    required this.playerSlot,
    required this.username,
    this.isConnected = false,
    this.isStreaming = false,
  });

  String get guestId => username;
}

class _HostScreenState extends State<HostScreen> with WidgetsBindingObserver {
  /// Index 0 is the host (P1); filled from the server's room events.
  List<String> players = [];
  String gameCode = "....";
  late WebRtcService webRtcService;
  late SocketService socketService;
  late String myUsername;

  bool isStreamingActive = false;
  bool isAccessibilityEnabled = false;
  String connectionStatus = "CONNECTING...";

  int maxPlayerCount = 2;
  bool gameStarted = false;

  /// Corner layout: every player owns a quadrant even with 2 players. Right
  /// for games with one button per corner; off = left/right (or top/bottom)
  /// halves for 2-player split-screen games.
  bool cornersLayout = true;
  bool roomOpen = false;

  /// username -> status (guests only).
  final Map<String, GuestStatus> guestStatus = {};
  final Map<String, Timer> _retryTimers = {};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    socketService = Provider.of<SocketService>(context, listen: false);
    myUsername = Provider.of<AuthService>(context, listen: false).username ??
        socketService.currentUsername ??
        "host";
    players = [myUsername];

    webRtcService = WebRtcService(
      onSdpSignal: (peerId, type, sdp) => socketService.sendSdpSignal(peerId, type, sdp),
      onIceCandidate: (peerId, c, mid, idx) => socketService.sendIceCandidate(peerId, c, mid, idx),
      onDataChannel: (peerId, channel) {
        debugPrint('📡 Data channel open with $peerId');
        _updateGuestStatus(peerId, connected: true);
      },
      onRemoteStream: (peerId, stream) {},
      onDataMessage: _handleDataMessage,
      onPeerState: _onPeerState,
    );

    socketService.onSdpSignal = (peerId, type, sdp) => webRtcService.handleRemoteSdp(peerId, type, sdp);
    socketService.onIceCandidate =
        (peerId, c, mid, idx) => webRtcService.addIceCandidate(peerId, c, mid, idx);
    socketService.onRoomEvent = _onRoomEvent;

    _checkAccessibilityPermission();

    // Started from a squad: room sized for the squad, invite everyone.
    final invitees = widget.initialPlayers;
    if (invitees != null && invitees.isNotEmpty) {
      final count = (invitees.where((p) => p != myUsername).length + 1).clamp(2, 4);
      WidgetsBinding.instance.addPostFrameCallback((_) => _startGame(count));
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Coming back from Android Settings after enabling the service.
    if (state == AppLifecycleState.resumed) _checkAccessibilityPermission();
    // Block guests' areas only while the game is in front; Sync'd itself
    // must stay fully usable (e.g. to stop the game).
    if (state == AppLifecycleState.resumed) {
      AccessibilityService.setBlockedRegions(const []);
    } else if (state == AppLifecycleState.paused || state == AppLifecycleState.hidden) {
      _blockGuestRegions();
    }
  }

  /// Every guest seat's region, so the host's fingers can't press them.
  void _blockGuestRegions() {
    if (!isStreamingActive) return;
    final regions = <List<double>>[
      for (var slot = 2; slot <= maxPlayerCount; slot++)
        () {
          final r = ScreenRegion.forSlot(
            slot: slot,
            playerCount: maxPlayerCount,
            landscape: _hostIsLandscape,
            corners: cornersLayout,
          );
          return [r.left, r.top, r.right, r.bottom];
        }(),
    ];
    AccessibilityService.setBlockedRegions(regions);
  }

  // ------------------------------------------------------------ room setup
  Future<void> _startGame(int playerCount) async {
    setState(() {
      maxPlayerCount = playerCount;
      gameStarted = true;
      connectionStatus = "CREATING LOBBY...";
    });

    try {
      String code = widget.gameCode ?? '';
      if (code.isEmpty) {
        final lobby = ApiClient.decode(await ApiClient.post('/api/lobby/create',
            query: {'hostUsername': myUsername})) as Map<String, dynamic>;
        code = '${lobby['gameCode']}';
      }
      if (!mounted) return;
      setState(() => gameCode = code);

      if (!await socketService.waitUntilConnected()) {
        throw Exception(socketService.lastError ?? 'Not connected to server');
      }
      socketService.openRoom(code, playerCount, layout: cornersLayout ? 'corners' : 'auto');
      if (!mounted) return;
      Provider.of<ActivityService>(context, listen: false)
          .log(widget.gameName == null ? "Hosted game $code" : "Hosted ${widget.gameName} ($code)");

      for (final friend in widget.initialPlayers ?? const <String>[]) {
        if (friend != myUsername) socketService.sendInvite(friend, code);
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => connectionStatus = "ERROR");
      ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(backgroundColor: Colors.red, content: Text("Could not create game: $e")));
    }
  }

  void _onRoomEvent(Map<String, dynamic> event) {
    if (!mounted) return;
    final type = event['event'];
    if (type == 'ERROR') {
      setState(() => connectionStatus = "ERROR");
      ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(backgroundColor: Colors.red, content: Text('${event['error']}')));
      return;
    }
    if (type != 'STATE' || '${event['gameCode']}' != gameCode) return;

    final list = (event['players'] as List<dynamic>? ?? [])
        .map((p) => (username: '${p['username']}', slot: (p['slot'] as num).toInt()))
        .toList()
      ..sort((a, b) => a.slot.compareTo(b.slot));

    final current = {for (final p in list) p.username: p.slot};
    final departed = guestStatus.keys.where((u) => !current.containsKey(u)).toList();
    final arrived = <String>[];

    setState(() {
      roomOpen = true;
      if (connectionStatus == "CREATING LOBBY..." || connectionStatus == "CONNECTING...") {
        connectionStatus = "WAITING FOR PLAYERS";
      }
      players = list.map((p) => p.username).toList();
      for (final u in departed) {
        guestStatus.remove(u);
      }
      for (final p in list) {
        if (p.username == myUsername) continue;
        final existing = guestStatus[p.username];
        if (existing == null) {
          guestStatus[p.username] = GuestStatus(playerSlot: p.slot, username: p.username);
          arrived.add(p.username);
        } else {
          existing.playerSlot = p.slot;
        }
      }
    });

    for (final u in departed) {
      _retryTimers.remove(u)?.cancel();
      webRtcService.closePeerConnection(u);
    }
    // A guest who joins while we are already streaming gets an offer now.
    if (isStreamingActive) {
      for (final u in arrived) {
        webRtcService.createOfferForPeer(u);
      }
    }
  }

  // --------------------------------------------------------- peer status
  void _updateGuestStatus(String peerId, {bool? connected, bool? streaming}) {
    final status = guestStatus[peerId];
    if (status == null || !mounted) return;
    setState(() {
      if (connected != null) status.isConnected = connected;
      if (streaming != null) status.isStreaming = streaming;
    });
  }

  void _onPeerState(String peerId, RTCPeerConnectionState state) {
    switch (state) {
      case RTCPeerConnectionState.RTCPeerConnectionStateConnected:
        _retryTimers.remove(peerId)?.cancel();
        _updateGuestStatus(peerId, connected: true, streaming: webRtcService.isSharingScreen);
        _logRtt(peerId);
        break;
      case RTCPeerConnectionState.RTCPeerConnectionStateDisconnected:
      case RTCPeerConnectionState.RTCPeerConnectionStateFailed:
        _updateGuestStatus(peerId, connected: false, streaming: false);
        // Reconnect: if the guest is still in the room, offer again shortly.
        _retryTimers.remove(peerId)?.cancel();
        _retryTimers[peerId] = Timer(const Duration(seconds: 3), () {
          if (mounted && isStreamingActive && guestStatus.containsKey(peerId)) {
            debugPrint('🔁 Re-offering to $peerId');
            webRtcService.createOfferForPeer(peerId);
          }
        });
        break;
      default:
        break;
    }
  }

  Future<void> _logRtt(String peerId) async {
    await Future.delayed(const Duration(seconds: 2));
    final rtt = await webRtcService.roundTripMs(peerId);
    if (rtt != null) debugPrint('⏱️ RTT to $peerId: ${rtt.toStringAsFixed(0)} ms');
  }

  Future<void> _checkAccessibilityPermission() async {
    final enabled = await AccessibilityService.isAccessibilityServiceEnabled();
    if (!mounted) return;
    setState(() => isAccessibilityEnabled = enabled);
  }

  Future<void> _onAccessibilityButton() async {
    await _checkAccessibilityPermission();
    if (!isAccessibilityEnabled) {
      await AccessibilityService.requestAccessibilityPermission();
    }
  }

  // ------------------------------------------------------------ input
  bool get _hostIsLandscape {
    final size = ui.PlatformDispatcher.instance.views.first.physicalSize;
    return size.width >= size.height;
  }

  /// Guests send normalized host-screen coordinates (see screen_regions.dart).
  /// A guest may only touch inside their own region; anything else is dropped.
  void _handleDataMessage(String peerId, Map<String, dynamic> message) async {
    final status = guestStatus[peerId];
    if (status == null) return; // not (or no longer) in the room
    final type = message['type'];
    if (type == 'PING') {
      webRtcService.sendData(peerId, {'type': 'PONG', 't': message['t']});
      return;
    }
    if (type != 'TAP' && type != 'SWIPE') return;

    final region = ScreenRegion.forSlot(
      slot: status.playerSlot,
      playerCount: maxPlayerCount,
      landscape: _hostIsLandscape,
      corners: cornersLayout,
    );
    double? n(String k) => (message[k] as num?)?.toDouble();
    final x1 = n('x'), y1 = n('y');
    if (x1 == null || y1 == null || !region.contains(x1, y1)) {
      debugPrint('🚫 $peerId touched outside P${status.playerSlot} region: ($x1, $y1)');
      return;
    }
    var x2 = x1, y2 = y1;
    var duration = 60;
    if (type == 'SWIPE') {
      final end = region.clamp(Offset(n('x2') ?? x1, n('y2') ?? y1));
      x2 = end.dx;
      y2 = end.dy;
      duration = ((message['durationMs'] as num?)?.toInt() ?? 200).clamp(50, 2000);
    } else if (message['long'] == true) {
      duration = 600;
    }

    status.tapCount++;
    final ok = await AccessibilityService.injectGesture(
        startX: x1, startY: y1, endX: x2, endY: y2, durationMs: duration);
    if (!ok && mounted && isAccessibilityEnabled) {
      setState(() => isAccessibilityEnabled = false);
    }
  }

  // ------------------------------------------------------------ actions
  void _kickPlayer(String name) {
    socketService.sendKick(gameCode, name);
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text("Kicked $name")));
  }

  void _inviteFriend(String name) {
    Navigator.pop(context);
    if (players.length >= maxPlayerCount) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text("Lobby is full!")));
      return;
    }
    socketService.sendInvite(name, gameCode);
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text("Invited $name")));
  }

  Future<void> _startStreaming() async {
    if (isStreamingActive) return;
    if (!isAccessibilityEnabled) {
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text("Enable Accessibility Service to stream")));
      return;
    }

    try {
      setState(() => connectionStatus = "STARTING CAPTURE...");
      await webRtcService.startScreenShare();

      for (final username in guestStatus.keys.toList()) {
        debugPrint('🎬 Offer to ${guestStatus[username]!.playerSlot}: $username');
        await webRtcService.createOfferForPeer(username);
      }

      if (!mounted) return;
      setState(() {
        isStreamingActive = true;
        connectionStatus = "STREAMING";
      });
      if (widget.gamePackage != null) {
        await _openGame();
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text("Stream started. Switch to your game now.")));
      }
    } catch (e) {
      debugPrint('Error starting stream: $e');
      if (!mounted) return;
      setState(() => connectionStatus = "ERROR");
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text("Error: $e")));
    }
  }

  /// Brings the picked game to the front; the stream keeps running behind it.
  Future<void> _openGame() async {
    final pkg = widget.gamePackage;
    if (pkg == null) return;
    final ok = await GameService.launch(pkg);
    if (!mounted || ok) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        backgroundColor: Colors.red,
        content: Text("Couldn't open ${widget.gameName ?? pkg}. Is it installed?")));
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    for (final t in _retryTimers.values) {
      t.cancel();
    }
    socketService.onRoomEvent = null;
    socketService.onSdpSignal = null;
    socketService.onIceCandidate = null;
    socketService.leaveRoom(); // host leaving closes the room for everyone
    AccessibilityService.setBlockedRegions(const []);
    webRtcService.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppTheme.c(context);
    final friendService = Provider.of<FriendService>(context);
    final iconColor = Theme.of(context).iconTheme.color;
    final textColor = Theme.of(context).textTheme.bodyLarge!.color;

    // --- VIEW 1: SELECT PLAYER COUNT ---
    if (!gameStarted) {
      return Scaffold(
        body: DotGridBackground(
          child: SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(24.0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  GestureDetector(
                    onTap: () => Navigator.pop(context),
                    child: Icon(Icons.arrow_back, size: 32, color: iconColor),
                  ),
                  const Spacer(),
                  Center(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text("SELECT PLAYERS", style: Theme.of(context).textTheme.displayLarge),
                        const SizedBox(height: 32),
                        GridView.count(
                          crossAxisCount: 2,
                          shrinkWrap: true,
                          mainAxisSpacing: 20,
                          crossAxisSpacing: 20,
                          childAspectRatio: 1.2,
                          children: [2, 3, 4].map((count) {
                            // FIX: Moved onTap inside NeoCard
                            return NeoCard(
                              color: colors.success,
                              isButton: true,
                              onTap: () => _startGame(count), // <--- Clickable area fixed
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Text(
                                    "$count",
                                    style: Theme.of(context).textTheme.displayLarge?.copyWith(color: Colors.black),
                                  ),
                                  const SizedBox(height: 8),
                                  Text(
                                    count == 2 ? "PLAYERS" : "PLAYERS",
                                    style: Theme.of(context).textTheme.labelSmall?.copyWith(color: Colors.black54),
                                  ),
                                ],
                              ),
                            );
                          }).toList(),
                        ),
                        const SizedBox(height: 24),
                        // Screen layout: how the host screen is split between players
                        GestureDetector(
                          onTap: () => setState(() => cornersLayout = !cornersLayout),
                          child: NeoCard(
                            color: colors.surface,
                            child: Row(
                              children: [
                                Icon(cornersLayout ? Icons.grid_view : Icons.vertical_split, color: iconColor),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(cornersLayout ? "LAYOUT: CORNERS" : "LAYOUT: HALVES",
                                          style: TextStyle(fontFamily: 'Pixer', fontSize: 14, color: textColor)),
                                      Text(
                                        cornersLayout
                                            ? "Each player owns a corner (party games with corner buttons)"
                                            : "2 players split the screen in half (split-screen games)",
                                        style: Theme.of(context).textTheme.labelSmall,
                                      ),
                                    ],
                                  ),
                                ),
                                Switch(value: cornersLayout, onChanged: (v) => setState(() => cornersLayout = v)),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const Spacer(),
                ],
              ),
            ),
          ),
        ),
      );
    }

    // --- VIEW 2: LOBBY ---
    return Scaffold(
      body: DotGridBackground(
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(24.0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // 1. HEADER
                Row(
                  children: [
                    GestureDetector(
                      onTap: () => Navigator.pop(context),
                      child: Icon(Icons.arrow_back, size: 32, color: iconColor),
                    ),
                    const SizedBox(width: 16),
                    Text("LOBBY", style: Theme.of(context).textTheme.displayLarge),
                  ],
                ),
                const SizedBox(height: 30),

                // 2. GAME CODE CARD
                Center(
                  child: NeoCard(
                    color: colors.actionLibrary,
                    child: Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(vertical: 20),
                      child: Column(
                        children: [
                          const Text("GAME CODE", style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Colors.black)),
                          const SizedBox(height: 8),
                          Text(
                            gameCode,
                            style: GoogleFonts.spaceGrotesk(fontSize: 42, fontWeight: FontWeight.w900, letterSpacing: 2, color: Colors.black),
                          ).animate().scale(delay: 200.ms, curve: Curves.elasticOut),
                          const SizedBox(height: 8),

                          GestureDetector(
                            onTap: () {
                              Clipboard.setData(ClipboardData(text: gameCode));
                              ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(content: Text("Code Copied!"))
                              );
                            },
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(4),
                                border: Border.all(color: Colors.black),
                              ),
                              child: const Text("TAP TO COPY", style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: Colors.black)),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),

                if (widget.gameName != null) ...[
                  const SizedBox(height: 16),
                  NeoCard(
                    color: colors.surface,
                    onTap: isStreamingActive ? _openGame : null,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      child: Row(
                        children: [
                          Icon(Icons.sports_esports, color: iconColor),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(widget.gameName!.toUpperCase(),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(fontFamily: 'Pixer', fontSize: 14, color: textColor)),
                          ),
                          Text(isStreamingActive ? "OPEN GAME" : "OPENS WHEN STREAM STARTS",
                              style: Theme.of(context).textTheme.labelSmall),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                ] else
                  const SizedBox(height: 40),
                Text("SQUAD (${players.length}/$maxPlayerCount)", style: Theme.of(context).textTheme.displaySmall),
                const SizedBox(height: 16),

                // 3. PLAYER GRID
                Expanded(
                  child: GridView.builder(
                    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: maxPlayerCount <= 2 ? 1 : 2,
                        mainAxisSpacing: 16,
                        crossAxisSpacing: 16,
                        childAspectRatio: 1.3
                    ),
                    itemCount: maxPlayerCount,
                    itemBuilder: (context, index) {
                      final slotNum = index + 1;
                      final isOccupied = index < players.length;
                      final name = isOccupied ? players[index] : "WAITING...";
                      final isMe = name == myUsername;
                      // Host (P1) has no guest status
                      final status = isMe ? null : guestStatus[name];

                      if (!isOccupied) {
                        // --- EMPTY SLOT (INVITE BUTTON) ---
                        return GestureDetector(
                          onTap: () => _showInviteDialog(context, friendService),
                          child: Container(
                            decoration: BoxDecoration(
                              border: Border.all(width: 2, style: BorderStyle.solid, color: colors.outline.withValues(alpha: 0.3)),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Center(
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Icon(Icons.add, color: colors.outline),
                                  const SizedBox(height: 4),
                                  Text("INVITE", style: TextStyle(fontFamily: 'Pixer', fontSize: 12, color: colors.outline)),
                                ],
                              ),
                            ),
                          ),
                        );
                      }

                      // --- FILLED SLOT ---
                      return Stack(
                        children: [
                          Container(
                            width: double.infinity,
                            height: double.infinity,
                            decoration: BoxDecoration(
                              color: colors.surface,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(width: 2, color: colors.outline),
                            ),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(Icons.person, size: 32, color: iconColor),
                                const SizedBox(height: 8),
                                Text(
                                    isMe ? "$name (YOU)" : name,
                                    style: TextStyle(fontFamily: 'Pixer', fontSize: 14, color: textColor)
                                ),
                                Text(
                                    "P${isMe ? 1 : (status?.playerSlot ?? slotNum)}",
                                    style: TextStyle(fontFamily: 'Pixer', fontSize: 10, color: textColor)
                                ),
                                const SizedBox(height: 4),
                                if (status != null)
                                  Row(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      Icon(
                                        status.isConnected ? Icons.cloud_done : Icons.cloud_off,
                                        size: 12,
                                        color: status.isConnected ? AppTheme.matrixGreen : Colors.grey,
                                      ),
                                      const SizedBox(width: 4),
                                      Text(
                                        status.isStreaming ? "LIVE" : "IDLE",
                                        style: TextStyle(
                                          fontFamily: 'Pixer',
                                          fontSize: 10,
                                          color: status.isStreaming ? AppTheme.matrixGreen : Colors.grey,
                                        ),
                                      ),
                                    ],
                                  ),
                              ],
                            ),
                          ),

                          // Kick Button (Red X)
                          if (!isMe)
                            Positioned(
                              top: 8,
                              right: 8,
                              child: GestureDetector(
                                onTap: () => _kickPlayer(name),
                                child: Container(
                                  padding: const EdgeInsets.all(4),
                                  decoration: BoxDecoration(
                                      color: AppTheme.hotPink,
                                      shape: BoxShape.circle,
                                      border: Border.all(color: Colors.white, width: 1.5)
                                  ),
                                  child: const Icon(Icons.close, size: 12, color: Colors.white),
                                ),
                              ),
                            ),
                        ],
                      );
                    },
                  ),
                ),

                // 4. START STREAM BUTTON
                Row(
                  children: [
                    Expanded(
                      child: NeoCard(
                        color: colors.actionHost,
                        isButton: true,
                        onTap: isAccessibilityEnabled && roomOpen ? _startStreaming : null,
                        child: Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                isStreamingActive ? "STREAMING" : "START STREAM",
                                style: Theme.of(context).textTheme.displayMedium!.copyWith(color: Colors.black),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                connectionStatus,
                                style: Theme.of(context).textTheme.labelSmall!.copyWith(color: Colors.black54),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    NeoCard(
                      color: isAccessibilityEnabled ? AppTheme.matrixGreen : AppTheme.hotPink,
                      isButton: true,
                      onTap: _onAccessibilityButton,
                      child: Icon(
                        isAccessibilityEnabled ? Icons.check : Icons.warning,
                        color: Colors.white,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _showInviteDialog(BuildContext context, FriendService service) {
    final colors = AppTheme.c(context);
    showDialog(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: Colors.transparent,
        child: NeoCard(
          color: Theme.of(context).scaffoldBackgroundColor,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text("INVITE FRIEND", style: Theme.of(context).textTheme.displayMedium),
              const SizedBox(height: 20),

              ...service.friends.where((f) => !players.contains(f.name)).map((f) =>
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: NeoCard(
                      color: colors.surface,
                      onTap: () => _inviteFriend(f.name),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(f.name, style: Theme.of(context).textTheme.bodyLarge),
                          Icon(Icons.add_circle_outline, color: colors.accentIcon)
                        ],
                      ),
                    ),
                  )
              ),

              if (service.friends.every((f) => players.contains(f.name)))
                const Padding(
                  padding: EdgeInsets.all(10),
                  child: Text("All friends are here!", style: TextStyle(fontFamily: 'Pixer')),
                ),

              const SizedBox(height: 10),
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text("CANCEL"),
              )
            ],
          ),
        ),
      ),
    );
  }
}