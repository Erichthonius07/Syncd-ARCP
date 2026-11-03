package com.syncd.syncd_backend.config;

import io.jsonwebtoken.Claims;
import io.jsonwebtoken.Jwts;
import io.jsonwebtoken.security.Keys;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.security.core.userdetails.UserDetails;
import org.springframework.stereotype.Component;

import javax.crypto.SecretKey;
import java.util.Base64;
import java.util.Date;
import java.util.function.Function;

@Component
public class JwtTokenProvider {

    // 1. Secret key comes from application.yaml (syncd.jwt.secret), which reads
    // the JWT_SECRET environment variable and falls back to the old fixed dev key.
    // It must be a Base64-encoded key of at least 64 bytes (HS512).
    private final SecretKey jwtSecretKey;

    public JwtTokenProvider(@Value("${syncd.jwt.secret}") String base64Secret) {
        this.jwtSecretKey = Keys.hmacShaKeyFor(Base64.getDecoder().decode(base64Secret));
    }

    private final long jwtExpirationInMs = 86400000; // 24 hours

    // 2. Generate a token for a user
    public String generateToken(UserDetails userDetails) {
        Date now = new Date();
        Date expiryDate = new Date(now.getTime() + jwtExpirationInMs);

        return Jwts.builder()
                .subject(userDetails.getUsername())
                .issuedAt(new Date())
                .expiration(expiryDate)
                .signWith(jwtSecretKey)
                .compact();
    }

    // 3. Get username from the token
    public String getUsernameFromJWT(String token) {
        return getClaimFromToken(token, Claims::getSubject);
    }

    // 4. Validate the token
    public boolean validateToken(String token, UserDetails userDetails) {
        final String username = getUsernameFromJWT(token);
        return (username.equals(userDetails.getUsername()) && !isTokenExpired(token));
    }

    // --- Helper Methods ---

    private <T> T getClaimFromToken(String token, Function<Claims, T> claimsResolver) {
        final Claims claims = getAllClaimsFromToken(token);
        return claimsResolver.apply(claims);
    }

    private Claims getAllClaimsFromToken(String token) {
        // THIS IS THE CORRECTED SYNTAX FOR jjwt v0.12.3
        return Jwts.parser()
                .verifyWith(jwtSecretKey)
                .build()
                .parseSignedClaims(token)
                .getPayload();
    }

    private Boolean isTokenExpired(String token) {
        final Date expiration = getClaimFromToken(token, Claims::getExpiration);
        return expiration.before(new Date());
    }
}