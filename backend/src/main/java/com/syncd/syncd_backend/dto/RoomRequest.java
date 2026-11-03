package com.syncd.syncd_backend.dto;

/**
 * Client -> server request for the real-time room channel.
 *
 * /app/room/open  { gameCode, maxPlayers, layout? } (host only; layout = auto|corners)
 * /app/room/join  { gameCode, preferredSlot? }    (guest)
 * /app/room/leave { gameCode }
 * /app/room/kick  { gameCode, username }          (host only)
 */
public class RoomRequest {

    private String gameCode;
    private Integer maxPlayers;
    private Integer preferredSlot;
    private String username;
    private String layout;

    public String getLayout() { return layout; }
    public void setLayout(String layout) { this.layout = layout; }

    public String getUsername() { return username; }
    public void setUsername(String username) { this.username = username; }

    public String getGameCode() { return gameCode; }
    public void setGameCode(String gameCode) { this.gameCode = gameCode; }

    public Integer getMaxPlayers() { return maxPlayers; }
    public void setMaxPlayers(Integer maxPlayers) { this.maxPlayers = maxPlayers; }

    public Integer getPreferredSlot() { return preferredSlot; }
    public void setPreferredSlot(Integer preferredSlot) { this.preferredSlot = preferredSlot; }
}
