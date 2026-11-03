package com.syncd.syncd_backend.dto;

/**
 * WebRTC SDP offer/answer relayed between two members of the same room.
 *
 * peerId   = the TARGET's real username (host or guest). Required.
 * toUser   = legacy alias of peerId.
 * fromUser = set by the server from the authenticated session.
 * type     = "offer" or "answer" (raw SDP text does not say which it is).
 */
public class SdpSignal {

    private String gameCode;
    private String peerId;
    private String toUser;
    private String fromUser;
    private String type;
    private String sdp;

    public String getGameCode() { return gameCode; }
    public void setGameCode(String gameCode) { this.gameCode = gameCode; }

    public String getPeerId() { return peerId; }
    public void setPeerId(String peerId) { this.peerId = peerId; }

    public String getToUser() { return toUser; }
    public void setToUser(String toUser) { this.toUser = toUser; }

    public String getFromUser() { return fromUser; }
    public void setFromUser(String fromUser) { this.fromUser = fromUser; }

    public String getType() { return type; }
    public void setType(String type) { this.type = type; }

    public String getSdp() { return sdp; }
    public void setSdp(String sdp) { this.sdp = sdp; }

    /** The username this signal should be delivered to. */
    public String target() { return peerId != null && !peerId.isBlank() ? peerId : toUser; }
}
