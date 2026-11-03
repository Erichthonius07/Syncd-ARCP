package com.syncd.syncd_backend.realtime;

import com.syncd.syncd_backend.dto.RoomEvent;
import org.springframework.stereotype.Component;

import java.util.ArrayList;
import java.util.List;
import java.util.Map;
import java.util.concurrent.ConcurrentHashMap;

/**
 * In-memory registry of live rooms. This is the server-side source of truth
 * for who is in which room and in which slot, and is what signaling and
 * input relay are validated against.
 *
 * (The persistent Lobby entity owned by the REST side is still created via
 * POST /api/lobby/create; this registry tracks the live session on top of it.)
 */
@Component
public class RoomRegistry {

    private final Map<String, Room> rooms = new ConcurrentHashMap<>();

    public static class Result {
        public final Room room;
        public final String error;
        public final int slot;
        Result(Room room, String error, int slot) { this.room = room; this.error = error; this.slot = slot; }
        static Result ok(Room r, int slot) { return new Result(r, null, slot); }
        static Result fail(String error) { return new Result(null, error, -1); }
    }

    public static String normalize(String gameCode) {
        return gameCode == null ? null : gameCode.trim().toUpperCase();
    }

    public Room get(String gameCode) {
        String code = normalize(gameCode);
        return code == null ? null : rooms.get(code);
    }

    /** Host opens (or re-opens after reconnect) a room. */
    public Result open(String gameCode, String host, Integer maxPlayers, String layout) {
        String code = normalize(gameCode);
        if (code == null || code.isEmpty()) return Result.fail("gameCode is required");
        int max = maxPlayers == null ? Room.MAX_PLAYERS : maxPlayers;
        if (max < Room.MIN_PLAYERS || max > Room.MAX_PLAYERS) {
            return Result.fail("maxPlayers must be between " + Room.MIN_PLAYERS + " and " + Room.MAX_PLAYERS);
        }
        Room existing = rooms.get(code);
        if (existing != null) {
            if (!existing.getHost().equals(host)) return Result.fail("Room " + code + " belongs to another host");
            return Result.ok(existing, 1); // host reconnect: keep guests
        }
        String l = "corners".equalsIgnoreCase(layout) ? "corners" : "auto";
        Room room = new Room(code, host, max, l);
        rooms.put(code, room);
        return Result.ok(room, 1);
    }

    public Result join(String gameCode, String username, Integer preferredSlot) {
        Room room = get(gameCode);
        if (room == null) return Result.fail("Room not found or host is offline");
        synchronized (room) {
            if (room.getHost().equals(username)) return Result.ok(room, 1);
            int slot = room.seat(username, preferredSlot);
            if (slot < 0) return Result.fail("Room is full (" + room.getMaxPlayers() + " players)");
            return Result.ok(room, slot);
        }
    }

    /** @return the room the user left, or null. If the host left, the room is closed. */
    public Room leave(String gameCode, String username) {
        Room room = get(gameCode);
        if (room == null) return null;
        synchronized (room) {
            if (room.getHost().equals(username)) {
                rooms.remove(room.getGameCode());
                return room;
            }
            return room.remove(username) ? room : null;
        }
    }

    /** Host removes a guest. @return the room, or null if not allowed. */
    public Room kick(String gameCode, String host, String guest) {
        Room room = get(gameCode);
        if (room == null || !room.getHost().equals(host) || host.equals(guest)) return null;
        return room.remove(guest) ? room : null;
    }

    /** All rooms the user is in (used on WebSocket disconnect). */
    public List<Room> roomsOf(String username) {
        List<Room> out = new ArrayList<>();
        for (Room r : rooms.values()) {
            if (r.contains(username)) out.add(r);
        }
        return out;
    }

    public boolean isClosed(Room room) {
        return rooms.get(room.getGameCode()) != room;
    }

    public RoomEvent snapshot(Room room, String eventName) {
        synchronized (room) {
            return room.toEvent(eventName);
        }
    }

    /** True if both users are in the same live room and one of them is the host. */
    public boolean canSignal(String gameCode, String from, String to) {
        Room room = gameCode != null ? get(gameCode) : null;
        if (room != null) return pairOk(room, from, to);
        // gameCode missing: accept if ANY live room links the two users.
        for (Room r : rooms.values()) {
            if (pairOk(r, from, to)) return true;
        }
        return false;
    }

    private boolean pairOk(Room room, String from, String to) {
        synchronized (room) {
            if (!room.contains(from) || !room.contains(to) || from.equals(to)) return false;
            return room.getHost().equals(from) || room.getHost().equals(to);
        }
    }
}
