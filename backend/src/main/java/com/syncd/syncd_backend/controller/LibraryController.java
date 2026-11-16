package com.syncd.syncd_backend.controller;

import com.syncd.syncd_backend.config.CurrentUser;
import com.syncd.syncd_backend.model.UserGame;
import com.syncd.syncd_backend.repository.UserGameRepository;
import org.springframework.http.HttpStatus;
import org.springframework.web.bind.annotation.*;
import org.springframework.web.server.ResponseStatusException;

import java.util.List;
import java.util.Map;

/**
 * The user's game library: Android apps they picked from the phone scan.
 *
 * GET    /api/games                          -> [{packageName, name, addedAt}]
 * POST   /api/games  {packageName, name}     -> the saved entry (idempotent)
 * DELETE /api/games?packageName=com.x.y
 */
@RestController
@RequestMapping("/api/games")
@CrossOrigin(origins = "*")
public class LibraryController {

    private final UserGameRepository repo;
    private final CurrentUser currentUser;

    public LibraryController(UserGameRepository repo, CurrentUser currentUser) {
        this.repo = repo;
        this.currentUser = currentUser;
    }

    @GetMapping
    public List<UserGame> list(@RequestHeader(value = "Authorization", required = false) String auth) {
        return repo.findByUsernameOrderByNameAsc(currentUser.require(auth));
    }

    @PostMapping
    public UserGame add(@RequestHeader(value = "Authorization", required = false) String auth,
                        @RequestBody Map<String, String> body) {
        String me = currentUser.require(auth);
        String pkg = body.getOrDefault("packageName", "").trim();
        String name = body.getOrDefault("name", "").trim();
        if (pkg.isEmpty() || !pkg.matches("[A-Za-z0-9_.]+")) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "Invalid packageName");
        }
        if (name.isEmpty()) name = pkg;
        if (name.length() > 120) name = name.substring(0, 120);
        UserGame game = repo.findByUsernameAndPackageName(me, pkg).orElse(new UserGame(me, pkg, name));
        game.setName(name);
        return repo.save(game);
    }

    @DeleteMapping
    public void remove(@RequestHeader(value = "Authorization", required = false) String auth,
                       @RequestParam String packageName) {
        repo.deleteByUsernameAndPackageName(currentUser.require(auth), packageName);
    }
}
