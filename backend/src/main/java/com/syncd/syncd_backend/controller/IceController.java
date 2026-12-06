package com.syncd.syncd_backend.controller;

import org.springframework.beans.factory.annotation.Value;
import org.springframework.web.bind.annotation.*;

import java.util.*;

/**
 * GET /api/ice -> {"iceServers": [...]} for WebRTC.
 *
 * STUN is always included. A TURN relay (needed when two homes can't connect
 * directly, e.g. some mobile networks) is added when these environment
 * variables are set on the server, so it can change without a new app build:
 *   TURN_URLS        comma-separated, e.g. turn:a.relay.metered.ca:80,turns:a.relay.metered.ca:443?transport=tcp
 *   TURN_USERNAME
 *   TURN_CREDENTIAL
 */
@RestController
@RequestMapping("/api/ice")
@CrossOrigin(origins = "*")
public class IceController {

    private final String turnUrls;
    private final String turnUsername;
    private final String turnCredential;

    public IceController(@Value("${TURN_URLS:}") String turnUrls,
                         @Value("${TURN_USERNAME:}") String turnUsername,
                         @Value("${TURN_CREDENTIAL:}") String turnCredential) {
        this.turnUrls = turnUrls;
        this.turnUsername = turnUsername;
        this.turnCredential = turnCredential;
    }

    @GetMapping
    public Map<String, Object> iceServers() {
        List<Map<String, Object>> servers = new ArrayList<>();
        servers.add(Map.of("urls", List.of("stun:stun.l.google.com:19302", "stun:stun1.l.google.com:19302")));

        List<String> urls = Arrays.stream(turnUrls.split(","))
                .map(String::trim)
                .filter(u -> !u.isEmpty())
                .toList();
        if (!urls.isEmpty()) {
            Map<String, Object> turn = new LinkedHashMap<>();
            turn.put("urls", urls);
            turn.put("username", turnUsername);
            turn.put("credential", turnCredential);
            servers.add(turn);
        }
        return Map.of("iceServers", servers);
    }
}
