package com.syncd.syncd_backend.realtime;

import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.context.event.EventListener;
import org.springframework.messaging.simp.SimpMessagingTemplate;
import org.springframework.messaging.simp.user.SimpUser;
import org.springframework.messaging.simp.user.SimpUserRegistry;
import org.springframework.stereotype.Component;
import org.springframework.web.socket.messaging.SessionDisconnectEvent;

import java.security.Principal;

/**
 * When a WebSocket session drops (app closed, network lost), remove the user
 * from their rooms and tell the remaining players. If the host drops, the
 * room is closed and guests get a CLOSED event.
 *
 * A guest that reconnects simply sends /app/room/join again and gets a slot
 * back (the same one if it is still free).
 */
@Component
public class RoomPresenceListener {

    private static final Logger log = LoggerFactory.getLogger(RoomPresenceListener.class);

    private final RoomRegistry registry;
    private final SimpMessagingTemplate messaging;
    private final SimpUserRegistry userRegistry;

    public RoomPresenceListener(RoomRegistry registry, SimpMessagingTemplate messaging,
                                SimpUserRegistry userRegistry) {
        this.registry = registry;
        this.messaging = messaging;
        this.userRegistry = userRegistry;
    }

    @EventListener
    public void onDisconnect(SessionDisconnectEvent event) {
        Principal user = event.getUser();
        if (user == null) return;
        String username = user.getName();

        // If the user already reconnected on a new session, keep them in the room.
        SimpUser simpUser = userRegistry.getUser(username);
        if (simpUser != null && simpUser.getSessions().stream()
                .anyMatch(s -> !s.getId().equals(event.getSessionId()))) {
            return;
        }

        for (Room room : registry.roomsOf(username)) {
            Room left = registry.leave(room.getGameCode(), username);
            if (left == null) continue;
            boolean closed = registry.isClosed(left);
            log.info("👋 {} disconnected from room {}{}", username, left.getGameCode(), closed ? " (room closed)" : "");
            messaging.convertAndSend("/topic/room/" + left.getGameCode(),
                    registry.snapshot(left, closed ? "CLOSED" : "STATE"));
        }
    }
}
