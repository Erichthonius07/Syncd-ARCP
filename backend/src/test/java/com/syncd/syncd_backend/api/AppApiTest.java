package com.syncd.syncd_backend.api;

import org.junit.jupiter.api.Test;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.test.web.server.LocalServerPort;
import org.springframework.http.*;
import org.springframework.test.context.ActiveProfiles;
import org.springframework.web.client.HttpClientErrorException;
import org.springframework.web.client.RestTemplate;

import java.util.List;
import java.util.Map;

import static org.junit.jupiter.api.Assertions.*;

/** Library, squads, feedback and profile endpoints (the ones that replaced app placeholders). */
@SpringBootTest(webEnvironment = SpringBootTest.WebEnvironment.RANDOM_PORT)
@ActiveProfiles("test")
class AppApiTest {

    @LocalServerPort
    int port;

    private final RestTemplate rest = new RestTemplate();

    private String url(String path) { return "http://localhost:" + port + path; }

    @SuppressWarnings("unchecked")
    private String login(String username, String password) {
        HttpHeaders h = new HttpHeaders();
        h.setContentType(MediaType.APPLICATION_JSON);
        rest.postForObject(url("/api/auth/register"),
                new HttpEntity<>(Map.of("username", username, "email", username + "@test.local", "password", password), h), String.class);
        Map<String, Object> res = rest.postForObject(url("/api/auth/login"),
                new HttpEntity<>(Map.of("username", username, "password", password), h), Map.class);
        return (String) res.get("token");
    }

    private <T> T call(HttpMethod method, String path, String token, Object body, Class<T> type) {
        HttpHeaders h = new HttpHeaders();
        h.setContentType(MediaType.APPLICATION_JSON);
        if (token != null) h.setBearerAuth(token);
        return rest.exchange(url(path), method, new HttpEntity<>(body, h), type).getBody();
    }

    @SuppressWarnings("unchecked")
    private void befriend(String a, String b) {
        rest.postForObject(url("/api/friends/add?sender=" + a + "&receiver=" + b), null, Map.class);
        List<Map<String, Object>> reqs = rest.getForObject(url("/api/friends/requests?username=" + b), List.class);
        Object id = reqs.stream().filter(r -> a.equals(r.get("sender"))).findFirst().orElseThrow().get("id");
        rest.postForObject(url("/api/friends/accept/" + id), null, Map.class);
    }

    @Test
    @SuppressWarnings("unchecked")
    void libraryIsPerUserAndNeedsToken() {
        String t = login("lib_a", "secret1");
        String other = login("lib_b", "secret1");

        call(HttpMethod.POST, "/api/games", t, Map.of("packageName", "com.jindoblu.fourplayers", "name", "1 2 3 4 Player Games"), Map.class);
        call(HttpMethod.POST, "/api/games", t, Map.of("packageName", "com.jindoblu.fourplayers", "name", "1234 Player"), Map.class); // idempotent rename
        call(HttpMethod.POST, "/api/games", t, Map.of("packageName", "com.example.chess", "name", "Chess"), Map.class);

        List<Map<String, Object>> mine = call(HttpMethod.GET, "/api/games", t, null, List.class);
        assertEquals(2, mine.size());
        assertEquals("1234 Player", mine.get(0).get("name"));
        assertTrue(call(HttpMethod.GET, "/api/games", other, null, List.class).isEmpty());

        call(HttpMethod.DELETE, "/api/games?packageName=com.example.chess", t, null, Void.class);
        assertEquals(1, call(HttpMethod.GET, "/api/games", t, null, List.class).size());

        HttpClientErrorException e = assertThrows(HttpClientErrorException.class,
                () -> call(HttpMethod.GET, "/api/games", null, null, List.class));
        assertEquals(401, e.getStatusCode().value());
        assertThrows(HttpClientErrorException.BadRequest.class,
                () -> call(HttpMethod.POST, "/api/games", t, Map.of("packageName", "bad pkg;drop"), Map.class));
    }

    @Test
    @SuppressWarnings("unchecked")
    void squadsOnlyWithFriendsAndPersist() {
        String boss = login("sq_boss", "secret1");
        String f1 = login("sq_f1", "secret1");
        login("sq_f2", "secret1");
        login("sq_stranger", "secret1");
        befriend("sq_boss", "sq_f1");
        befriend("sq_f2", "sq_boss");

        assertThrows(HttpClientErrorException.BadRequest.class, () -> call(HttpMethod.POST, "/api/squads", boss,
                Map.of("name", "Nope", "members", List.of("sq_stranger")), Map.class));

        Map<String, Object> squad = call(HttpMethod.POST, "/api/squads", boss,
                Map.of("name", "The Boys", "members", List.of("sq_f1")), Map.class);
        assertEquals(List.of("sq_boss", "sq_f1"), squad.get("members"));
        Object id = squad.get("id");

        // friend sees it too
        List<Map<String, Object>> f1Squads = call(HttpMethod.GET, "/api/squads", f1, null, List.class);
        assertEquals(1, f1Squads.size());

        // only creator adds; f1 can't
        assertThrows(HttpClientErrorException.Forbidden.class, () -> call(HttpMethod.POST, "/api/squads/" + id + "/members", f1,
                Map.of("username", "sq_f2"), Map.class));
        squad = call(HttpMethod.POST, "/api/squads/" + id + "/members", boss, Map.of("username", "sq_f2"), Map.class);
        assertEquals(3, ((List<?>) squad.get("members")).size());

        // f1 leaves; creator leaves -> f2 becomes creator
        call(HttpMethod.DELETE, "/api/squads/" + id + "/members/sq_f1", f1, null, Map.class);
        assertTrue(call(HttpMethod.GET, "/api/squads", f1, null, List.class).isEmpty());
        call(HttpMethod.DELETE, "/api/squads/" + id + "/members/sq_boss", boss, null, Map.class);
        String f2 = login("sq_f2", "secret1");
        List<Map<String, Object>> f2Squads = call(HttpMethod.GET, "/api/squads", f2, null, List.class);
        assertEquals("sq_f2", f2Squads.get(0).get("creator"));

        // only the creator can disband
        Object id2 = f2Squads.get(0).get("id");
        assertThrows(HttpClientErrorException.Forbidden.class,
                () -> call(HttpMethod.DELETE, "/api/squads/" + id2, boss, null, Void.class));
        call(HttpMethod.DELETE, "/api/squads/" + id2, f2, null, Void.class);
        assertTrue(call(HttpMethod.GET, "/api/squads", f2, null, List.class).isEmpty());
    }

    @Test
    @SuppressWarnings("unchecked")
    void feedbackProfileAndPassword() {
        String t = login("prof_a", "secret1");

        Map<String, Object> fb = call(HttpMethod.POST, "/api/feedback", t,
                Map.of("kind", "FEEDBACK", "rating", 4, "message", "Nice"), Map.class);
        assertEquals("prof_a", fb.get("username"));
        call(HttpMethod.POST, "/api/feedback", t, Map.of("kind", "BUG", "subject", "Crash", "message", "On join"), Map.class);
        assertEquals(2, call(HttpMethod.GET, "/api/feedback", t, null, List.class).size());
        assertThrows(HttpClientErrorException.BadRequest.class,
                () -> call(HttpMethod.POST, "/api/feedback", t, Map.of("kind", "FEEDBACK", "rating", 9), Map.class));

        Map<String, Object> me = call(HttpMethod.PUT, "/api/users/me/avatar", t, Map.of("avatar", "🐉"), Map.class);
        assertEquals("🐉", me.get("avatar"));
        Map<String, String> avatars = rest.getForObject(url("/api/users/avatars?usernames=prof_a,nobody"), Map.class);
        assertEquals(Map.of("prof_a", "🐉"), avatars);

        assertThrows(HttpClientErrorException.BadRequest.class, () -> call(HttpMethod.POST, "/api/users/me/password", t,
                Map.of("currentPassword", "wrong", "newPassword", "newsecret"), Map.class));
        call(HttpMethod.POST, "/api/users/me/password", t, Map.of("currentPassword", "secret1", "newPassword", "newsecret"), Map.class);
        HttpHeaders h = new HttpHeaders();
        h.setContentType(MediaType.APPLICATION_JSON);
        Map<String, Object> res = rest.postForObject(url("/api/auth/login"),
                new HttpEntity<>(Map.of("username", "prof_a", "password", "newsecret"), h), Map.class);
        assertNotNull(res.get("token"));
    }
}
