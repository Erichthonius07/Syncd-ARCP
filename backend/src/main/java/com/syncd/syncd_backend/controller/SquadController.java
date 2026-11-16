package com.syncd.syncd_backend.controller;

import com.syncd.syncd_backend.config.CurrentUser;
import com.syncd.syncd_backend.model.FriendRequest;
import com.syncd.syncd_backend.model.Message;
import com.syncd.syncd_backend.model.Squad;
import com.syncd.syncd_backend.repository.MessageRepository;
import com.syncd.syncd_backend.repository.SquadRepository;
import com.syncd.syncd_backend.service.FriendService;
import org.springframework.http.HttpStatus;
import org.springframework.web.bind.annotation.*;
import org.springframework.web.server.ResponseStatusException;

import java.util.*;

/**
 * Squads: saved groups of up to 4 friends (creator included).
 *
 * GET    /api/squads                            -> squads I'm in
 * POST   /api/squads {name, members:[...]}     -> create (members must be my friends)
 * POST   /api/squads/{id}/members {username}   -> creator adds a friend
 * DELETE /api/squads/{id}/members/{username}   -> creator kicks, or anyone removes themself (leave)
 * DELETE /api/squads/{id}                      -> creator disbands the squad
 * GET    /api/squads/{id}/messages             -> squad chat history (members only)
 *
 * Live squad chat goes over STOMP /app/chat/send with to = "squad:<id>".
 */
@RestController
@RequestMapping("/api/squads")
@CrossOrigin(origins = "*")
public class SquadController {

    private final SquadRepository repo;
    private final FriendService friendService;
    private final CurrentUser currentUser;
    private final MessageRepository messages;

    public SquadController(SquadRepository repo, FriendService friendService, CurrentUser currentUser,
                           MessageRepository messages) {
        this.repo = repo;
        this.friendService = friendService;
        this.currentUser = currentUser;
        this.messages = messages;
    }

    @GetMapping("/{id}/messages")
    public List<Message> history(@RequestHeader(value = "Authorization", required = false) String auth,
                                 @PathVariable Long id) {
        String me = currentUser.require(auth);
        Squad squad = find(id);
        if (!squad.getMembers().contains(me)) throw new ResponseStatusException(HttpStatus.FORBIDDEN, "Not in this squad");
        return messages.findByReceiverUsernameOrderByTimestampAsc("squad:" + id);
    }

    @GetMapping
    public List<Squad> mine(@RequestHeader(value = "Authorization", required = false) String auth) {
        return repo.findByMember(currentUser.require(auth));
    }

    @PostMapping
    @SuppressWarnings("unchecked")
    public Squad create(@RequestHeader(value = "Authorization", required = false) String auth,
                        @RequestBody Map<String, Object> body) {
        String me = currentUser.require(auth);
        String name = String.valueOf(body.getOrDefault("name", "")).trim();
        if (name.isEmpty() || name.length() > 40) throw bad("Squad name must be 1-40 characters");

        Set<String> members = new LinkedHashSet<>();
        Object raw = body.get("members");
        if (raw instanceof List<?> list) {
            for (Object o : list) {
                String u = String.valueOf(o).trim();
                if (!u.isEmpty() && !u.equals(me)) members.add(u);
            }
        }
        if (members.size() + 1 > Squad.MAX_MEMBERS) throw bad("A squad has at most 4 players");
        Set<String> friends = friendsOf(me);
        for (String u : members) {
            if (!friends.contains(u)) throw bad(u + " is not your friend");
        }

        Squad squad = new Squad(name, me);
        squad.getMembers().addAll(members);
        return repo.save(squad);
    }

    @PostMapping("/{id}/members")
    public Squad addMember(@RequestHeader(value = "Authorization", required = false) String auth,
                           @PathVariable Long id, @RequestBody Map<String, String> body) {
        String me = currentUser.require(auth);
        Squad squad = find(id);
        if (!squad.getCreator().equals(me)) throw new ResponseStatusException(HttpStatus.FORBIDDEN, "Only the creator can add members");
        String u = body.getOrDefault("username", "").trim();
        if (squad.getMembers().contains(u)) return squad;
        if (squad.getMembers().size() >= Squad.MAX_MEMBERS) throw bad("Squad is full");
        if (!friendsOf(me).contains(u)) throw bad(u + " is not your friend");
        squad.getMembers().add(u);
        return repo.save(squad);
    }

    @DeleteMapping("/{id}")
    public void disband(@RequestHeader(value = "Authorization", required = false) String auth,
                        @PathVariable Long id) {
        String me = currentUser.require(auth);
        Squad squad = find(id);
        if (!squad.getCreator().equals(me)) throw new ResponseStatusException(HttpStatus.FORBIDDEN, "Only the creator can disband");
        repo.delete(squad);
    }

    @DeleteMapping("/{id}/members/{username}")
    public Map<String, Object> removeMember(@RequestHeader(value = "Authorization", required = false) String auth,
                                            @PathVariable Long id, @PathVariable String username) {
        String me = currentUser.require(auth);
        Squad squad = find(id);
        boolean self = username.equals(me);
        if (!self && !squad.getCreator().equals(me)) {
            throw new ResponseStatusException(HttpStatus.FORBIDDEN, "Only the creator can remove others");
        }
        squad.getMembers().remove(username);
        if (squad.getMembers().isEmpty()) {
            repo.delete(squad);
            return Map.of("deleted", true);
        }
        if (squad.getCreator().equals(username)) {
            squad.setCreator(squad.getMembers().get(0)); // creator left: next member takes over
        }
        repo.save(squad);
        return Map.of("deleted", false);
    }

    private Squad find(Long id) {
        return repo.findById(id).orElseThrow(() -> new ResponseStatusException(HttpStatus.NOT_FOUND, "Squad not found"));
    }

    private Set<String> friendsOf(String me) {
        Set<String> out = new HashSet<>();
        for (FriendRequest f : friendService.getFriends(me)) {
            out.add(f.getSender().equals(me) ? f.getReceiver() : f.getSender());
        }
        return out;
    }

    private static ResponseStatusException bad(String msg) {
        return new ResponseStatusException(HttpStatus.BAD_REQUEST, msg);
    }
}
