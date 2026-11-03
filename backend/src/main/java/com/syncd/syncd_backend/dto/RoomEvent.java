package com.syncd.syncd_backend.dto;

import java.util.List;

/**
 * Server -> client room event.
 *
 * Broadcast to /topic/room/{gameCode} on every change, and sent privately to
 * /user/queue/room as the reply to open/join (including errors).
 *
 * event: STATE | CLOSED | ERROR
 */
public class RoomEvent {

    public static class Player {
        private String username;
        private int slot;
        private boolean host;

        public Player() {}
        public Player(String username, int slot, boolean host) {
            this.username = username;
            this.slot = slot;
            this.host = host;
        }

        public String getUsername() { return username; }
        public void setUsername(String username) { this.username = username; }
        public int getSlot() { return slot; }
        public void setSlot(int slot) { this.slot = slot; }
        public boolean isHost() { return host; }
        public void setHost(boolean host) { this.host = host; }
    }

    private String event;
    private String gameCode;
    private String host;
    private int maxPlayers;
    private String layout;
    private List<Player> players;
    private String error;

    public static RoomEvent error(String gameCode, String message) {
        RoomEvent e = new RoomEvent();
        e.event = "ERROR";
        e.gameCode = gameCode;
        e.error = message;
        e.players = List.of();
        return e;
    }

    public String getEvent() { return event; }
    public void setEvent(String event) { this.event = event; }
    public String getGameCode() { return gameCode; }
    public void setGameCode(String gameCode) { this.gameCode = gameCode; }
    public String getHost() { return host; }
    public void setHost(String host) { this.host = host; }
    public String getLayout() { return layout; }
    public void setLayout(String layout) { this.layout = layout; }
    public int getMaxPlayers() { return maxPlayers; }
    public void setMaxPlayers(int maxPlayers) { this.maxPlayers = maxPlayers; }
    public List<Player> getPlayers() { return players; }
    public void setPlayers(List<Player> players) { this.players = players; }
    public String getError() { return error; }
    public void setError(String error) { this.error = error; }
}
