package com.syncd.syncd_backend.dto;

/**
 * Chat message over WebSocket.
 *
 * Client -> server (/app/chat/send): { "to": "...", "text": "..." }
 * Server -> recipient (/user/queue/messages): { "from", "to", "text", "timestamp" }
 *
 * "from" and "timestamp" are always set by the server from the authenticated
 * session; anything the client puts there is overwritten.
 */
public class ChatMessage {

    private String from;
    private String to;
    private String text;
    private String timestamp;

    public String getFrom() { return from; }
    public void setFrom(String from) { this.from = from; }

    public String getTo() { return to; }
    public void setTo(String to) { this.to = to; }

    public String getText() { return text; }
    public void setText(String text) { this.text = text; }

    public String getTimestamp() { return timestamp; }
    public void setTimestamp(String timestamp) { this.timestamp = timestamp; }
}
