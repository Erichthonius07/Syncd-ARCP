package com.syncd.syncd_backend.service;

import com.syncd.syncd_backend.model.FriendRequest;
import com.syncd.syncd_backend.repository.FriendRepository;
import com.syncd.syncd_backend.repository.UserRepository;
import org.springframework.http.HttpStatus;
import org.springframework.stereotype.Service;
import org.springframework.web.server.ResponseStatusException;
import java.util.List;
@Service
public class FriendService {
    private final FriendRepository friendRepo;
    private final UserRepository userRepo;

    public FriendService(FriendRepository friendRepo, UserRepository userRepo) {
        this.friendRepo = friendRepo;
        this.userRepo = userRepo;
    }

    public FriendRequest sendRequest(String sender, String receiver) {
        // Validation: real users only, no self-requests, no duplicates.
        if (sender == null || receiver == null || sender.isBlank() || receiver.isBlank()) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "sender and receiver are required");
        }
        if (sender.equals(receiver)) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "You can't add yourself");
        }
        if (!Boolean.TRUE.equals(userRepo.existsByUsername(receiver))) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "No user called " + receiver);
        }
        boolean exists = friendRepo.findAll().stream().anyMatch(r ->
                !"DECLINED".equals(r.getStatus()) &&
                ((r.getSender().equals(sender) && r.getReceiver().equals(receiver)) ||
                 (r.getSender().equals(receiver) && r.getReceiver().equals(sender))));
        if (exists) {
            throw new ResponseStatusException(HttpStatus.CONFLICT, "Already friends or request pending");
        }
        FriendRequest request = new FriendRequest();
        request.setSender(sender);
        request.setReceiver(receiver);
        request.setStatus("PENDING");
        return friendRepo.save(request);
    }

    public FriendRequest acceptRequest(Long id) {
        FriendRequest req = friendRepo.findById(id)
                .orElseThrow(() -> new IllegalArgumentException("Invalid request ID"));
        req.setStatus("ACCEPTED");
        return friendRepo.save(req);
    }

    public List<FriendRequest> getFriends(String username) {
        return friendRepo.findAll().stream()
                .filter(req -> req.getStatus().equals("ACCEPTED") &&
                        (req.getSender().equals(username) || req.getReceiver().equals(username)))
                .toList();
    }

    public List<FriendRequest> getFriendRequests(String username) {
        return friendRepo.findAll().stream()
                .filter(req -> req.getReceiver().equals(username) && req.getStatus().equals("PENDING"))
                .toList();
    }

    public FriendRequest declineRequest(Long id) {
        FriendRequest req = friendRepo.findById(id)
                .orElseThrow(() -> new IllegalArgumentException("Invalid request ID"));
        req.setStatus("DECLINED");
        return friendRepo.save(req);
    }

}