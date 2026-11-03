package com.syncd.syncd_backend.dto;

/**
 * WebRTC ICE candidate relayed between two members of the same room.
 *
 * sdpMid / sdpMLineIndex are needed by the receiver to attach the candidate
 * to the right media section (video vs data channel).
 */
public class IceCandidateSignal {

    private String gameCode;
    private String peerId;
    private String toUser;
    private String fromUser;
    private String candidate;
    private String sdpMid;
    private Integer sdpMLineIndex;

    public String getGameCode() { return gameCode; }
    public void setGameCode(String gameCode) { this.gameCode = gameCode; }

    public String getPeerId() { return peerId; }
    public void setPeerId(String peerId) { this.peerId = peerId; }

    public String getToUser() { return toUser; }
    public void setToUser(String toUser) { this.toUser = toUser; }

    public String getFromUser() { return fromUser; }
    public void setFromUser(String fromUser) { this.fromUser = fromUser; }

    public String getCandidate() { return candidate; }
    public void setCandidate(String candidate) { this.candidate = candidate; }

    public String getSdpMid() { return sdpMid; }
    public void setSdpMid(String sdpMid) { this.sdpMid = sdpMid; }

    public Integer getSdpMLineIndex() { return sdpMLineIndex; }
    public void setSdpMLineIndex(Integer sdpMLineIndex) { this.sdpMLineIndex = sdpMLineIndex; }

    public String target() { return peerId != null && !peerId.isBlank() ? peerId : toUser; }
}
