package com.syncd.syncd_backend.realtime;

import com.syncd.syncd_backend.dto.RoomEvent;

import java.util.ArrayList;
import java.util.List;
import java.util.Map;
import java.util.TreeMap;

/**
 * Live (in-memory) state of one game room. The host is always slot 1 (P1);
 * guests take slots 2..maxPlayers. Methods are synchronized because rooms
 * are touched from several WebSocket threads at once.
 */
public class Room {

    public static final int MIN_PLAYERS = 2;
    public static final int MAX_PLAYERS = 4;

    private final String gameCode;
    private final String host;
    private final int maxPlayers;
    /** "auto" (halves for 2 players, quadrants for 3-4) or "corners" (always quadrants). */
    private final String layout;
    /** slot -> username, host included at slot 1. */
    private final TreeMap<Integer, String> slots = new TreeMap<>();

    Room(String gameCode, String host, int maxPlayers, String layout) {
        this.gameCode = gameCode;
        this.host = host;
        this.maxPlayers = maxPlayers;
        this.layout = layout;
        slots.put(1, host);
    }

    public String getGameCode() { return gameCode; }
    public String getHost() { return host; }
    public int getMaxPlayers() { return maxPlayers; }
    public String getLayout() { return layout; }

    public synchronized boolean contains(String username) { return slots.containsValue(username); }

    public synchronized Integer slotOf(String username) {
        for (Map.Entry<Integer, String> e : slots.entrySet()) {
            if (e.getValue().equals(username)) return e.getKey();
        }
        return null;
    }

    /**
     * Seats a guest. Re-joining returns the same slot (reconnect).
     * @return the assigned slot, or -1 if the room is full.
     */
    synchronized int seat(String username, Integer preferredSlot) {
        Integer existing = slotOf(username);
        if (existing != null) return existing;
        if (preferredSlot != null && preferredSlot >= 2 && preferredSlot <= maxPlayers
                && !slots.containsKey(preferredSlot)) {
            slots.put(preferredSlot, username);
            return preferredSlot;
        }
        for (int s = 2; s <= maxPlayers; s++) {
            if (!slots.containsKey(s)) {
                slots.put(s, username);
                return s;
            }
        }
        return -1;
    }

    synchronized boolean remove(String username) {
        Integer slot = slotOf(username);
        if (slot == null) return false;
        slots.remove(slot);
        return true;
    }

    synchronized RoomEvent toEvent(String eventName) {
        RoomEvent e = new RoomEvent();
        e.setEvent(eventName);
        e.setGameCode(gameCode);
        e.setHost(host);
        e.setMaxPlayers(maxPlayers);
        e.setLayout(layout);
        List<RoomEvent.Player> players = new ArrayList<>();
        slots.forEach((slot, user) -> players.add(new RoomEvent.Player(user, slot, user.equals(host))));
        e.setPlayers(players);
        return e;
    }
}
