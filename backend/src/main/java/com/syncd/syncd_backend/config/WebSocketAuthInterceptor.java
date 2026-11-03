package com.syncd.syncd_backend.config;

import com.syncd.syncd_backend.service.UserService;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.messaging.Message;
import org.springframework.messaging.MessageChannel;
import org.springframework.messaging.MessagingException;
import org.springframework.messaging.simp.stomp.StompCommand;
import org.springframework.messaging.simp.stomp.StompHeaderAccessor;
import org.springframework.messaging.support.ChannelInterceptor;
import org.springframework.messaging.support.MessageHeaderAccessor;
import org.springframework.security.authentication.UsernamePasswordAuthenticationToken;
import org.springframework.security.core.userdetails.UserDetails;
import org.springframework.stereotype.Component;

/**
 * Authenticates every STOMP CONNECT frame with the JWT from the native
 * "Authorization: Bearer <token>" header (sent by the Flutter SocketService).
 *
 * A CONNECT without a valid token is REJECTED (the client receives a STOMP
 * ERROR frame). Previously it was let through without a Principal, which made
 * every @MessageMapping crash later on principal.getName().
 *
 * After CONNECT, Spring keeps the Principal on the session, so SEND and
 * SUBSCRIBE frames are attributed to the authenticated username. That username
 * is what convertAndSendToUser() routes on, so peer IDs MUST be usernames.
 */
@Component
public class WebSocketAuthInterceptor implements ChannelInterceptor {

    private static final Logger logger = LoggerFactory.getLogger(WebSocketAuthInterceptor.class);

    @Autowired
    private JwtTokenProvider tokenProvider;

    @Autowired
    private UserService userService;

    @Override
    public Message<?> preSend(Message<?> message, MessageChannel channel) {
        StompHeaderAccessor accessor =
                MessageHeaderAccessor.getAccessor(message, StompHeaderAccessor.class);

        if (accessor == null) {
            return message;
        }

        StompCommand command = accessor.getCommand();

        if (StompCommand.CONNECT.equals(command)) {
            String authHeader = accessor.getFirstNativeHeader("Authorization");
            if (authHeader == null || !authHeader.startsWith("Bearer ")) {
                logger.warn("❌ STOMP CONNECT rejected: missing 'Authorization: Bearer <jwt>' header");
                throw new MessagingException("Missing or malformed Authorization header");
            }

            String jwt = authHeader.substring(7).trim();
            try {
                String username = tokenProvider.getUsernameFromJWT(jwt);
                UserDetails userDetails = userService.loadUserByUsername(username);

                if (!tokenProvider.validateToken(jwt, userDetails)) {
                    throw new MessagingException("Invalid or expired token");
                }

                UsernamePasswordAuthenticationToken authentication =
                        new UsernamePasswordAuthenticationToken(
                                userDetails, null, userDetails.getAuthorities());
                accessor.setUser(authentication);
                logger.info("✅ WebSocket authenticated: {}", username);
            } catch (MessagingException e) {
                logger.warn("❌ STOMP CONNECT rejected: {}", e.getMessage());
                throw e;
            } catch (Exception e) {
                logger.warn("❌ STOMP CONNECT rejected: {}", e.getMessage());
                throw new MessagingException("Authentication failed: " + e.getMessage());
            }
        } else if (StompCommand.SEND.equals(command) || StompCommand.SUBSCRIBE.equals(command)) {
            // Defence in depth: nothing may be sent/subscribed without an authenticated session.
            if (accessor.getUser() == null) {
                throw new MessagingException("Not authenticated");
            }
        }
        return message;
    }
}
