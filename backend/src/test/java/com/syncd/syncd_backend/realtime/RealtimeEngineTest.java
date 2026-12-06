package com.syncd.syncd_backend.realtime;

import com.fasterxml.jackson.databind.ObjectMapper;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.test.web.server.LocalServerPort;
import org.springframework.http.HttpEntity;
import org.springframework.http.HttpHeaders;
import org.springframework.http.MediaType;
import org.springframework.messaging.converter.MappingJackson2MessageConverter;
import org.springframework.messaging.simp.stomp.*;
import org.springframework.test.context.ActiveProfiles;
import org.springframework.web.client.RestTemplate;
import org.springframework.web.socket.WebSocketHttpHeaders;
import org.springframework.web.socket.client.standard.StandardWebSocketClient;
import org.springframework.web.socket.messaging.WebSocketStompClient;

import java.lang.reflect.Type;
import java.util.List;
import java.util.Map;
import java.util.concurrent.*;

import static org.junit.jupiter.api.Assertions.*;

/**
 * End-to-end test of the real-time engine, using the same wire format as the
 * Flutter client: raw WebSocket on /ws-sync/websocket, STOMP CONNECT with an
 * "Authorization: Bearer <jwt>" header, JSON bodies.
 */
@SpringBootTest(webEnvironment = SpringBootTest.WebEnvironment.RANDOM_PORT)
@ActiveProfiles("test")
class RealtimeEngineTest {

    @LocalServerPort
    int port;

    @Autowired
    ObjectMapper mapper;

    private final RestTemplate rest = new RestTemplate();

    private String base() { return "http://localhost:" + port; }

    @SuppressWarnings("unchecked")
    private String registerAndLogin(String username) {
        HttpHeaders h = new HttpHeaders();
        h.setContentType(MediaType.APPLICATION_JSON);
        rest.postForObject(base() + "/api/auth/register",
                new HttpEntity<>(Map.of("username", username, "email", username + "@test.local", "password", "pw123456"), h),
                String.class);
        Map<String, Object> res = rest.postForObject(base() + "/api/auth/login",
                new HttpEntity<>(Map.of("username", username, "password", "pw123456"), h), Map.class);
        return (String) res.get("token");
    }

    private StompSession connect(String token) throws Exception {
        WebSocketStompClient client = new WebSocketStompClient(new StandardWebSocketClient());
        client.setMessageConverter(new MappingJackson2MessageConverter());
        StompHeaders connectHeaders = new StompHeaders();
        if (token != null) connectHeaders.add("Authorization", "Bearer " + token);
        return client.connectAsync("ws://localhost:" + port + "/ws-sync/websocket",
                        new WebSocketHttpHeaders(), connectHeaders, new StompSessionHandlerAdapter() {})
                .get(5, TimeUnit.SECONDS);
    }

    private BlockingQueue<Map<String, Object>> subscribe(StompSession s, String dest) throws InterruptedException {
        BlockingQueue<Map<String, Object>> q = new LinkedBlockingQueue<>();
        s.subscribe(dest, new StompFrameHandler() {
            @Override public Type getPayloadType(StompHeaders headers) { return Map.class; }
            @SuppressWarnings("unchecked")
            @Override public void handleFrame(StompHeaders headers, Object payload) { q.add((Map<String, Object>) payload); }
        });
        Thread.sleep(150); // let the SUBSCRIBE reach the broker
        return q;
    }

    private static Map<String, Object> poll(BlockingQueue<Map<String, Object>> q) throws InterruptedException {
        Map<String, Object> m = q.poll(5, TimeUnit.SECONDS);
        assertNotNull(m, "expected a message");
        return m;
    }

    @Test
    void connectWithoutTokenIsRejected() {
        // The server answers CONNECT with a STOMP ERROR frame and closes the session.
        assertThrows(ExecutionException.class, () -> connect(null));
        assertThrows(ExecutionException.class, () -> connect("not-a-jwt"));
    }

    @Test
    void friendValidationAndPresence() throws Exception {
        registerAndLogin("fa");
        String fbToken = registerAndLogin("fb");

        var bad = assertThrows(org.springframework.web.client.HttpClientErrorException.class, () ->
                rest.postForObject(base() + "/api/friends/add?sender=fa&receiver=ghost", null, String.class));
        assertEquals(400, bad.getStatusCode().value());
        assertTrue(bad.getResponseBodyAsString().contains("No user called ghost"));

        rest.postForObject(base() + "/api/friends/add?sender=fa&receiver=fb", null, String.class);
        var dup = assertThrows(org.springframework.web.client.HttpClientErrorException.class, () ->
                rest.postForObject(base() + "/api/friends/add?sender=fb&receiver=fa", null, String.class));
        assertEquals(409, dup.getStatusCode().value());

        StompSession fb = connect(fbToken);
        Thread.sleep(200);
        List<?> online = rest.getForObject(base() + "/api/presence?usernames=fa,fb", List.class);
        assertEquals(List.of("fb"), online);
        fb.disconnect();
    }

    @Test
    void chatCarriesSenderAndRoomSignalingRoutesByUsername() throws Exception {
        String hostToken = registerAndLogin("hosty");
        String guestToken = registerAndLogin("guesty");
        String outsiderToken = registerAndLogin("outsider");

        StompSession host = connect(hostToken);
        StompSession guest = connect(guestToken);
        StompSession outsider = connect(outsiderToken);

        // --- chat: recipient learns who sent it
        BlockingQueue<Map<String, Object>> guestChat = subscribe(guest, "/user/queue/messages");
        host.send("/app/chat/send", Map.of("to", "guesty", "text", "hi"));
        Map<String, Object> chat = poll(guestChat);
        assertEquals("hosty", chat.get("from"));
        assertEquals("hi", chat.get("text"));

        // long messages (over 255 chars) are delivered and kept in history
        String longText = "x".repeat(600);
        host.send("/app/chat/send", Map.of("to", "guesty", "text", longText));
        assertEquals(longText, poll(guestChat).get("text"));
        @SuppressWarnings("unchecked")
        List<Map<String, Object>> history = rest.getForObject(
                base() + "/api/chat/hosty?loggedInUsername=guesty", List.class);
        assertEquals(List.of("hi", longText), history.stream().map(m -> m.get("content")).toList());

        // --- REST lobby -> live room
        @SuppressWarnings("unchecked")
        Map<String, Object> lobby = rest.postForObject(base() + "/api/lobby/create?hostUsername=hosty", null, Map.class);
        String code = (String) lobby.get("gameCode");

        BlockingQueue<Map<String, Object>> hostRoom = subscribe(host, "/user/queue/room");
        BlockingQueue<Map<String, Object>> hostTopic = subscribe(host, "/topic/room/" + code);
        host.send("/app/room/open", Map.of("gameCode", code, "maxPlayers", 2, "layout", "corners"));
        Map<String, Object> opened = poll(hostRoom);
        assertEquals("STATE", opened.get("event"));
        assertEquals("corners", opened.get("layout"));
        poll(hostTopic);

        BlockingQueue<Map<String, Object>> guestRoom = subscribe(guest, "/user/queue/room");
        guest.send("/app/room/join", Map.of("gameCode", code.toLowerCase()));
        Map<String, Object> joined = poll(guestRoom);
        assertEquals("STATE", joined.get("event"));
        @SuppressWarnings("unchecked")
        List<Map<String, Object>> players = (List<Map<String, Object>>) joined.get("players");
        assertEquals(2, players.size());
        assertTrue(players.stream().anyMatch(p -> "guesty".equals(p.get("username")) && ((Number) p.get("slot")).intValue() == 2));
        // host is told about the new guest on the room topic
        Map<String, Object> hostSees = poll(hostTopic);
        assertEquals(2, ((List<?>) hostSees.get("players")).size());

        // room is full for a third player (maxPlayers = 2)
        BlockingQueue<Map<String, Object>> outsiderRoom = subscribe(outsider, "/user/queue/room");
        outsider.send("/app/room/join", Map.of("gameCode", code));
        Map<String, Object> full = poll(outsiderRoom);
        assertEquals("ERROR", full.get("event"));

        // --- signaling: host -> guest by USERNAME, with type, and back
        BlockingQueue<Map<String, Object>> guestSdp = subscribe(guest, "/user/queue/webrtc/sdp");
        BlockingQueue<Map<String, Object>> hostSdp = subscribe(host, "/user/queue/webrtc/sdp");
        BlockingQueue<Map<String, Object>> hostIce = subscribe(host, "/user/queue/webrtc/ice");
        BlockingQueue<Map<String, Object>> outsiderSdp = subscribe(outsider, "/user/queue/webrtc/sdp");

        host.send("/app/game/signal/sdp", Map.of("gameCode", code, "peerId", "guesty", "type", "offer", "sdp", "v=0 offer"));
        Map<String, Object> offer = poll(guestSdp);
        assertEquals("hosty", offer.get("fromUser"));
        assertEquals("offer", offer.get("type"));

        guest.send("/app/game/signal/sdp", Map.of("gameCode", code, "peerId", "hosty", "type", "answer", "sdp", "v=0 answer"));
        assertEquals("answer", poll(hostSdp).get("type"));

        guest.send("/app/game/signal/ice", Map.of("gameCode", code, "peerId", "hosty",
                "candidate", "candidate:1 1 udp 1 1.2.3.4 5 typ host", "sdpMid", "0", "sdpMLineIndex", 0));
        Map<String, Object> ice = poll(hostIce);
        assertEquals("0", ice.get("sdpMid"));
        assertEquals("guesty", ice.get("fromUser"));

        // outsider is not in the room: their signal to the guest is dropped
        outsider.send("/app/game/signal/sdp", Map.of("gameCode", code, "peerId", "guesty", "type", "offer", "sdp", "evil"));
        assertNull(guestSdp.poll(700, TimeUnit.MILLISECONDS));
        assertNull(outsiderSdp.poll(100, TimeUnit.MILLISECONDS));

        // --- game input: server stamps the real slot
        BlockingQueue<Map<String, Object>> hostGame = subscribe(host, "/topic/game/" + code);
        guest.send("/app/game/input", Map.of("gameCode", code, "playerSlot", 4, "inputData", "BTN_A_DOWN"));
        Map<String, Object> input = poll(hostGame);
        assertEquals(2, ((Number) input.get("playerSlot")).intValue());

        // --- guest drops: host sees them leave
        guest.disconnect();
        Map<String, Object> afterLeave = poll(hostTopic);
        assertEquals(1, ((List<?>) afterLeave.get("players")).size());

        host.disconnect();
        outsider.disconnect();
    }

    @Test
    @SuppressWarnings("unchecked")
    void squadChatReachesEveryMemberAndIsStored() throws Exception {
        String aToken = registerAndLogin("sqa");
        String bToken = registerAndLogin("sqb");
        String cToken = registerAndLogin("sqc");
        String xToken = registerAndLogin("sqx");
        for (String friend : List.of("sqb", "sqc")) {
            rest.postForObject(base() + "/api/friends/add?sender=sqa&receiver=" + friend, null, Map.class);
            List<Map<String, Object>> reqs = rest.getForObject(base() + "/api/friends/requests?username=" + friend, List.class);
            rest.postForObject(base() + "/api/friends/accept/" + reqs.get(0).get("id"), null, Map.class);
        }
        HttpHeaders h = new HttpHeaders();
        h.setContentType(MediaType.APPLICATION_JSON);
        h.setBearerAuth(aToken);
        Map<String, Object> squad = rest.postForObject(base() + "/api/squads",
                new HttpEntity<>(Map.of("name", "Crew", "members", List.of("sqb", "sqc")), h), Map.class);
        String chatId = "squad:" + squad.get("id");

        StompSession a = connect(aToken);
        StompSession b = connect(bToken);
        StompSession c = connect(cToken);
        StompSession x = connect(xToken);
        BlockingQueue<Map<String, Object>> bq = subscribe(b, "/user/queue/messages");
        BlockingQueue<Map<String, Object>> cq = subscribe(c, "/user/queue/messages");
        BlockingQueue<Map<String, Object>> aq = subscribe(a, "/user/queue/messages");

        a.send("/app/chat/send", Map.of("to", chatId, "text", "gg"));
        for (BlockingQueue<Map<String, Object>> q : List.of(bq, cq)) {
            Map<String, Object> m = poll(q);
            assertEquals("sqa", m.get("from"));
            assertEquals(chatId, m.get("to"));
        }
        x.send("/app/chat/send", Map.of("to", chatId, "text", "let me in"));
        assertNull(aq.poll(700, TimeUnit.MILLISECONDS), "non-member must not reach the squad");

        HttpHeaders hb = new HttpHeaders();
        hb.setBearerAuth(bToken);
        List<Map<String, Object>> history = rest.exchange(base() + "/api/squads/" + squad.get("id") + "/messages",
                org.springframework.http.HttpMethod.GET, new HttpEntity<>(hb), List.class).getBody();
        assertEquals(1, history.size());
        assertEquals("gg", history.get(0).get("content"));

        a.disconnect(); b.disconnect(); c.disconnect(); x.disconnect();
    }

    @Test
    @SuppressWarnings("unchecked")
    void missedInvitesWaitInTheInboxUntilJoined() throws Exception {
        String hostToken = registerAndLogin("invhost");
        String friendToken = registerAndLogin("invfriend");
        String strangerToken = registerAndLogin("invstranger");
        StompSession host = connect(hostToken);
        StompSession stranger = connect(strangerToken);

        Map<String, Object> lobby = rest.postForObject(base() + "/api/lobby/create?hostUsername=invhost", null, Map.class);
        String code = (String) lobby.get("gameCode");
        BlockingQueue<Map<String, Object>> hostRoom = subscribe(host, "/user/queue/room");
        host.send("/app/room/open", Map.of("gameCode", code, "maxPlayers", 2));
        poll(hostRoom);

        // friend is OFFLINE when invited
        host.send("/app/game/invite", Map.of("toUser", "invfriend", "gameCode", code));
        stranger.send("/app/game/invite", Map.of("toUser", "invfriend", "gameCode", "ZZZZ")); // not in a room: dropped
        Thread.sleep(300);

        HttpHeaders h = new HttpHeaders();
        h.setBearerAuth(friendToken);
        HttpEntity<Void> auth = new HttpEntity<>(h);
        List<Map<String, Object>> pending = rest.exchange(base() + "/api/invites",
                org.springframework.http.HttpMethod.GET, auth, List.class).getBody();
        assertEquals(1, pending.size());
        assertEquals("invhost", pending.get(0).get("fromUser"));
        assertEquals(code, pending.get(0).get("gameCode"));

        // once the friend joins, the invite is gone
        StompSession friend = connect(friendToken);
        BlockingQueue<Map<String, Object>> friendRoom = subscribe(friend, "/user/queue/room");
        friend.send("/app/room/join", Map.of("gameCode", code));
        poll(friendRoom);
        pending = rest.exchange(base() + "/api/invites", org.springframework.http.HttpMethod.GET, auth, List.class).getBody();
        assertTrue(pending.isEmpty());

        host.disconnect(); friend.disconnect(); stranger.disconnect();
    }
}
