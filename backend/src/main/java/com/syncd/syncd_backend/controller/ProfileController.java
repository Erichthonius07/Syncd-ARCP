package com.syncd.syncd_backend.controller;

import com.syncd.syncd_backend.config.CurrentUser;
import com.syncd.syncd_backend.model.User;
import com.syncd.syncd_backend.repository.UserRepository;
import org.springframework.http.HttpStatus;
import org.springframework.security.crypto.bcrypt.BCryptPasswordEncoder;
import org.springframework.web.bind.annotation.*;
import org.springframework.web.server.ResponseStatusException;

import java.util.*;

/**
 * GET  /api/users/me                                   -> {username, email, avatar}
 * PUT  /api/users/me/avatar {avatar}                   -> {username, email, avatar}
 * POST /api/users/me/password {currentPassword, newPassword}
 * GET  /api/users/avatars?usernames=a,b                -> {"a": "👾"} (only users who picked one)
 */
@RestController
@RequestMapping("/api/users")
@CrossOrigin(origins = "*")
public class ProfileController {

    private final UserRepository users;
    private final CurrentUser currentUser;
    private final BCryptPasswordEncoder encoder;

    public ProfileController(UserRepository users, CurrentUser currentUser, BCryptPasswordEncoder encoder) {
        this.users = users;
        this.currentUser = currentUser;
        this.encoder = encoder;
    }

    @GetMapping("/me")
    public Map<String, Object> me(@RequestHeader(value = "Authorization", required = false) String auth) {
        return view(load(currentUser.require(auth)));
    }

    @PutMapping("/me/avatar")
    public Map<String, Object> setAvatar(@RequestHeader(value = "Authorization", required = false) String auth,
                                         @RequestBody Map<String, String> body) {
        User user = load(currentUser.require(auth));
        String avatar = body.getOrDefault("avatar", "").trim();
        if (avatar.isEmpty() || avatar.length() > 16) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "Pick an icon");
        }
        user.setAvatar(avatar);
        return view(users.save(user));
    }

    @PostMapping("/me/password")
    public Map<String, String> changePassword(@RequestHeader(value = "Authorization", required = false) String auth,
                                              @RequestBody Map<String, String> body) {
        User user = load(currentUser.require(auth));
        String current = body.getOrDefault("currentPassword", "");
        String next = body.getOrDefault("newPassword", "");
        if (!encoder.matches(current, user.getPassword())) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "Current password is wrong");
        }
        if (next.length() < 6) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "New password must be at least 6 characters");
        }
        user.setPassword(encoder.encode(next));
        users.save(user);
        return Map.of("status", "ok");
    }

    @GetMapping("/avatars")
    public Map<String, String> avatars(@RequestParam String usernames) {
        Map<String, String> out = new LinkedHashMap<>();
        for (String u : usernames.split(",")) {
            String name = u.trim();
            if (name.isEmpty() || out.containsKey(name)) continue;
            users.findByUsername(name)
                    .filter(x -> x.getAvatar() != null)
                    .ifPresent(x -> out.put(name, x.getAvatar()));
        }
        return out;
    }

    private User load(String username) {
        return users.findByUsername(username)
                .orElseThrow(() -> new ResponseStatusException(HttpStatus.UNAUTHORIZED, "User not found"));
    }

    private static Map<String, Object> view(User u) {
        Map<String, Object> m = new LinkedHashMap<>();
        m.put("username", u.getUsername());
        m.put("email", u.getEmail());
        m.put("avatar", u.getAvatar());
        return m;
    }
}
