package com.syncd.syncd_backend.realtime;

import org.springframework.stereotype.Component;

import java.time.Duration;
import java.time.Instant;
import java.util.*;
import java.util.concurrent.ConcurrentHashMap;

/**
 * Game invites that are still worth answering, so a friend who was offline
 * or not looking sees them in the app's inbox (GET /api/invites).
 * An invite counts while its room is open, the friend isn't in it yet, it is
 * under 30 minutes old and it hasn't been dismissed.
 */
@Component
public class InviteRegistry {

    public static final Duration TTL = Duration.ofMinutes(30);

    public record Invite(String fromUser, String gameCode, Instant sentAt) {}

    private final Map<String, List<Invite>> byUser = new ConcurrentHashMap<>();
    private final RoomRegistry rooms;

    public InviteRegistry(RoomRegistry rooms) {
        this.rooms = rooms;
    }

    public void add(String toUser, String fromUser, String gameCode) {
        List<Invite> list = byUser.computeIfAbsent(toUser, k -> Collections.synchronizedList(new ArrayList<>()));
        synchronized (list) {
            list.removeIf(i -> i.gameCode().equals(gameCode));
            list.add(new Invite(fromUser, gameCode, Instant.now()));
        }
    }

    public List<Invite> pending(String user) {
        List<Invite> list = byUser.get(user);
        if (list == null) return List.of();
        Instant cutoff = Instant.now().minus(TTL);
        synchronized (list) {
            list.removeIf(i -> {
                Room room = rooms.get(i.gameCode());
                return i.sentAt().isBefore(cutoff) || room == null || room.contains(user);
            });
            List<Invite> out = new ArrayList<>(list);
            out.sort(Comparator.comparing(Invite::sentAt).reversed());
            return out;
        }
    }

    public void dismiss(String user, String gameCode) {
        List<Invite> list = byUser.get(user);
        if (list == null) return;
        String code = RoomRegistry.normalize(gameCode);
        synchronized (list) {
            list.removeIf(i -> i.gameCode().equals(code));
        }
    }
}
