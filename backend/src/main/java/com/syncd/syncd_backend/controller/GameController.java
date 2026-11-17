package com.syncd.syncd_backend.controller;

import com.syncd.syncd_backend.dto.*;
import com.syncd.syncd_backend.model.Squad;
import com.syncd.syncd_backend.realtime.InviteRegistry;
import com.syncd.syncd_backend.realtime.Room;
import com.syncd.syncd_backend.realtime.RoomRegistry;
import com.syncd.syncd_backend.repository.SquadRepository;
import com.syncd.syncd_backend.service.ChatService;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.messaging.handler.annotation.MessageMapping;
import org.springframework.messaging.handler.annotation.Payload;
import org.springframework.messaging.simp.SimpMessagingTemplate;
import org.springframework.stereotype.Controller;

import java.security.Principal;
import java.time.LocalDateTime;

/**
 * WebSocket (STOMP) real-time engine.
 *
 * Client sends to         Server delivers to
 * /app/chat/send          /user/{to}/queue/messages
 * /app/room/open|join|leave|kick  /topic/room/{code} (+ /user/queue/room reply)
 * /app/game/signal/sdp    /user/{peerId}/queue/webrtc/sdp
 * /app/game/signal/ice    /user/{peerId}/queue/webrtc/ice
 * /app/game/input         /topic/game/{code}
 * /app/game/invite        /user/{toUser}/queue/invites
 * /app/game/state         /topic/game/{code}
 *
 * Every peerId / toUser is a real USERNAME (the Principal name set by
 * WebSocketAuthInterceptor), never "host" or "guest_1".
 */
@Controller
public class GameController {

    private static final Logger log = LoggerFactory.getLogger(GameController.class);
    private static final int MAX_CHAT_LENGTH = 2000;

    @Autowired
    private SimpMessagingTemplate messagingTemplate;

    @Autowired
    private ChatService chatService;

    @Autowired
    private RoomRegistry rooms;

    @Autowired
    private SquadRepository squadRepository;

    @Autowired
    private InviteRegistry invites;

    // --- 1. REAL-TIME CHAT ---
    @MessageMapping("/chat/send")
    public void sendChatMessage(@Payload ChatMessage chatMessage, Principal principal) {
        String fromUser = principal.getName();
        String to = chatMessage.getTo();
        String text = chatMessage.getText();
        if (to == null || to.isBlank() || text == null || text.isBlank()) return;
        if (text.length() > MAX_CHAT_LENGTH) text = text.substring(0, MAX_CHAT_LENGTH);

        ChatMessage out = new ChatMessage();
        out.setFrom(fromUser);
        out.setTo(to);
        out.setText(text);
        out.setTimestamp(LocalDateTime.now().toString());

        // Squad group chat: to = "squad:<id>", delivered to every other member.
        if (to.startsWith(SQUAD_PREFIX)) {
            Squad squad = squadOf(to);
            if (squad == null || !squad.getMembers().contains(fromUser)) {
                log.warn("Dropped squad message from {} to {} (not a member)", fromUser, to);
                return;
            }
            chatService.saveMessage(fromUser, to, text);
            for (String member : squad.getMembers()) {
                if (!member.equals(fromUser)) {
                    messagingTemplate.convertAndSendToUser(member, "/queue/messages", out);
                }
            }
            return;
        }

        chatService.saveMessage(fromUser, to, text);
        messagingTemplate.convertAndSendToUser(to, "/queue/messages", out);
    }

    public static final String SQUAD_PREFIX = "squad:";

    private Squad squadOf(String to) {
        try {
            return squadRepository.findById(Long.parseLong(to.substring(SQUAD_PREFIX.length()))).orElse(null);
        } catch (NumberFormatException e) {
            return null;
        }
    }

    // --- 2. ROOMS (live lobby: who is in, which slot) ---
    @MessageMapping("/room/open")
    public void openRoom(@Payload RoomRequest req, Principal principal) {
        String user = principal.getName();
        RoomRegistry.Result r = rooms.open(req.getGameCode(), user, req.getMaxPlayers(), req.getLayout());
        replyAndBroadcast(user, req.getGameCode(), r);
    }

    @MessageMapping("/room/join")
    public void joinRoom(@Payload RoomRequest req, Principal principal) {
        String user = principal.getName();
        RoomRegistry.Result r = rooms.join(req.getGameCode(), user, req.getPreferredSlot());
        if (r.room != null) log.info("🎮 {} joined room {} as P{}", user, r.room.getGameCode(), r.slot);
        replyAndBroadcast(user, req.getGameCode(), r);
    }

    @MessageMapping("/room/leave")
    public void leaveRoom(@Payload RoomRequest req, Principal principal) {
        Room room = rooms.leave(req.getGameCode(), principal.getName());
        if (room == null) return;
        boolean closed = rooms.isClosed(room);
        messagingTemplate.convertAndSend("/topic/room/" + room.getGameCode(),
                rooms.snapshot(room, closed ? "CLOSED" : "STATE"));
    }

    @MessageMapping("/room/kick")
    public void kickFromRoom(@Payload RoomRequest req, Principal principal) {
        Room room = rooms.kick(req.getGameCode(), principal.getName(), req.getUsername());
        if (room == null) return;
        log.info("🥾 {} kicked {} from {}", principal.getName(), req.getUsername(), room.getGameCode());
        messagingTemplate.convertAndSend("/topic/room/" + room.getGameCode(), rooms.snapshot(room, "STATE"));
    }

    private void replyAndBroadcast(String user, String gameCode, RoomRegistry.Result r) {
        if (r.error != null) {
            log.warn("⚠️ Room request from {} for {} failed: {}", user, gameCode, r.error);
            messagingTemplate.convertAndSendToUser(user, "/queue/room",
                    RoomEvent.error(RoomRegistry.normalize(gameCode), r.error));
            return;
        }
        RoomEvent state = rooms.snapshot(r.room, "STATE");
        messagingTemplate.convertAndSendToUser(user, "/queue/room", state);
        messagingTemplate.convertAndSend("/topic/room/" + r.room.getGameCode(), state);
    }

    // --- 3. GAME INPUTS (virtual controller fallback over the server) ---
    @MessageMapping("/game/input")
    public void handleGameInput(@Payload GameInput gameInput, Principal principal) {
        Room room = rooms.get(gameInput.getGameCode());
        if (room == null || !room.contains(principal.getName())) return;
        // Never trust the client's slot: use the one the server assigned.
        Integer slot = room.slotOf(principal.getName());
        gameInput.setPlayerSlot(slot == null ? 0 : slot);
        gameInput.setGameCode(room.getGameCode());
        messagingTemplate.convertAndSend("/topic/game/" + room.getGameCode(), gameInput);
    }

    // --- 4. WEBRTC SIGNALING ---
    @MessageMapping("/game/signal/sdp")
    public void forwardSdpSignal(@Payload SdpSignal signal, Principal principal) {
        String from = principal.getName();
        String to = signal.target();
        if (to == null || !rooms.canSignal(signal.getGameCode(), from, to)) {
            log.warn("🚫 Dropped SDP from {} to {} (not host/guest of the same room)", from, to);
            return;
        }
        signal.setFromUser(from);
        log.info("📤 SDP {} {} -> {}", signal.getType(), from, to);
        messagingTemplate.convertAndSendToUser(to, "/queue/webrtc/sdp", signal);
    }

    @MessageMapping("/game/signal/ice")
    public void forwardIceCandidate(@Payload IceCandidateSignal signal, Principal principal) {
        String from = principal.getName();
        String to = signal.target();
        if (to == null || !rooms.canSignal(signal.getGameCode(), from, to)) return;
        signal.setFromUser(from);
        messagingTemplate.convertAndSendToUser(to, "/queue/webrtc/ice", signal);
    }

    // --- 5. INVITES ---
    @MessageMapping("/game/invite")
    public void sendGameInvite(@Payload GameInvite invite, Principal principal) {
        if (invite.getToUser() == null || invite.getGameCode() == null) return;
        String from = principal.getName();
        Room room = rooms.get(invite.getGameCode());
        // Only someone in an open room can invite to it.
        if (room == null || !room.contains(from)) {
            log.warn("Dropped invite from {} to {} for {} (no such room or not in it)", from, invite.getToUser(), invite.getGameCode());
            return;
        }
        invites.add(invite.getToUser(), from, room.getGameCode());
        GameInviteNotification notification = new GameInviteNotification(from, room.getGameCode());
        messagingTemplate.convertAndSendToUser(invite.getToUser(), "/queue/invites", notification);
    }

    // --- 6. STATE SYNC (host only) ---
    @MessageMapping("/game/state")
    public void handleGameState(@Payload GameState gameState, Principal principal) {
        Room room = rooms.get(gameState.getGameCode());
        if (room == null || !room.getHost().equals(principal.getName())) return;
        messagingTemplate.convertAndSend("/topic/game/" + room.getGameCode(), gameState);
    }
}
