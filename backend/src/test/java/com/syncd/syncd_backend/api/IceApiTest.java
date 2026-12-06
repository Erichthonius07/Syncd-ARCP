package com.syncd.syncd_backend.api;

import org.junit.jupiter.api.Test;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.test.web.server.LocalServerPort;
import org.springframework.test.context.ActiveProfiles;
import org.springframework.web.client.RestTemplate;

import java.util.List;
import java.util.Map;

import static org.junit.jupiter.api.Assertions.*;

/** /api/ice hands out STUN always, plus TURN when TURN_* settings are present. */
@SpringBootTest(webEnvironment = SpringBootTest.WebEnvironment.RANDOM_PORT,
        properties = {"TURN_URLS=turn:relay.example:80, turns:relay.example:443?transport=tcp",
                "TURN_USERNAME=u1", "TURN_CREDENTIAL=p1"})
@ActiveProfiles("test")
class IceApiTest {

    @LocalServerPort
    int port;

    @Test
    @SuppressWarnings("unchecked")
    void returnsStunAndTurn() {
        Map<String, Object> res = new RestTemplate()
                .getForObject("http://localhost:" + port + "/api/ice", Map.class);
        List<Map<String, Object>> servers = (List<Map<String, Object>>) res.get("iceServers");
        assertEquals(2, servers.size());
        assertEquals(List.of("turn:relay.example:80", "turns:relay.example:443?transport=tcp"), servers.get(1).get("urls"));
        assertEquals("u1", servers.get(1).get("username"));
        assertEquals("p1", servers.get(1).get("credential"));
    }
}
