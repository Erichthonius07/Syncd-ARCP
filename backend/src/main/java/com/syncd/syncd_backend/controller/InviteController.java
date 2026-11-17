package com.syncd.syncd_backend.controller;

import com.syncd.syncd_backend.config.CurrentUser;
import com.syncd.syncd_backend.realtime.InviteRegistry;
import org.springframework.web.bind.annotation.*;

import java.util.List;
import java.util.Map;

/**
 * GET    /api/invites           -> [{fromUser, gameCode, sentAt}] still open for me
 * DELETE /api/invites/{code}    -> dismiss one
 */
@RestController
@RequestMapping("/api/invites")
@CrossOrigin(origins = "*")
public class InviteController {

    private final InviteRegistry invites;
    private final CurrentUser currentUser;

    public InviteController(InviteRegistry invites, CurrentUser currentUser) {
        this.invites = invites;
        this.currentUser = currentUser;
    }

    @GetMapping
    public List<Map<String, Object>> mine(@RequestHeader(value = "Authorization", required = false) String auth) {
        return invites.pending(currentUser.require(auth)).stream()
                .map(i -> Map.<String, Object>of("fromUser", i.fromUser(), "gameCode", i.gameCode(),
                        "sentAt", i.sentAt().toString()))
                .toList();
    }

    @DeleteMapping("/{code}")
    public void dismiss(@RequestHeader(value = "Authorization", required = false) String auth,
                        @PathVariable String code) {
        invites.dismiss(currentUser.require(auth), code);
    }
}
