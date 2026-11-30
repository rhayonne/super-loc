package fr.habitafrance.support;

import java.util.Map;
import org.springframework.http.MediaType;
import org.springframework.mock.web.MockHttpServletResponse;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.request.MockHttpServletRequestBuilder;
import org.springframework.test.web.servlet.request.MockMvcRequestBuilders;
import tools.jackson.databind.JsonNode;
import tools.jackson.databind.json.JsonMapper;

/** Cliente HTTP mínimo de teste (MockMvc) com o que o gotrue-dart envia. */
public final class Api {
  public static final JsonMapper JSON = JsonMapper.builder().build();
  private final MockMvc mvc;

  public Api(MockMvc mvc) {
    this.mvc = mvc;
  }

  public record Resp(int status, JsonNode body, String raw, MockHttpServletResponse http) {
    public String code() {
      return body.path("code").asString("");
    }

    public String header(String name) {
      return http.getHeader(name);
    }
  }

  public Resp send(MockHttpServletRequestBuilder b, String body, String bearer, String ip)
      throws Exception {
    b.header("apikey", "anon-key-de-teste").header("X-Supabase-Api-Version", "2024-01-01");
    if (bearer != null) {
      b.header("Authorization", "Bearer " + bearer);
    }
    if (body != null) {
      b.contentType(MediaType.APPLICATION_JSON).content(body);
    }
    if (ip != null) {
      b.with(
          r -> {
            r.setRemoteAddr(ip);
            return r;
          });
    }
    MockHttpServletResponse res = mvc.perform(b).andReturn().getResponse();
    String raw = res.getContentAsString();
    JsonNode node = raw.isBlank() ? JSON.createObjectNode() : JSON.readTree(raw);
    return new Resp(res.getStatus(), node, raw, res);
  }

  public Resp post(String path, Object body) throws Exception {
    return send(MockMvcRequestBuilders.post(path), JSON.writeValueAsString(body), null, null);
  }

  public Resp post(String path, Object body, String bearer) throws Exception {
    return send(
        MockMvcRequestBuilders.post(path),
        body == null ? null : JSON.writeValueAsString(body),
        bearer,
        null);
  }

  public Resp postFromIp(String path, Object body, String ip) throws Exception {
    return send(MockMvcRequestBuilders.post(path), JSON.writeValueAsString(body), null, ip);
  }

  public Resp get(String path, String bearer) throws Exception {
    return send(MockMvcRequestBuilders.get(path), null, bearer, null);
  }

  public Resp delete(String path, Object body, String bearer) throws Exception {
    return send(MockMvcRequestBuilders.delete(path), JSON.writeValueAsString(body), bearer, null);
  }

  public Resp put(String path, Object body, String bearer) throws Exception {
    return send(MockMvcRequestBuilders.put(path), JSON.writeValueAsString(body), bearer, null);
  }

  public Resp postWithParam(String path, Object body, String name, String value) throws Exception {
    return send(
        MockMvcRequestBuilders.post(path).param(name, value),
        JSON.writeValueAsString(body),
        null,
        null);
  }

  public Resp postRaw(String path, String rawBody, String bearer) throws Exception {
    return send(MockMvcRequestBuilders.post(path), rawBody, bearer, null);
  }

  public Resp signup(String email, String password, Map<String, Object> data) throws Exception {
    return post("/auth/v1/signup", Map.of("email", email, "password", password, "data", data));
  }

  /** E4c: o cadastro real só leva o e-mail (+ metadata); nenhuma senha. */
  public Resp signupEmailOnly(String email, Map<String, Object> data) throws Exception {
    return post("/auth/v1/signup", Map.of("email", email, "data", data));
  }

  /** E4c: a primeira senha, com o access token da sessão LIMITADA do link de confirmação. */
  public Resp setPassword(String bearer, String password) throws Exception {
    return post("/auth/v1/password/set", Map.of("password", password), bearer);
  }

  public Resp login(String email, String password) throws Exception {
    return post("/auth/v1/token?grant_type=password", Map.of("email", email, "password", password));
  }

  public Resp refresh(String refreshToken) throws Exception {
    return post("/auth/v1/token?grant_type=refresh_token", Map.of("refresh_token", refreshToken));
  }
}
