package com.syncd.syncd_backend.config;

import org.springframework.http.HttpStatus;
import org.springframework.stereotype.Component;
import org.springframework.web.server.ResponseStatusException;

/**
 * Resolves the logged-in user from the "Authorization: Bearer <jwt>" header.
 * The newer endpoints (library, squads, feedback, profile) use this instead of
 * trusting a ?username= parameter.
 */
@Component
public class CurrentUser {

    private final JwtTokenProvider tokenProvider;

    public CurrentUser(JwtTokenProvider tokenProvider) {
        this.tokenProvider = tokenProvider;
    }

    public String require(String authorization) {
        if (authorization == null || !authorization.startsWith("Bearer ")) {
            throw new ResponseStatusException(HttpStatus.UNAUTHORIZED, "Missing token");
        }
        try {
            String username = tokenProvider.getUsernameFromJWT(authorization.substring(7).trim());
            if (username == null || username.isBlank()) throw new IllegalArgumentException();
            return username;
        } catch (Exception e) {
            throw new ResponseStatusException(HttpStatus.UNAUTHORIZED, "Invalid or expired token");
        }
    }
}
