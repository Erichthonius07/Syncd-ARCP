package com.syncd.syncd_backend.controller;

import com.syncd.syncd_backend.config.CurrentUser;
import com.syncd.syncd_backend.model.Feedback;
import com.syncd.syncd_backend.repository.FeedbackRepository;
import org.springframework.http.HttpStatus;
import org.springframework.web.bind.annotation.*;
import org.springframework.web.server.ResponseStatusException;

import java.time.LocalDateTime;
import java.util.List;
import java.util.Map;

/**
 * POST /api/feedback {kind: FEEDBACK|BUG, rating?, subject?, message, device?}
 * GET  /api/feedback  -> what I've sent
 */
@RestController
@RequestMapping("/api/feedback")
@CrossOrigin(origins = "*")
public class FeedbackController {

    private final FeedbackRepository repo;
    private final CurrentUser currentUser;

    public FeedbackController(FeedbackRepository repo, CurrentUser currentUser) {
        this.repo = repo;
        this.currentUser = currentUser;
    }

    @PostMapping
    public Feedback submit(@RequestHeader(value = "Authorization", required = false) String auth,
                           @RequestBody Map<String, Object> body) {
        String me = currentUser.require(auth);
        String kind = String.valueOf(body.getOrDefault("kind", "FEEDBACK")).toUpperCase();
        if (!kind.equals("FEEDBACK") && !kind.equals("BUG")) throw bad("kind must be FEEDBACK or BUG");
        String message = str(body.get("message"), 4000);
        String subject = str(body.get("subject"), 200);
        Integer rating = null;
        if (body.get("rating") instanceof Number n) {
            rating = n.intValue();
            if (rating < 1 || rating > 5) throw bad("rating must be 1-5");
        }
        if (kind.equals("BUG") && subject.isEmpty() && message.isEmpty()) throw bad("Describe the bug");
        if (kind.equals("FEEDBACK") && rating == null && message.isEmpty()) throw bad("Add a rating or a comment");

        Feedback f = new Feedback();
        f.setUsername(me);
        f.setKind(kind);
        f.setRating(rating);
        f.setSubject(subject);
        f.setMessage(message);
        f.setDevice(str(body.get("device"), 200));
        f.setCreatedAt(LocalDateTime.now());
        return repo.save(f);
    }

    @GetMapping
    public List<Feedback> mine(@RequestHeader(value = "Authorization", required = false) String auth) {
        return repo.findByUsernameOrderByCreatedAtDesc(currentUser.require(auth));
    }

    private static String str(Object o, int max) {
        String s = o == null ? "" : String.valueOf(o).trim();
        return s.length() > max ? s.substring(0, max) : s;
    }

    private static ResponseStatusException bad(String msg) {
        return new ResponseStatusException(HttpStatus.BAD_REQUEST, msg);
    }
}
