package com.syncd.syncd_backend.controller;

import org.springframework.messaging.simp.user.SimpUserRegistry;
import org.springframework.web.bind.annotation.*;

import java.util.Arrays;
import java.util.List;

/**
 * Who is online right now = who has an open, authenticated WebSocket session.
 *
 * GET /api/presence?usernames=alice,bob  ->  ["alice"]
 */
@RestController
@RequestMapping("/api/presence")
@CrossOrigin(origins = "*")
public class PresenceController {

    private final SimpUserRegistry userRegistry;

    public PresenceController(SimpUserRegistry userRegistry) {
        this.userRegistry = userRegistry;
    }

    @GetMapping
    public List<String> online(@RequestParam String usernames) {
        return Arrays.stream(usernames.split(","))
                .map(String::trim)
                .filter(u -> !u.isEmpty() && userRegistry.getUser(u) != null)
                .distinct()
                .toList();
    }
}
