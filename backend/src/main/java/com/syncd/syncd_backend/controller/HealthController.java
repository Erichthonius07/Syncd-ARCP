package com.syncd.syncd_backend.controller;

import com.syncd.syncd_backend.repository.UserRepository;
import org.springframework.web.bind.annotation.*;

import java.time.Instant;
import java.util.LinkedHashMap;
import java.util.Map;

/**
 * GET /api/health -> {status, time, database, users}
 * Used by the app's API CHECK screen to tell "server down" from "app bug".
 */
@RestController
@RequestMapping("/api/health")
@CrossOrigin(origins = "*")
public class HealthController {

    private final UserRepository users;

    public HealthController(UserRepository users) {
        this.users = users;
    }

    @GetMapping
    public Map<String, Object> health() {
        Map<String, Object> out = new LinkedHashMap<>();
        out.put("status", "ok");
        out.put("time", Instant.now().toString());
        try {
            out.put("users", users.count());
            out.put("database", "ok");
        } catch (Exception e) {
            out.put("database", "error: " + e.getMessage());
        }
        return out;
    }
}
